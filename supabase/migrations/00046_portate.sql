-- 00046: le portate si chiamano.
--
-- La portata era un'etichetta: la cucina riceveva i secondi insieme agli
-- antipasti. Adesso una riga parte (`fired_at`) oppure aspetta che la sala la
-- chiami, e finche' aspetta il passe la vede ma non la tocca.
--
-- Il default e' «parte subito»: vale per il banco, per l'asporto e per gli
-- ordini dei portali, che entrano senza passare da `submit_order`.
alter table order_lines add column fired_at timestamptz;
update order_lines set fired_at = created_at;
alter table order_lines alter column fired_at set default now();
alter table order_lines add column held boolean not null
  generated always as (fired_at is null) stored;
comment on column order_lines.fired_at is
  'Quando la riga e'' partita per la cucina. Nullo finche'' la sala non chiama la sua portata.';

-- 1. COSA ASPETTA -----------------------------------------------------------
--
-- Alla prima comanda parte la portata piu' bassa e le altre aspettano. Dopo,
-- una riga nuova parte se la sua portata e' gia' stata chiamata, oppure se
-- davanti non c'e' piu' niente: il dolce ordinato a tavola sparecchiata non
-- deve aspettare che qualcuno lo chiami. Se pero' qualcosa sta gia' aspettando,
-- il ritmo lo da' la sala, e la riga nuova si mette in fila.
create function interno.trattieni_portate(p_order_id uuid, p_submission_id uuid)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_chiamata int;
begin
  if not exists (select 1 from orders o join tables t on t.id = o.table_id
                   join rooms r on r.id = t.room_id
                  where o.id = p_order_id and o.channel = 'sala' and not r.is_counter) then
    return;
  end if;
  select coalesce(max(course) filter (where not held), 0) into v_chiamata
    from order_lines where order_id = p_order_id and submission_id <> p_submission_id;
  if not exists (select 1 from order_lines
                  where order_id = p_order_id and submission_id <> p_submission_id and held) then
    select greatest(v_chiamata, min(course)) into v_chiamata
      from order_lines where order_id = p_order_id and status <> 'servita';
  end if;
  update order_lines set fired_at = null
   where submission_id = p_submission_id and course > v_chiamata;
end;
$$;
revoke execute on function interno.trattieni_portate(uuid, uuid) from public, anon, authenticated;

-- 2. «VIA I SECONDI» --------------------------------------------------------
--
-- Fa partire una portata, e quelle prima se qualcuna aspettava ancora.
-- Restituisce solo le righe partite adesso: due camerieri che chiamano insieme
-- non stampano due volte lo stesso «via».
create function fire_course(p_order_id uuid, p_course int)
returns setof order_lines language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('sala', 'cassa', 'admin') then
    raise exception 'ruolo non autorizzato a chiamare una portata' using errcode = '42501';
  end if;
  -- Come lo spostamento: serve un turno, non un permesso.
  perform interno.chi_agisce(null, null);
  perform 1 from orders where id = p_order_id and status = 'aperto' for update;
  if not found then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;
  return query
    update order_lines set fired_at = now()
     where order_id = p_order_id and held and course <= p_course
    returning *;
end;
$$;
revoke execute on function fire_course(uuid, int) from public, anon;
grant execute on function fire_course(uuid, int) to authenticated;

-- 3. L'INVIO ----------------------------------------------------------------
--
-- Corpo di 00024 con quattro cose in piu': il lock sull'ordine, le varianti
-- obbligatorie (00045), le varianti delle scelte di un menu' e le portate che
-- aspettano.
create or replace function submit_order(
  p_submission_id uuid,
  p_table_id uuid,
  p_covers int,
  p_waiter_id uuid,
  p_lines jsonb
)
returns setof order_lines
language plpgsql
security definer
set search_path = public, pg_temp as $$
declare
  result_order_id uuid;
  input_line jsonb;
  v_choice jsonb;
  v_delta int;
  v_parent uuid;
