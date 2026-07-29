-- btree_gist serve al vincolo di esclusione: il confronto `table_id with =` su
-- uuid non è indicizzabile da gist senza. Sta in `extensions` come pgcrypto: la
-- review di sicurezza del Piano 1 ha tolto le estensioni da `public`.
create extension if not exists btree_gist with schema extensions;

create table reservations (
  id uuid primary key default gen_random_uuid(),
  customer_name text not null,
  phone text,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  covers int not null check (covers > 0),
  -- Tavolo opzionale: si può prenotare "per 4 alle 20" e assegnare il tavolo dopo.
  table_id uuid references tables (id) on delete set null,
  status text not null default 'attesa'
    check (status in ('attesa','confermata','arrivata','no_show')),
  note text,
  customer_id uuid,                                         -- loyalty (00010), opzionale
  order_id uuid references orders (id) on delete set null,   -- valorizzato all'arrivo
  created_at timestamptz not null default now(),
  constraint reservation_window check (ends_at > starts_at)
);
create index reservations_by_start on reservations (starts_at);
create index reservations_by_table on reservations (table_id, starts_at);

-- ANTI-SOVRAPPOSIZIONE ALLA FONTE (spec §5 flusso 5). Non è un controllo
-- applicativo: due iPad che prenotano lo stesso tavolo nello stesso momento non
-- possono vincere entrambi, il database rifiuta il secondo. Il WHERE esclude le
-- prenotazioni morte (no_show), che non devono continuare a occupare lo slot.
-- Il DDL ha bisogno delle classi d'operatore gist, che vivono in `extensions`.
set local search_path = public, extensions;
alter table reservations add constraint reservations_no_overlap
  exclude using gist (
    table_id with =,
    tstzrange(starts_at, ends_at) with &&
  ) where (table_id is not null and status in ('attesa','confermata','arrivata'));
reset search_path;

alter table reservations enable row level security;
grant select on reservations to authenticated;
-- Si scrive solo via RPC: il vincolo va rispettato con un errore leggibile,
-- non con un insert grezzo dal client.
revoke insert, update, delete on reservations from anon, authenticated;
revoke truncate, trigger, references on reservations from anon, authenticated;
create policy read_reservations on reservations for select to authenticated using (true);

-- Crea o aggiorna una prenotazione. `p_id` null = nuova.
create or replace function save_reservation(
  p_id uuid, p_customer_name text, p_phone text,
  p_starts_at timestamptz, p_ends_at timestamptz, p_covers int,
  p_table_id uuid, p_note text, p_customer_id uuid
) returns uuid language plpgsql security definer
set search_path = public, extensions, pg_temp as $$
declare v_id uuid;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato a prenotare' using errcode = '42501';
  end if;
  if coalesce(trim(p_customer_name), '') = '' then
    raise exception 'il nome è obbligatorio' using errcode = '23514';
  end if;
  if p_starts_at is null or p_ends_at is null or p_ends_at <= p_starts_at then
    raise exception 'orario di fine non valido' using errcode = '23514';
  end if;
  if p_covers is null or p_covers <= 0 then
    raise exception 'coperti non validi' using errcode = '23514';
  end if;

  if p_id is null then
    insert into reservations (customer_name, phone, starts_at, ends_at, covers,
                              table_id, note, customer_id)
      values (p_customer_name, p_phone, p_starts_at, p_ends_at, p_covers,
              p_table_id, p_note, p_customer_id)
      returning id into v_id;
  else
    update reservations
       set customer_name = p_customer_name, phone = p_phone,
           starts_at = p_starts_at, ends_at = p_ends_at, covers = p_covers,
           table_id = p_table_id, note = p_note, customer_id = p_customer_id
     where id = p_id
     returning id into v_id;
    if v_id is null then
      raise exception 'prenotazione inesistente' using errcode = '23503';
    end if;
  end if;
  return v_id;
end;
$$;
revoke execute on function save_reservation(uuid,text,text,timestamptz,timestamptz,int,uuid,text,uuid)
  from public, anon;
grant execute on function save_reservation(uuid,text,text,timestamptz,timestamptz,int,uuid,text,uuid)
  to authenticated;

create or replace function set_reservation_status(p_id uuid, p_status text)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  if p_status not in ('attesa','confermata','arrivata','no_show') then
    raise exception 'stato non valido' using errcode = '23514';
  end if;
  update reservations set status = p_status where id = p_id;
  if not found then
    raise exception 'prenotazione inesistente' using errcode = '23503';
  end if;
end;
$$;
revoke execute on function set_reservation_status(uuid,text) from public, anon;
grant execute on function set_reservation_status(uuid,text) to authenticated;

-- Arrivo: la prenotazione diventa `arrivata` e apre il servizio sul suo tavolo,
-- riusando `open_order` (già idempotente se il tavolo ha un conto aperto).
create or replace function seat_reservation(p_id uuid, p_waiter_id uuid)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_row reservations%rowtype; v_order uuid;
begin
  if station_role() not in ('cassa','admin','sala') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  select * into v_row from reservations where id = p_id for update;
  if not found then
    raise exception 'prenotazione inesistente' using errcode = '23503';
  end if;
  if v_row.table_id is null then
    raise exception 'assegna un tavolo prima di far accomodare' using errcode = '23514';
  end if;
  v_order := open_order(v_row.table_id, v_row.covers, p_waiter_id);
  update reservations set status = 'arrivata', order_id = v_order where id = p_id;
  return v_order;
end;
$$;
revoke execute on function seat_reservation(uuid,uuid) from public, anon;
grant execute on function seat_reservation(uuid,uuid) to authenticated;

-- L'agenda: tutte le prenotazioni con il nome del tavolo, in ordine di orario.
create view reservations_day with (security_invoker = true) as
select r.id, r.customer_name, r.phone, r.starts_at, r.ends_at, r.covers,
       r.table_id, t.name as table_name, r.status, r.note,
       r.customer_id, r.order_id
from reservations r
left join tables t on t.id = r.table_id;
grant select on reservations_day to authenticated;

-- table_status guadagna il badge «prenotato»: la prossima prenotazione attiva del
-- tavolo, se è vicina nel tempo. Le colonne nuove vanno in coda, così
-- `create or replace view` è lecito e chi legge solo le vecchie non si accorge.
create or replace view table_status with (security_invoker = true) as
select t.id as table_id, t.room_id, t.name, t.seats, t.pos_x, t.pos_y, t.shape,
       o.id as order_id, o.covers, o.opened_at,
       (o.id is not null) as occupied,
       r.starts_at as reserved_at,
       r.customer_name as reserved_name
from tables t
left join orders o on o.table_id = t.id and o.status = 'aperto'
left join lateral (
  select rr.starts_at, rr.customer_name
  from reservations rr
  where rr.table_id = t.id
    and rr.status in ('attesa','confermata')
    and rr.starts_at between now() - interval '30 minutes' and now() + interval '3 hours'
  order by rr.starts_at
  limit 1
) r on true;
grant select on table_status to authenticated;
