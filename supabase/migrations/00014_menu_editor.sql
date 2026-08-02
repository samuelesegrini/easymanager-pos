-- Apre in scrittura cio' che il DB gia' consentiva ma l'app non esponeva:
-- allergeni normalizzati, esaurito che si ripristina da solo, coperto per sala,
-- override di riga. Il server resta l'autorita' sul prezzo: l'override non
-- aggira il trigger di snapshot, lo attraversa.

-- 1. ALLERGENI ---------------------------------------------------------------
-- Oggi `allergens` e' text[] libero: "glutine", "Glutine" e "glutine " sono tre
-- allergeni diversi. Diventa l'insieme chiuso dei 14 dell'Allegato II del
-- Reg. UE 1169/2011. Prima di vincolare si normalizza quel che c'e': minuscolo,
-- senza spazi ai bordi, spazi interni in underscore, piu' i sinonimi comuni.
update menu_items set allergens = (
  select coalesce(array_agg(distinct mapped), '{}'::text[])
  from unnest(allergens) raw
  cross join lateral (
    select case lower(btrim(raw))
      when 'frutta secca' then 'frutta_a_guscio'
      when 'frutta a guscio' then 'frutta_a_guscio'
      when 'anidride solforosa' then 'solfiti'
      when 'solfiti e anidride solforosa' then 'solfiti'
      when 'noci' then 'frutta_a_guscio'
      when 'arachidi e prodotti a base di arachidi' then 'arachidi'
      else regexp_replace(lower(btrim(raw)), '\s+', '_', 'g')
    end as mapped
  ) m
  where lower(btrim(raw)) <> ''
)
where allergens <> '{}'::text[];

-- Quello che non rientra nell'elenco si perde: e' testo libero scritto a mano,
-- non un dato su cui si possa fare una migrazione fedele. Lo si archivia perche'
-- il titolare possa ricontrollare i piatti toccati. Il registro e' roba da
-- backoffice: nessuna postazione lo legge. (00015 lo apre alla sola postazione
-- admin, che e' il titolare: com'era qui non lo leggeva nemmeno lui.)
create table menu_allergen_migration_log (
  menu_item_id uuid references menu_items (id) on delete cascade,
  dropped text not null
);
alter table menu_allergen_migration_log enable row level security;
revoke all on menu_allergen_migration_log from anon, authenticated;

insert into menu_allergen_migration_log (menu_item_id, dropped)
select m.id, a
from menu_items m, unnest(m.allergens) a
where a not in ('glutine','crostacei','uova','pesce','arachidi','soia','latte',
                'frutta_a_guscio','sedano','senape','sesamo','solfiti','lupini','molluschi');

update menu_items set allergens = array(
  select a from unnest(allergens) a
  where a in ('glutine','crostacei','uova','pesce','arachidi','soia','latte',
              'frutta_a_guscio','sedano','senape','sesamo','solfiti','lupini','molluschi')
)
where allergens <> '{}'::text[];

alter table menu_items add constraint menu_items_allergens_known check (
  allergens <@ array['glutine','crostacei','uova','pesce','arachidi','soia','latte',
                     'frutta_a_guscio','sedano','senape','sesamo','solfiti','lupini','molluschi']
);

-- 2. ESAURITO DI GIORNATA ----------------------------------------------------
-- Un piatto finito stasera dev'essere di nuovo in menu' domattina, senza che
-- nessuno si ricordi di riattivarlo. Nessun job notturno: si guarda la data del
-- timbro rispetto a oggi (fuso del locale, non UTC: alle 23:30 di Roma in UTC
-- e' gia' domani e il piatto tornerebbe in vendita a meta' servizio).
alter table menu_items add column sold_out_at timestamptz;
update menu_items set sold_out_at = now() where sold_out;

-- Il timbro non e' facoltativo: chiunque scriva `sold_out` (set_sold_out,
-- l'editor del titolare, una fix a mano) lascia la coppia coerente. Senza,
-- un update diretto che dimentica sold_out_at ricrea l'esaurito eterno.
create or replace function stamp_sold_out_at()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
begin
  if not new.sold_out then
    new.sold_out_at := null;
  elsif new.sold_out_at is null then
    new.sold_out_at := now();
  end if;
  return new;
end;
$$;
revoke execute on function stamp_sold_out_at() from public, anon, authenticated;
create trigger menu_items_stamp_sold_out
  before insert or update on menu_items
  for each row execute function stamp_sold_out_at();

-- La sola regola su cosa sia "esaurito": la usano il trigger di snapshot e
-- l'app. `sold_out_at is null` con `sold_out` vero non dovrebbe esistere (ci
-- pensa il trigger sopra): se capita si tiene il piatto fuori dal menu', che e'
-- l'errore che costa meno.
create or replace function is_sold_out(p_item menu_items)
returns boolean language sql stable
set search_path = public, pg_temp as $$
  select p_item.sold_out
     and (p_item.sold_out_at is null
          or (p_item.sold_out_at at time zone 'Europe/Rome')::date
             = (now() at time zone 'Europe/Rome')::date);
