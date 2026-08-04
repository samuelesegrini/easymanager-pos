-- Un prezzo per fascia oraria e per canale. Non un motore di listini generico:
-- una tabella di override e una funzione che sceglie quale vale, con la regola
-- che l'ordine se lo congela all'apertura.
--
-- Perche' e' bloccante: il delivery e' in v1 (spec §9) e oggi vende ai prezzi di
-- sala, cioe' regala al marketplace la sua commissione su ogni ordine.

create table price_lists (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  -- Valorizzato = e' il listino di quel canale, e batte tutto il resto.
  channel text check (channel in ('sala','asporto','delivery')),
  -- Fascia oraria nel fuso del locale; null = sempre. Le due vanno insieme.
  active_from time,
  active_to time,
  -- Giorni ISO (1 = lunedi ... 7 = domenica); null = tutti.
  weekdays int[],
  is_default boolean not null default false,
  created_at timestamptz not null default now(),
  constraint price_lists_fascia_intera
    check ((active_from is null) = (active_to is null)),
  constraint price_lists_giorni_validi
    check (weekdays is null or (weekdays <@ array[1,2,3,4,5,6,7] and weekdays <> '{}'))
);

create table price_list_items (
  price_list_id uuid not null references price_lists (id) on delete cascade,
  menu_item_id uuid not null references menu_items (id) on delete cascade,
  price_cents int not null check (price_cents >= 0),
  primary key (price_list_id, menu_item_id)
);

-- Il listino con cui l'ordine e' nato. Nullo = prezzi di menu' (tutti gli
-- ordini gia' a database, che restano quel che erano).
alter table orders add column price_list_id uuid references price_lists (id);

alter table price_lists enable row level security;
alter table price_list_items enable row level security;
grant select on price_lists, price_list_items to authenticated;
grant insert, update, delete on price_lists, price_list_items to authenticated;
revoke truncate, trigger, references on price_lists, price_list_items
  from anon, authenticated;

create policy read_price_lists on price_lists for select to authenticated using (true);
create policy read_price_list_items on price_list_items for select to authenticated using (true);
create policy admin_write_price_lists on price_lists for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy admin_write_price_list_items on price_list_items for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- Quale listino vale, dato canale e istante.
--
-- L'ordine di preferenza e' esplicito e deterministico: prima il listino di
-- canale (il delivery ha il suo e non discute), poi quello a fascia oraria, poi
-- il default, poi niente. `name` in coda perche' due listini pari merito diano
-- sempre lo stesso risultato invece di dipendere dall'ordine fisico delle righe.
--
-- La fascia che scavalca la mezzanotte (22:00-02:00) e' il caso che un confronto
-- `between` sbaglia in silenzio: si tratta a parte.
create or replace function resolve_price_list(
  p_channel text, p_at timestamptz default now()
) returns uuid language sql stable
set search_path = public, pg_temp as $$
  with momento as (
    select (p_at at time zone 'Europe/Rome')::time as ora,
           extract(isodow from (p_at at time zone 'Europe/Rome'))::int as giorno
  )
  select l.id
  from price_lists l, momento m
  where (l.channel is null or l.channel = p_channel)
    and (l.weekdays is null or m.giorno = any (l.weekdays))
    and (l.active_from is null
         or case when l.active_from <= l.active_to
                 then m.ora between l.active_from and l.active_to
                 else m.ora >= l.active_from or m.ora <= l.active_to
            end)
  order by (l.channel is not null) desc,
           (l.active_from is not null) desc,
           l.is_default desc,
           l.name
  limit 1;
$$;
revoke execute on function resolve_price_list(text, timestamptz) from public, anon;
grant execute on function resolve_price_list(text, timestamptz) to authenticated, service_role;

-- Il prezzo che vale per un piatto su un listino: l'override se c'e', il prezzo
-- di menu' altrimenti. Una funzione sola, cosi' non esiste un secondo posto dove
-- un prezzo possa nascere diverso.
create or replace function effective_price(p_item menu_items, p_list uuid)
returns int language sql stable
set search_path = public, pg_temp as $$
  select coalesce(
    (select price_cents from price_list_items
      where price_list_id = p_list and menu_item_id = p_item.id),
    p_item.price_cents);
$$;
revoke execute on function effective_price(menu_items, uuid) from public, anon;
grant execute on function effective_price(menu_items, uuid) to authenticated, service_role;

-- Cambia il listino di un ordine aperto.
--
-- E' una decisione sul denaro, quindi vuole lo stesso permesso del prezzo libero
-- (Piano 9): la risoluzione automatica per canale e orario non chiede niente a
-- nessuno, il ritocco a mano si'. E vale solo da qui in avanti: le righe gia'
-- inviate hanno il prezzo congelato e non si toccano.
create or replace function set_order_price_list(
  p_order_id uuid, p_price_list_id uuid, p_staff_id uuid
) returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('sala','cassa','admin') then
    raise exception 'ruolo non autorizzato a cambiare listino' using errcode = '42501';
  end if;
  if not exists (select 1 from staff
                  where id = p_staff_id and active
                    and 'prezzo_libero' = any (permissions)) then
    raise exception 'permesso mancante per il cambio listino' using errcode = '42501';
  end if;
  if p_price_list_id is not null
     and not exists (select 1 from price_lists where id = p_price_list_id) then
    raise exception 'listino inesistente' using errcode = '23503';
  end if;
  update orders set price_list_id = p_price_list_id
   where id = p_order_id and status = 'aperto';
  if not found then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;