begin
  if station_role() not in ('sala', 'cassa', 'admin') then
    raise exception 'ruolo non autorizzato ad inviare comande' using errcode = '42501';
  end if;
  if p_submission_id is null or p_table_id is null then
    raise exception 'submission e tavolo sono obbligatori' using errcode = '23502';
  end if;
  if p_covers <= 0 then
    raise exception 'coperti non validi' using errcode = '23514';
  end if;
  if p_lines is null
     or jsonb_typeof(p_lines) <> 'array'
     or jsonb_array_length(p_lines) = 0 then
    raise exception 'la submission deve contenere righe' using errcode = '23514';
  end if;

  -- Serializza due retry contemporanei prima di qualsiasi effetto collaterale.
  perform pg_advisory_xact_lock(hashtextextended(p_submission_id::text, 0));

  select order_id into result_order_id
    from order_submissions
    where id = p_submission_id;
  if found then
    -- Stessa submission su un altro tavolo: non è un retry, è un errore del
    -- client. Rispondere "ok" con le righe del primo tavolo farebbe credere
    -- alla sala di aver ordinato dove non ha ordinato.
    if not exists (
      select 1 from orders
      where id = result_order_id and table_id = p_table_id
    ) then
      raise exception 'submission gia usata per un altro tavolo'
        using errcode = '23514';
    end if;
    return query
      select line.*
      from order_lines line
      where line.submission_id = p_submission_id
      order by line.course, line.created_at, line.id;
    return;
  end if;

  for input_line in select value from jsonb_array_elements(p_lines) loop
    if jsonb_typeof(input_line) <> 'object'
       or not (input_line ? 'menu_item_id')
       or not (input_line ? 'quantity') then
      raise exception 'riga submission malformata' using errcode = '23514';
    end if;
    if exists (
      select 1 from jsonb_object_keys(input_line) key
      where key not in ('menu_item_id', 'quantity', 'variants', 'note', 'course',
                        'name_override', 'price_override_cents', 'choices')
    ) then
      raise exception 'campi riga submission non validi' using errcode = '23514';
    end if;
    if jsonb_typeof(input_line->'menu_item_id') <> 'string'
       or jsonb_typeof(input_line->'quantity') <> 'number'
       or (input_line->>'quantity') !~ '^-?[0-9]+$'
       or (input_line ? 'variants'
           and jsonb_typeof(input_line->'variants') <> 'array')
       or (input_line ? 'choices'
           and jsonb_typeof(input_line->'choices') <> 'array')
       or (input_line ? 'course'
           and (jsonb_typeof(input_line->'course') <> 'number'
                or (input_line->>'course') !~ '^-?[0-9]+$'))
       or (input_line ? 'note'
           and jsonb_typeof(input_line->'note') not in ('string', 'null'))
       or (input_line ? 'name_override'
           and jsonb_typeof(input_line->'name_override') not in ('string', 'null'))
       or (input_line ? 'price_override_cents'
           and (jsonb_typeof(input_line->'price_override_cents')
                  not in ('number', 'null')
                or (jsonb_typeof(input_line->'price_override_cents') = 'number'
                    and (input_line->>'price_override_cents') !~ '^-?[0-9]+$'))) then
      raise exception 'riga submission malformata' using errcode = '23514';
    end if;
  end loop;

  -- Il prezzo libero e' un permesso della persona, ed e' qui che si guarda
  -- perche' l'iPad non e' il posto dove tenere una regola sul denaro. Protegge
  -- l'errore onesto: il cameriere che sfiora il campo prezzo si sente dire di
  -- no. NON la manomissione — chi ha inviato lo dichiara il client. Chiudere il
  -- buco vuol dire un'identita' firmata dal server, lavoro a se'.
  -- `and active`: chi non lavora piu' qui non autorizza piu' niente.
  if exists (
       select 1 from jsonb_array_elements(p_lines) l
       where jsonb_typeof(l.value->'price_override_cents') = 'number'
     ) and not exists (
       select 1 from staff
       where id = p_waiter_id and active and 'prezzo_libero' = any(permissions)
     ) then
    raise exception 'permesso mancante per il prezzo libero' using errcode = '42501';
  end if;

  result_order_id := open_order(p_table_id, p_covers, p_waiter_id);
  -- Quale portata e' gia' stata chiamata si legge dalle righe del conto: due
  -- invii insieme, o un invio e una chiamata, si mettono in fila qui. Prima
  -- delle righe, che bloccano lo stesso ordine in condivisione.
  perform 1 from orders where id = result_order_id for update;
  insert into order_submissions (id, order_id)
    values (p_submission_id, result_order_id);

  for input_line in select value from jsonb_array_elements(p_lines) loop
    -- La validazione delle scelte gira SEMPRE, anche a `choices` assente: e'
    -- cosi' che un menu' composto inviato senza scelte viene rifiutato invece
    -- di entrare in comanda mezzo vuoto. Per un piatto senza gruppi non c'e'
    -- niente da validare e il delta e' zero.
    perform interno.scarto_varianti((input_line->>'menu_item_id')::uuid,
                                    coalesce(input_line->'variants', '[]'::jsonb));
    v_delta := combo_delta((input_line->>'menu_item_id')::uuid,
                           coalesce(input_line->'choices', '[]'::jsonb));

    insert into order_lines (
      submission_id, order_id, menu_item_id, quantity, variants, note, course,
      name_override, price_override_cents, combo_delta_cents
    ) values (
      p_submission_id,
      result_order_id,
      (input_line->>'menu_item_id')::uuid,
      (input_line->>'quantity')::int,
      coalesce(input_line->'variants', '[]'::jsonb),
      input_line->>'note',
      coalesce((input_line->>'course')::int, 1),
      input_line->>'name_override',
      (input_line->>'price_override_cents')::int,
      v_delta
    ) returning id into v_parent;

    -- Le figlie: stesso invio, stessa portata, stessa quantita' del contenitore
    -- (due menu' di lavoro sono due primi), prezzo zero. Servono alla cucina e
    -- al magazzino, non al conto.
    for v_choice in select value
                      from jsonb_array_elements(coalesce(input_line->'choices', '[]'::jsonb)) loop
      insert into order_lines (
        submission_id, order_id, menu_item_id, quantity, variants, course, parent_line_id
      ) values (
        p_submission_id,
        result_order_id,
        (v_choice->>'menu_item_id')::uuid,
        (input_line->>'quantity')::int,
        coalesce(v_choice->'variants', '[]'::jsonb),
        coalesce((input_line->>'course')::int, 1),
        v_parent
      );
    end loop;
  end loop;

  perform interno.trattieni_portate(result_order_id, p_submission_id);

  return query
    select line.*
    from order_lines line
    where line.submission_id = p_submission_id
    order by line.course, line.created_at, line.id;
end;
$$;
revoke execute on function submit_order(uuid, uuid, int, uuid, jsonb)
  from public, anon;
grant execute on function submit_order(uuid, uuid, int, uuid, jsonb)
  to authenticated;

-- 4. LA CUCINA --------------------------------------------------------------
--
-- Corpo di 00024 con le due colonne in coda.
create or replace view kitchen_lines with (security_invoker = true) as
select l.id,
       l.order_id,
       l.item_name,
       l.quantity,
       l.variants,
       l.note,
       l.department,
       l.course,
       l.status,
       l.created_at,
       o.channel,
       o.opened_at as order_opened_at,
       t.name      as table_name,
       l.parent_line_id,
       l.fired_at,
       l.held
from order_lines l
join orders o on o.id = l.order_id
left join tables t on t.id = o.table_id
where o.status = 'aperto'
  and l.status <> 'servita';

-- L'attesa si conta da quando la portata e' partita: un secondo chiamato dopo
-- mezz'ora non e' un piatto in ritardo di mezz'ora. Corpo di 00030.
create or replace view prep_times with (security_invoker = true) as
select (ol.created_at at time zone 'Europe/Rome')::date as giornata,
       ol.department,
       count(*)::int                                    as righe,
       avg(extract(epoch from (ol.ready_at - ol.fired_at)))::int as attesa_secondi,
       avg(extract(epoch from (ol.ready_at - ol.started_at)))
         filter (where ol.started_at is not null)::int  as preparazione_secondi,
       max(extract(epoch from (ol.ready_at - ol.fired_at)))::int as attesa_massima_secondi
from order_lines ol
where ol.ready_at is not null
group by 1, 2;