$$;
revoke execute on function is_sold_out(menu_items) from public, anon;
grant execute on function is_sold_out(menu_items) to authenticated, service_role;

-- Firma invariata (la chiama gia' la cucina), ora timbra anche la data.
create or replace function set_sold_out(p_item_id uuid, p_flag boolean)
returns void language sql security definer
set search_path = public, extensions, pg_temp as $$
  update menu_items
     set sold_out = p_flag,
         sold_out_at = case when p_flag then now() else null end
   where id = p_item_id;
$$;
revoke execute on function set_sold_out(uuid, boolean) from public, anon;
grant execute on function set_sold_out(uuid, boolean) to authenticated, service_role;

-- 3. COPERTO PER SALA --------------------------------------------------------
-- Il coperto e' della sala (il dehors puo' costare diverso), ma l'ordine se lo
-- congela all'apertura: cambiare il coperto a meta' servizio non deve riscrivere
-- i conti gia' aperti.
alter table rooms add column cover_charge_cents int not null default 0
  check (cover_charge_cents >= 0);
alter table orders add column cover_charge_cents int not null default 0
  check (cover_charge_cents >= 0);

-- Il coperto lo decide chi apre il servizio, non solo l'admin.
create policy staff_update_room_cover on rooms for update to authenticated
  using (station_role() in ('sala','cassa','admin'))
  with check (station_role() in ('sala','cassa','admin'));

-- ...ma solo il coperto. Una policy RLS non distingue le colonne e le grant per
-- colonna non vedono lo station_role (sono tutte lo stesso ruolo `authenticated`),
-- quindi il confine passa da un trigger, come per lo snapshot delle righe.
-- station_role() vuoto = nessun JWT: e' il proprietario della tabella o una
-- migrazione, che restano liberi; un client senza station_role non arriva
-- comunque qui, lo ferma prima la RLS.
create or replace function prevent_room_config_change()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
begin
  if station_role() = '' or station_role() = 'admin' then
    return new;
  end if;
  if new.id is distinct from old.id
     or new.name is distinct from old.name
     or new.sort is distinct from old.sort then
    raise exception 'solo il coperto e modificabile senza ruolo admin'
      using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke execute on function prevent_room_config_change() from public, anon, authenticated;
create trigger rooms_only_cover_without_admin
  before update on rooms
  for each row execute function prevent_room_config_change();

