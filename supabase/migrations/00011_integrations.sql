-- Il diario grezzo di ciò che arriva dai portali. Un'integrazione riceve cose che
-- non controlli: senza il payload originale un import sbagliato non è diagnosticabile.
create table webhook_events (
  id uuid primary key default gen_random_uuid(),
  source text not null,                -- deliverect, thefork, google
  external_id text not null,           -- l'id dell'evento secondo il partner
  kind text not null,                  -- order.created, reservation.created…
  payload jsonb not null,
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  error text,
  unique (source, external_id)
);
create index webhook_events_unprocessed on webhook_events (received_at)
  where processed_at is null;

-- I portali parlano con codici loro. La mappa traduce: lo stesso piatto può avere
-- un codice diverso per ogni canale, quindi la chiave è (sorgente, codice).
create table external_menu_map (
  source text not null,
  external_ref text not null,
  menu_item_id uuid not null references menu_items (id) on delete cascade,
  primary key (source, external_ref)
);

-- L'identità esterna su ordini e prenotazioni: è ciò che rende gli import
-- idempotenti. I portali riprovano; ricevere due volte non deve creare due ordini.
alter table orders add column external_source text;
alter table orders add column external_ref text;
alter table orders add constraint orders_external_identity
  unique (external_source, external_ref);

alter table reservations add column external_source text;
alter table reservations add column external_ref text;
alter table reservations add constraint reservations_external_identity
  unique (external_source, external_ref);

alter table webhook_events enable row level security;
alter table external_menu_map enable row level security;

-- L'admin legge il diario (pannello integrazioni) e gestisce la mappa dei piatti.
grant select on webhook_events to authenticated;
grant select on external_menu_map to authenticated;
grant insert, update, delete on external_menu_map to authenticated;
-- Gli eventi li scrive solo l'Edge Function (service_role): nessuna postazione.
revoke insert, update, delete on webhook_events from anon, authenticated;
revoke truncate, trigger, references on webhook_events, external_menu_map
  from anon, authenticated;

create policy read_webhook_events on webhook_events for select to authenticated
  using (station_role() = 'admin');
create policy read_menu_map on external_menu_map for select to authenticated using (true);
create policy admin_menu_map on external_menu_map for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- Importa un ordine da un canale esterno (delivery/asporto).
--
-- Non riusa `submit_order`: quello esige un tavolo e chiama `open_order`, mentre un
-- ordine delivery un tavolo non ce l'ha (lo prevede già il vincolo `sala_needs_table`).
-- Le righe però passano dagli stessi trigger degli ordini interni, quindi prezzo,
-- reparto e IVA restano congelati e lo scarico automatico di magazzino scatta da sé.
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

  insert into orders (table_id, channel, covers, status, external_source, external_ref)
    values (null, p_channel, greatest(coalesce(p_covers, 1), 1), 'aperto',
            p_source, p_external_ref)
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

-- Importa una prenotazione da un portale.
--
-- **Senza tavolo, sempre**: un portale non conosce la sala e non deve poter
-- occupare un tavolo. Lo assegna la cassa dall'agenda, e lì il vincolo
-- anti-sovrapposizione (Piano 7) fa il suo lavoro.
create or replace function import_external_reservation(
  p_source text, p_external_ref text, p_name text, p_phone text,
  p_starts_at timestamptz, p_ends_at timestamptz, p_covers int, p_note text
) returns uuid language plpgsql security definer
set search_path = public, extensions, pg_temp as $$
declare v_id uuid;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'import consentito solo al servizio' using errcode = '42501';
  end if;
  if coalesce(p_external_ref, '') = '' then
    raise exception 'riferimento esterno mancante' using errcode = '23502';
  end if;
  if p_ends_at <= p_starts_at then
    raise exception 'orario di fine non valido' using errcode = '23514';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_source || ':' || p_external_ref, 0));

  select id into v_id from reservations
   where external_source = p_source and external_ref = p_external_ref;
  if found then
    return v_id;
  end if;

  insert into reservations (customer_name, phone, starts_at, ends_at, covers,
                            table_id, status, note, external_source, external_ref)
    values (coalesce(nullif(trim(p_name), ''), 'Prenotazione ' || p_source),
            p_phone, p_starts_at, p_ends_at, greatest(coalesce(p_covers, 1), 1),
            null, 'confermata', p_note, p_source, p_external_ref)
    returning id into v_id;
  return v_id;
end;
$$;
revoke execute on function import_external_reservation(text,text,text,text,timestamptz,timestamptz,int,text)
  from public, anon, authenticated;
grant execute on function import_external_reservation(text,text,text,text,timestamptz,timestamptz,int,text)
  to service_role;
-- Il diario lo scrive il servizio, non una postazione.
grant insert, update on webhook_events to service_role;

-- L'agenda deve mostrare da dove arriva una prenotazione.
create or replace view reservations_day with (security_invoker = true) as
select r.id, r.customer_name, r.phone, r.starts_at, r.ends_at, r.covers,
       r.table_id, t.name as table_name, r.status, r.note,
       r.customer_id, r.order_id, r.external_source
from reservations r
left join tables t on t.id = r.table_id;
grant select on reservations_day to authenticated;
