create table customers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  contact text,
  -- Il codice stampato sulla tessera (QR o barcode). Unico: è la chiave di ricerca alla cassa.
  card_code text unique,
  created_at timestamptz not null default now()
);

-- Le regole punti sono dati, non costanti sparse nel codice: il titolare le cambia
-- senza una release. Riga unica garantita dalla primary key booleana.
create table loyalty_settings (
  id boolean primary key default true check (id),
  cents_per_point int not null default 100 check (cents_per_point > 0),   -- 1 punto ogni 1,00 €
  point_value_cents int not null default 5 check (point_value_cents > 0)  -- 1 punto = 0,05 € di sconto
);
insert into loyalty_settings default values;

-- I punti sono un REGISTRO, non un contatore: il saldo è la somma dei movimenti,
-- come le giacenze di magazzino. Non può disallinearsi da ciò che l'ha prodotto.
create table loyalty_movements (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references customers (id) on delete cascade,
  points int not null check (points <> 0),   -- >0 maturati, <0 riscattati
  payment_id uuid references payments (id) on delete set null,
  reason text not null check (reason in ('acquisto','riscatto','rettifica')),
  created_at timestamptz not null default now()
);
create index loyalty_movements_by_customer on loyalty_movements (customer_id);

-- Il Piano 5 aveva lasciato customer_id sciolto (i clienti non esistevano ancora):
-- adesso diventa una vera chiave esterna.
alter table payments add constraint payments_customer_fk
  foreign key (customer_id) references customers (id) on delete set null;

-- Anche le prenotazioni possono puntare a un cliente (il campo c'era dal 00009).
alter table reservations add constraint reservations_customer_fk
  foreign key (customer_id) references customers (id) on delete set null;

alter table customers enable row level security;
alter table loyalty_settings enable row level security;
alter table loyalty_movements enable row level security;

grant select on customers, loyalty_settings, loyalty_movements to authenticated;
grant insert, update on customers to authenticated;          -- cassa/admin via policy
grant update on loyalty_settings to authenticated;           -- solo admin via policy
revoke insert, update, delete on loyalty_movements from anon, authenticated;
revoke truncate, trigger, references
  on customers, loyalty_settings, loyalty_movements from anon, authenticated;

create policy read_customers on customers for select to authenticated using (true);
create policy read_settings on loyalty_settings for select to authenticated using (true);
create policy read_movements on loyalty_movements for select to authenticated using (true);
create policy write_customers on customers for all to authenticated
  using (station_role() in ('cassa','admin')) with check (station_role() in ('cassa','admin'));
create policy admin_settings on loyalty_settings for update to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- Il saldo punti: una vista, mai un campo aggiornato a mano.
create view customer_points with (security_invoker = true) as
select c.id as customer_id, c.name, c.card_code, c.contact,
       coalesce(sum(m.points), 0)::int as punti
from customers c left join loyalty_movements m on m.customer_id = c.id
group by c.id;
grant select on customer_points to authenticated;

-- I punti maturano sull'incasso, non in un punto dell'app: così valgono per ogni
-- strada che porta a un pagamento (cassa, split, e domani il delivery).
create or replace function accrue_loyalty_points()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_rate int; v_points int;
begin
  if new.customer_id is null then return new; end if;
  select cents_per_point into v_rate from loyalty_settings limit 1;
  if v_rate is null or v_rate <= 0 then return new; end if;
  v_points := floor(new.amount_cents::numeric / v_rate)::int;
  if v_points > 0 then
    insert into loyalty_movements (customer_id, points, payment_id, reason)
      values (new.customer_id, v_points, new.id, 'acquisto');
  end if;
  return new;
end;
$$;
revoke execute on function accrue_loyalty_points() from public, anon, authenticated;
create trigger payments_accrue_points
  after insert on payments
  for each row execute function accrue_loyalty_points();

-- Riscatto: scala i punti e restituisce lo sconto in centesimi interi.
-- Il chiamante lo registra come pagamento di metodo `altro`, che il layer fiscale
-- mappa su `nonRiscosso`: lo sconto finisce sullo scontrino senza scorciatoie.
create or replace function redeem_points(p_customer_id uuid, p_points int)
returns int language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_saldo int; v_value int;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato al riscatto' using errcode = '42501';
  end if;
  if p_points is null or p_points <= 0 then
    raise exception 'punti non validi' using errcode = '23514';
  end if;
  -- Blocca il cliente: due casse non possono riscattare lo stesso saldo insieme.
  perform 1 from customers where id = p_customer_id for update;
  if not found then
    raise exception 'cliente inesistente' using errcode = '23503';
  end if;
  select coalesce(sum(points), 0) into v_saldo
    from loyalty_movements where customer_id = p_customer_id;
  if v_saldo < p_points then
    raise exception 'punti insufficienti' using errcode = '23514';
  end if;
  select point_value_cents into v_value from loyalty_settings limit 1;
  insert into loyalty_movements (customer_id, points, reason)
    values (p_customer_id, -p_points, 'riscatto');
  return p_points * v_value;
end;
$$;
revoke execute on function redeem_points(uuid,int) from public, anon;
grant execute on function redeem_points(uuid,int) to authenticated;