-- 4. OVERRIDE DI RIGA --------------------------------------------------------
-- Deroga al listino decisa al momento dell'invio: "senza mozzarella", il piatto
-- fuori menu' concordato col cliente. Le colonne restano nulle nel caso normale
-- e sono scrivibili solo da submit_order (l'insert su order_lines e' revocato ai
-- client e l'update per colonna non le comprende).
alter table order_lines add column name_override text
  check (name_override is null or btrim(name_override) <> '');
alter table order_lines add column price_override_cents int
  check (price_override_cents is null or price_override_cents >= 0);

-- 5. LE FUNZIONI ESISTENTI CHE CAMBIANO --------------------------------------
-- `create or replace` non ammette patch parziali: i corpi sono ricopiati per
-- intero dalla loro ultima versione (00003_orders.sql, 00007_payments.sql) con
-- le sole righe indicate cambiate.

-- open_order: congela il coperto della sala del tavolo. Il resto e' 00003.
create or replace function open_order(p_table_id uuid, p_covers int, p_waiter_id uuid)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  result uuid;
begin
  if station_role() not in ('sala', 'cassa', 'admin') then
    raise exception 'ruolo non autorizzato ad aprire comande' using errcode = '42501';
  end if;

  insert into orders (table_id, covers, waiter_id, cover_charge_cents)
  values (p_table_id, p_covers, p_waiter_id,
          coalesce((select r.cover_charge_cents
                      from tables t join rooms r on r.id = t.room_id
                     where t.id = p_table_id), 0))
  on conflict (table_id)
    where status = 'aperto' and table_id is not null
    do nothing
  returning id into result;

  if result is null then
    select id into result from orders
      where table_id = p_table_id and status = 'aperto';
  end if;
  if result is null then
    raise exception 'open_order concorrente da riprovare' using errcode = '40001';
  end if;
  return result;
end;
$$;
revoke execute on function open_order(uuid, int, uuid) from public, anon;
grant execute on function open_order(uuid, int, uuid) to authenticated;

-- snapshot_order_line resta l'unico posto che decide nome e prezzo di una riga:
-- l'override non lo aggira, lo attraversa (coalesce sul valore di listino).
-- Il permesso per il prezzo lo verifica submit_order, che sa chi ha inviato.
-- Corpo di 00007_payments.sql con: il controllo esaurito che passa da
-- is_sold_out() e i due coalesce finali.
create or replace function snapshot_order_line()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
declare
  menu_row menu_items%rowtype;
  selected jsonb;
  matched_delta int;
  delta_total bigint := 0;
  final_price bigint;
begin
  perform 1 from orders where id = new.order_id and status = 'aperto' for share;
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
  final_price := menu_row.price_cents::bigint + delta_total;
  if final_price < 0 or final_price > 2147483647 then
    raise exception 'prezzo finale fuori intervallo' using errcode = '22003'; end if;
  new.item_name := coalesce(new.name_override, menu_row.name);
  new.unit_price_cents := coalesce(new.price_override_cents, final_price::int);
  new.department := menu_row.department;
  new.vat_rate := menu_row.vat_rate;
  return new;
end;
$$;

-- Il guardiano dell'immutabilita' copre anche gli override: una riga inviata non
-- cambia piu' prezzo, altrimenti l'override diventerebbe la porta per riscrivere
-- il conto dopo che il piatto e' uscito dalla cucina.
create or replace function prevent_order_line_snapshot_change()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
begin
  if old.item_name is distinct from new.item_name
     or old.unit_price_cents is distinct from new.unit_price_cents
     or old.department is distinct from new.department
     or old.vat_rate is distinct from new.vat_rate
     or old.name_override is distinct from new.name_override
     or old.price_override_cents is distinct from new.price_override_cents then
    raise exception 'i campi snapshot non sono modificabili' using errcode = '23514';
  end if;
  return new;
end;
$$;

-- submit_order: firma invariata, whitelist estesa ai due override, e il permesso
-- `prezzo_libero` richiesto per il solo prezzo. Il nome no: non tocca il denaro,
-- e un cameriere deve poter scrivere "senza mozzarella" senza chiamare il capo.
-- Corpo di 00003_orders.sql con le tre modifiche.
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
                        'name_override', 'price_override_cents')
    ) then
      raise exception 'campi riga submission non validi' using errcode = '23514';
    end if;
    if jsonb_typeof(input_line->'menu_item_id') <> 'string'
       or jsonb_typeof(input_line->'quantity') <> 'number'
       or (input_line->>'quantity') !~ '^-?[0-9]+$'
       or (input_line ? 'variants'
           and jsonb_typeof(input_line->'variants') <> 'array')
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
  -- perche' l'iPad non e' il posto dove tenere una regola sul denaro. Ma sia
  -- chiaro cosa protegge: l'errore onesto dell'operatore, il cameriere che
  -- sfiora il campo prezzo e si sente dire di no. NON la manomissione. Chi ha
  -- inviato la comanda lo dichiara il client (`p_waiter_id`), esattamente come
  -- `waiter_id` dal Piano 3, e ogni postazione puo' leggere da `staff`
  -- (id, name, permissions, active) chi il permesso ce l'ha: un dispositivo
  -- manomesso ne manda l'UUID e passa. Chiudere il buco vuol dire un'identita'
  -- firmata dal server (verify_pin che restituisce un token), lavoro a se'
  -- rimandato per scelta al piano sull'identita' firmata.
  -- (00015 aggiunge `and active` a questo stesso controllo.)
  if exists (
       select 1 from jsonb_array_elements(p_lines) l
       where jsonb_typeof(l.value->'price_override_cents') = 'number'
     ) and not exists (
       select 1 from staff
       where id = p_waiter_id and 'prezzo_libero' = any(permissions)
     ) then
    raise exception 'permesso mancante per il prezzo libero' using errcode = '42501';
  end if;

  result_order_id := open_order(p_table_id, p_covers, p_waiter_id);
  insert into order_submissions (id, order_id)
    values (p_submission_id, result_order_id);

  for input_line in select value from jsonb_array_elements(p_lines) loop
    insert into order_lines (
      submission_id, order_id, menu_item_id, quantity, variants, note, course,
      name_override, price_override_cents
    ) values (
      p_submission_id,
      result_order_id,
      (input_line->>'menu_item_id')::uuid,
      (input_line->>'quantity')::int,
      coalesce(input_line->'variants', '[]'::jsonb),
      input_line->>'note',
      coalesce((input_line->>'course')::int, 1),
      input_line->>'name_override',
      (input_line->>'price_override_cents')::int
    );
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
