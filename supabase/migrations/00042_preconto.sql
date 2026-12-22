-- Il preconto stampato e le impostazioni del locale (0.5).
--
-- Il preconto NON e' un documento fiscale: non entra in `fiscal_documents`, non
-- entra nei report e non chiude niente. Lascia due tracce: l'ora in cui il
-- tavolo ha chiesto il conto (la mappa lo mostra) e una riga nel registro
-- delle azioni, perche' un preconto stampato e mai incassato va potuto ritrovare.

-- Un locale solo, una riga sola.
create table venue_settings (
  id boolean primary key default true check (id),
  name text not null default '' check (length(name) <= 60),
  bill_footer text not null default '' check (length(bill_footer) <= 200),
  updated_at timestamptz not null default now()
);
insert into venue_settings default values;
alter table venue_settings enable row level security;
revoke all on table venue_settings from anon, authenticated;
grant select, update (name, bill_footer) on venue_settings to authenticated;
create policy read_venue_settings on venue_settings for select to authenticated using (true);
create policy admin_updates_venue_settings on venue_settings for update to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- La stampante dei preconti: di solito quella della cassa, a volte una in sala.
-- Puo' essere la stessa di un reparto.
alter table devices add column prints_bill boolean not null default false;
alter table devices add constraint devices_prints_bill_printer
  check (not prints_bill or kind = 'receipt_printer');
create unique index devices_single_bill_printer
  on devices ((true)) where prints_bill and active;

-- Il cassetto dei contanti non ha una rete sua: lo apre l'impulso della
-- stampante o della RT a cui e' collegato, e quale sia lo dice chi lo ha montato.
alter table devices add column opens_drawer boolean not null default false;
alter table devices add constraint devices_opens_drawer_kind
  check (not opens_drawer or kind in ('receipt_printer', 'fiscal_register'));
create unique index devices_single_drawer
  on devices ((true)) where opens_drawer and active;

-- Il collegamento con un POS Protocollo 17: il numero del terminale, quello
-- della cassa e il modo di calcolare il controllo, che cambia fra produttori.
alter table devices
  add column terminal_id text check (terminal_id ~ '^[0-9]{1,8}$'),
  add column cash_register_id text check (cash_register_id ~ '^[0-9]{1,8}$'),
  add column lrc_mode text check (lrc_mode in ('std', 'stx', 'noext', 'stx_noext'));

alter table orders
  add column bill_requested_at timestamptz,
  add column bill_requested_by uuid references staff (id);

-- Segna che il conto e' stato chiesto. Lo fa chi e' di turno, anche senza il
-- permesso di cassa: portare il preconto al tavolo e' lavoro di sala.
create or replace function request_bill(p_order_id uuid)
returns timestamptz language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid; v_ora timestamptz := now(); v_totale bigint;
begin
  if station_role() not in ('sala', 'cassa', 'admin') then
    raise exception 'ruolo non autorizzato a chiedere il conto' using errcode = '42501';
  end if;
  v_staff := interno.chi_agisce(null, null);
  update orders set bill_requested_at = v_ora, bill_requested_by = v_staff
   where id = p_order_id and status = 'aperto';
  if not found then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;
  select coalesce((select sum(unit_price_cents::bigint * quantity)
                     from order_lines where order_id = o.id), 0)
         + o.covers::bigint * o.cover_charge_cents - o.discount_cents
    into v_totale from orders o where o.id = p_order_id;
  perform interno.registra('preconto', v_staff, p_order_id, v_totale);
  return v_ora;
end;
$$;
revoke execute on function request_bill(uuid) from public, anon;
grant execute on function request_bill(uuid) to authenticated;

-- Il caffe' ordinato dopo il preconto: il foglio sul tavolo non dice piu' il
-- vero, e il tavolo torna «in corso».
create or replace function interno.preconto_superato()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  update orders set bill_requested_at = null, bill_requested_by = null
   where id in (new.order_id, old.order_id) and bill_requested_at is not null;
  return null;
end;
$$;
revoke all on function interno.preconto_superato() from public, anon, authenticated;
create trigger order_lines_bill_stale
  after insert or delete or update of quantity, order_id on order_lines
  for each row execute function interno.preconto_superato();

create or replace view table_status with (security_invoker = true) as
  select t.id as table_id, t.room_id, t.name, t.seats, t.pos_x, t.pos_y, t.shape,
         o.id as order_id, o.covers, o.opened_at,
         (o.id is not null) as occupied,
         r.starts_at as reserved_at, r.customer_name as reserved_name,
         coalesce(p.ready_count, 0) as ready_count,
         rm.is_counter,
         o.bill_requested_at
    from tables t
    join rooms rm on rm.id = t.room_id
    left join orders o on o.table_id = t.id and o.status = 'aperto'
    left join lateral (
      select rr.starts_at, rr.customer_name
        from reservations rr
       where rr.table_id = t.id
         and rr.status in ('attesa', 'confermata')
         and rr.starts_at between now() - interval '30 minutes' and now() + interval '3 hours'
       order by rr.starts_at limit 1) r on true
    left join lateral (
      select count(*)::int as ready_count
        from order_lines l
       where l.order_id = o.id and l.status = 'pronta') p on true;