end;
$$;
revoke execute on function set_order_price_list(uuid, uuid, uuid) from public, anon;
grant execute on function set_order_price_list(uuid, uuid, uuid) to authenticated;

-- LE FUNZIONI ESISTENTI CHE CAMBIANO -----------------------------------------
-- `create or replace` non ammette patch parziali: i corpi sono ricopiati per
-- intero dalla loro ultima versione (00014 per open_order e snapshot_order_line,
-- 00011 per import_external_order) con le sole righe indicate cambiate.

-- open_order: congela anche il listino, risolto sul canale 'sala' (un tavolo e'
-- sempre sala) e sull'ora di apertura. Il resto e' 00014.
create or replace function open_order(p_table_id uuid, p_covers int, p_waiter_id uuid)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  result uuid;
begin
  if station_role() not in ('sala', 'cassa', 'admin') then
    raise exception 'ruolo non autorizzato ad aprire comande' using errcode = '42501';
  end if;

  insert into orders (table_id, covers, waiter_id, cover_charge_cents, price_list_id)
  values (p_table_id, p_covers, p_waiter_id,
          coalesce((select r.cover_charge_cents
                      from tables t join rooms r on r.id = t.room_id
                     where t.id = p_table_id), 0),
          resolve_price_list('sala', now()))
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

-- snapshot_order_line: il prezzo base non e' piu' `menu_row.price_cents` ma
-- `effective_price(menu_row, <listino dell'ordine>)`. Il listino si legge nella
-- stessa query che gia' bloccava l'ordine, quindi nessuna lettura in piu'.
-- Le varianti restano scarti sul prezzo risolto: un listino che dimezza la pizza
-- non deve raddoppiare il costo della mozzarella in piu'.
-- Corpo di 00014 con le due righe cambiate.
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
  final_price := effective_price(menu_row, v_price_list)::bigint + delta_total;
  if final_price < 0 or final_price > 2147483647 then
    raise exception 'prezzo finale fuori intervallo' using errcode = '22003'; end if;
  new.item_name := coalesce(new.name_override, menu_row.name);
  new.unit_price_cents := coalesce(new.price_override_cents, final_price::int);
  new.department := menu_row.department;
  new.vat_rate := menu_row.vat_rate;
  return new;
end;
$$;

-- import_external_order: un ordine delivery nasce sul listino del suo canale.
-- E' la ragione per cui questo task esiste. Corpo di 00011 con una riga cambiata.
create or replace function import_external_order(
  p_source text, p_external_ref text, p_channel text, p_covers int,
  p_customer_name text, p_lines jsonb
) returns uuid language plpgsql security definer
set search_path = public, extensions, pg_temp as $$
declare
  v_order uuid;
  v_submission uuid;
  v_line jsonb;
  v_item uuid;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'import consentito solo al servizio' using errcode = '42501';
  end if;
  if p_channel not in ('asporto','delivery') then
    raise exception 'canale esterno non valido' using errcode = '23514';
  end if;
  if coalesce(p_external_ref, '') = '' then
    raise exception 'riferimento esterno mancante' using errcode = '23502';
  end if;

  -- Serializza due consegne contemporanee dello stesso evento.
  perform pg_advisory_xact_lock(hashtextextended(p_source || ':' || p_external_ref, 0));

  select id into v_order from orders
   where external_source = p_source and external_ref = p_external_ref;
  if found then
    return v_order;   -- già importato: è un retry del portale, non un ordine nuovo
  end if;

  insert into orders (table_id, channel, covers, status, external_source, external_ref,
                      price_list_id)
    values (null, p_channel, greatest(coalesce(p_covers, 1), 1), 'aperto',
            p_source, p_external_ref, resolve_price_list(p_channel, now()))
    returning id into v_order;

  -- Le righe hanno bisogno di una submission: è la stessa identità che rende
  -- idempotente l'invio dalla sala (Piano 3).
  v_submission := gen_random_uuid();
  insert into order_submissions (id, order_id) values (v_submission, v_order);

  for v_line in select value from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) loop
    select menu_item_id into v_item from external_menu_map
     where source = p_source and external_ref = v_line->>'external_item_ref';
    if not found then
      -- Un piatto sconosciuto non si inventa e non si salta in silenzio: l'ordine
      -- intero fallisce e l'evento resta nel diario con l'errore.
      raise exception 'piatto esterno non mappato: %', v_line->>'external_item_ref'
        using errcode = '23503';
    end if;
    insert into order_lines (submission_id, order_id, menu_item_id, quantity, variants, note, course)
      values (v_submission, v_order, v_item,
              greatest(coalesce((v_line->>'quantity')::int, 1), 1),
              coalesce(v_line->'variants', '[]'::jsonb),
              v_line->>'note',
              coalesce((v_line->>'course')::int, 1));
  end loop;

  return v_order;
end;
$$;
revoke execute on function import_external_order(text,text,text,int,text,jsonb)
  from public, anon, authenticated;
-- ...ma il servizio deve poterla chiamare: è l'Edge Function che importa.
grant execute on function import_external_order(text,text,text,int,text,jsonb)
  to service_role;
