-- Il menu' composto: un piatto che e' un percorso guidato.
--
-- Scegli la base, poi N ingredienti, poi la salsa; oppure primo + secondo +
-- caffe' a prezzo unico. Un meccanismo solo, con la cardinalita' come DATO:
-- `min = max = 1` fa il menu' fisso, `min = 0, max = 5` fa il poke. Il titolare
-- ha chiesto che l'applicativo li sappia fare tutti (2026-08-03), e questa e' la
-- forma che li fa tutti senza casi speciali.
--
-- Sta SOPRA le varianti, non dentro. Una variante e' una scelta piatta su un
-- piatto ("ben cotta"); qui le opzioni sono piatti veri, con il loro reparto e
-- la loro ricetta. E' questo che fa funzionare gratis due cose che altrimenti
-- andrebbero riscritte: la comanda va alla stampante del reparto giusto, e lo
-- scarico di magazzino per ricetta (Piano 6) scatta sugli ingredienti veri.
--
-- Il prezzo sta tutto sul contenitore: la riga figlia vale zero. Cosi' il conto
-- ha una riga per menu' con un prezzo solo, che e' come lo legge il cliente, e
-- la cucina ha una riga per cosa deve cucinare, che e' come lo legge il cuoco.

create table combo_groups (
  id uuid primary key default gen_random_uuid(),
  menu_item_id uuid not null references menu_items (id) on delete cascade,
  name text not null,
  min_choices int not null default 1 check (min_choices >= 0),
  max_choices int not null default 1,
  sort int not null default 0,
  constraint combo_groups_cardinalita
    check (max_choices >= min_choices and max_choices > 0)
);
create index combo_groups_by_item on combo_groups (menu_item_id, sort);

create table combo_options (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references combo_groups (id) on delete cascade,
  menu_item_id uuid not null references menu_items (id),
  price_delta_cents int not null default 0,
  unique (group_id, menu_item_id)
);

alter table combo_groups enable row level security;
alter table combo_options enable row level security;
grant select on combo_groups, combo_options to authenticated;
grant insert, update, delete on combo_groups, combo_options to authenticated;
revoke truncate, trigger, references on combo_groups, combo_options
  from anon, authenticated;
create policy read_combo_groups on combo_groups for select to authenticated using (true);
create policy read_combo_options on combo_options for select to authenticated using (true);
create policy admin_write_combo_groups on combo_groups for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy admin_write_combo_options on combo_options for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- La riga figlia punta al contenitore. `on delete cascade`: togliere il menu'
-- dalla comanda toglie quello che ci stava dentro, che e' l'unico comportamento
-- che non lascia orfani in cucina.
alter table order_lines add column parent_line_id uuid
  references order_lines (id) on delete cascade;
create index order_lines_by_parent on order_lines (parent_line_id)
  where parent_line_id is not null;

-- Il supplemento delle scelte, congelato sulla riga come tutto il resto.
alter table order_lines add column combo_delta_cents int not null default 0;

-- Valida le scelte di un menu' composto e ne restituisce il supplemento.
--
-- Solleva se una scelta non appartiene a un gruppo di quel piatto, o se un
-- gruppo non ha il numero di scelte che pretende. Un menu' di lavoro senza primo
-- non e' un menu' di lavoro scontato: e' un errore di battitura, e va fermato
-- prima che arrivi in cucina.
create or replace function combo_delta(p_menu_item_id uuid, p_choices jsonb)
returns int language plpgsql stable
set search_path = public, pg_temp as $$
declare
  v_group record;
  v_choice jsonb;
  v_count int;
  v_delta_riga int;
  v_delta bigint := 0;
begin
  if p_choices is null or jsonb_typeof(p_choices) <> 'array' then
    raise exception 'choices deve essere un array' using errcode = '23514';
  end if;

  for v_choice in select value from jsonb_array_elements(p_choices) loop
    if jsonb_typeof(v_choice) <> 'object'
       or (select array_agg(key order by key) from jsonb_object_keys(v_choice) key)
          is distinct from array['group_id', 'menu_item_id'] then
      raise exception 'scelta malformata' using errcode = '23514';
    end if;
    select o.price_delta_cents into v_delta_riga
      from combo_options o
      join combo_groups g on g.id = o.group_id
     where g.menu_item_id = p_menu_item_id
       and g.id = (v_choice->>'group_id')::uuid
       and o.menu_item_id = (v_choice->>'menu_item_id')::uuid;
    if not found then
      raise exception 'opzione non prevista per questo piatto' using errcode = '23514';
    end if;
    v_delta := v_delta + v_delta_riga;
  end loop;

  for v_group in select * from combo_groups where menu_item_id = p_menu_item_id loop
    select count(*) into v_count
      from jsonb_array_elements(p_choices) c
     where (c.value->>'group_id')::uuid = v_group.id;
    if v_count < v_group.min_choices or v_count > v_group.max_choices then
      raise exception 'il gruppo % vuole da % a % scelte, ne ha %',
        v_group.name, v_group.min_choices, v_group.max_choices, v_count
        using errcode = '23514';
    end if;
  end loop;

  if v_delta < -2147483648 or v_delta > 2147483647 then
    raise exception 'supplemento fuori intervallo' using errcode = '22003';
  end if;
  return v_delta::int;
end;
$$;
revoke execute on function combo_delta(uuid, jsonb) from public, anon;
grant execute on function combo_delta(uuid, jsonb) to authenticated, service_role;

-- snapshot_order_line: la riga figlia non ha prezzo proprio, e il contenitore
-- somma il supplemento delle scelte. Corpo di 00018 con le due righe cambiate.
create or replace function snapshot_order_line()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
declare
  menu_row menu_items%rowtype;
  selected jsonb;
  matched_delta int;
  delta_total bigint := 0;
  final_price bigint;
  v_price_list uuid;
begin
  select price_list_id into v_price_list from orders
   where id = new.order_id and status = 'aperto' for share;
  if not found then raise exception 'la comanda non e aperta' using errcode = '23514'; end if;
  select * into menu_row from menu_items where id = new.menu_item_id;
  if not found then raise exception 'piatto inesistente' using errcode = '23503'; end if;
  if is_sold_out(menu_row) then raise exception 'piatto esaurito' using errcode = '23514'; end if;
  if jsonb_typeof(new.variants) <> 'array' then
    raise exception 'variants deve essere un array' using errcode = '23514'; end if;
  if exists (select 1 from jsonb_array_elements(new.variants) value
             group by value having count(*) > 1) then
    raise exception 'variante duplicata' using errcode = '23514'; end if;
  for selected in select value from jsonb_array_elements(new.variants) loop
    if jsonb_typeof(selected) <> 'object' then
      raise exception 'variante malformata' using errcode = '23514'; end if;
    if (select array_agg(key order by key) from jsonb_object_keys(selected) key)
        is distinct from array['name', 'price_delta_cents'] then
      raise exception 'chiavi variante non valide' using errcode = '23514'; end if;
    if jsonb_typeof(selected->'price_delta_cents') <> 'number'
       or coalesce(selected->>'name', '') = '' then
      raise exception 'variante malformata' using errcode = '23514'; end if;
    select (allowed->>'price_delta_cents')::int into matched_delta
      from jsonb_array_elements(menu_row.variants) allowed
      where allowed->>'name' = selected->>'name'
        and (allowed->>'price_delta_cents')::int = (selected->>'price_delta_cents')::int
      limit 1;
    if not found then raise exception 'variante non presente nel menu' using errcode = '23514'; end if;
    delta_total := delta_total + matched_delta;
  end loop;
  final_price := effective_price(menu_row, v_price_list)::bigint + delta_total
                 + new.combo_delta_cents;
  if final_price < 0 or final_price > 2147483647 then
    raise exception 'prezzo finale fuori intervallo' using errcode = '22003'; end if;
  new.item_name := coalesce(new.name_override, menu_row.name);
  -- La riga figlia di un menu' composto non ha prezzo proprio: il prezzo sta
  -- tutto sul contenitore. Senza questa riga il conto conterebbe due volte.
  if new.parent_line_id is not null then
    new.unit_price_cents := 0;
  else
    new.unit_price_cents := coalesce(new.price_override_cents, final_price::int);
  end if;
  new.department := menu_row.department;
  new.vat_rate := menu_row.vat_rate;
  return new;
end;
$$;

-- Il guardiano dell'immutabilita' copre anche la composizione: una riga inviata
-- non cambia ne' padre ne' supplemento, altrimenti il conto si riscriverebbe
-- dopo che il piatto e' uscito. Corpo di 00014 con due confronti in piu'.
create or replace function prevent_order_line_snapshot_change()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
begin
  if old.item_name is distinct from new.item_name
     or old.unit_price_cents is distinct from new.unit_price_cents
     or old.department is distinct from new.department
     or old.vat_rate is distinct from new.vat_rate
     or old.name_override is distinct from new.name_override
     or old.price_override_cents is distinct from new.price_override_cents
     or old.parent_line_id is distinct from new.parent_line_id
     or old.combo_delta_cents is distinct from new.combo_delta_cents then
    raise exception 'i campi snapshot non sono modificabili' using errcode = '23514';
  end if;
  return new;
end;
$$;

-- kitchen_lines: la cucina deve vedere di chi e' figlia una riga, per mostrarla
-- rientrata sotto il suo menu' invece che sciolta in mezzo alle altre. Un cuoco
-- che legge "Margherita" senza sapere che sta dentro un menu' di lavoro prepara
-- la cosa sbagliata. Corpo di 00006 con la colonna in coda.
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
       l.parent_line_id
from order_lines l
join orders o on o.id = l.order_id
left join tables t on t.id = o.table_id
where o.status = 'aperto'
  and l.status <> 'servita';
grant select on kitchen_lines to authenticated;
revoke all on table kitchen_lines from anon;

-- submit_order: accetta `choices` e genera le righe figlie.
-- Corpo di 00015 con: `choices` nella whitelist e nella validazione di forma, il
-- calcolo del supplemento, e l'inserimento delle figlie dopo il contenitore.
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
  insert into order_submissions (id, order_id)
    values (p_submission_id, result_order_id);

  for input_line in select value from jsonb_array_elements(p_lines) loop
    -- La validazione delle scelte gira SEMPRE, anche a `choices` assente: e'
    -- cosi' che un menu' composto inviato senza scelte viene rifiutato invece
    -- di entrare in comanda mezzo vuoto. Per un piatto senza gruppi non c'e'
    -- niente da validare e il delta e' zero.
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
        submission_id, order_id, menu_item_id, quantity, course, parent_line_id
      ) values (
        p_submission_id,
        result_order_id,
        (v_choice->>'menu_item_id')::uuid,
        (input_line->>'quantity')::int,
        coalesce((input_line->>'course')::int, 1),
        v_parent
      );
    end loop;
  end loop;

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
