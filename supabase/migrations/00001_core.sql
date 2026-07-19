-- pgcrypto resta nello schema "extensions", dove Supabase lo preinstalla.
-- Spostarlo in "public" lo esporrebbe via PostgREST: le funzioni di una
-- extension mantengono l'EXECUTE di default a PUBLIC, quindi anon potrebbe
-- chiamare in RPC crypt/gen_salt/pgp_*/digest/hmac. Una sola POST su
-- rpc/crypt con gen_salt('bf',31) blocca un backend per 2^31 round bcrypt:
-- denial of service non autenticato. Le funzioni security definer qui sotto
-- risolvono crypt()/gen_salt() mettendo "extensions" nel loro search_path.
create extension if not exists pgcrypto with schema extensions;

-- Postazioni: ogni device è una postazione con un ruolo; il legame con Auth
-- passa da auth_user_id (un utente Supabase per postazione, creato dall'admin).
create table stations (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  role text not null check (role in ('cassa','sala','cucina','admin')),
  department text,
  printer_map jsonb not null default '{}'::jsonb,
  auth_user_id uuid unique references auth.users (id),
  created_at timestamptz not null default now()
);

-- Persone: il PIN non lascia mai il server (verify_pin sotto).
create table staff (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  pin_hash text not null,
  permissions text[] not null default '{}',
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table menu_categories (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  sort int not null default 0
);

create table menu_items (
  id uuid primary key default gen_random_uuid(),
  category_id uuid not null references menu_categories (id),
  name text not null,
  price_cents int not null check (price_cents >= 0),
  vat_rate numeric(4,2) not null default 10.00,
  department text not null,
  variants jsonb not null default '[]'::jsonb,
  allergens text[] not null default '{}',
  sold_out boolean not null default false,
  sort int not null default 0
);

alter table stations enable row level security;
alter table staff enable row level security;
alter table menu_categories enable row level security;
alter table menu_items enable row level security;

-- Le tabelle in "public" non sono più esposte di default ai ruoli Data API
-- (comportamento corrente della CLI: auto_expose_new_tables è deprecato e
-- disattivato). Senza queste grant di base, le row policy qui sotto non
-- verrebbero mai valutate: ogni query fallirebbe prima con "permission
-- denied for table ...". Le policy restano comunque il controllo per riga;
-- queste grant aprono solo la porta perché le policy possano applicarsi.
grant select, insert, update, delete on stations, menu_categories, menu_items
  to authenticated, service_role;
grant insert, update, delete on staff to authenticated, service_role;

-- Residuo delle default privileges di Supabase: anon e authenticated si
-- ritrovano TRUNCATE/TRIGGER/REFERENCES sulle tabelle nuove. TRUNCATE non
-- passa dalla RLS (svuoterebbe la tabella comunque) e TRIGGER/REFERENCES
-- non servono a un client. Via tutti e tre.
revoke truncate, trigger, references on stations, staff, menu_categories, menu_items
  from anon, authenticated;

-- Helper: ruolo della postazione loggata, letto dal JWT.
-- search_path esplicito con pg_temp per ULTIMO: senza, Postgres cerca prima
-- nello schema temporaneo, che è scrivibile da chiunque (CREATE TEMPORARY è
-- concesso a PUBLIC).
create or replace function station_role() returns text
language sql stable
set search_path = public, extensions, pg_temp as $$
  select coalesce(auth.jwt() -> 'app_metadata' ->> 'station_role', '')
$$;
revoke execute on function station_role from anon;
revoke execute on function station_role from public;
grant execute on function station_role to authenticated;

-- Lettura: tutte le postazioni autenticate leggono tutto (locale singolo).
create policy read_stations on stations for select to authenticated using (true);
create policy read_staff on staff for select to authenticated using (true);
create policy read_categories on menu_categories for select to authenticated using (true);
create policy read_items on menu_items for select to authenticated using (true);

-- Scrittura: solo la postazione admin (RLS grossolana per ruolo, spec §6).
create policy admin_write_stations on stations for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy admin_write_staff on staff for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy admin_write_categories on menu_categories for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy admin_write_items on menu_items for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- Il pin_hash non deve arrivare ai client: via il select generico,
-- concessi solo i campi pubblici.
revoke select on staff from authenticated;
grant select (id, name, permissions, active) on staff to authenticated;

-- Verifica PIN server-side.
-- volatile (non stable): è la volatilità corretta e toglie a PostgREST ogni
-- licenza di trattarla come cacheabile. Attenzione però: da sola NON basta a
-- chiudere il GET. Su PostgREST 14.14 (verificato) anche le funzioni volatile
-- rispondono su GET, quindi serve la guardia esplicita qui sotto: un PIN vivo
-- in querystring finirebbe nei log di proxy e gateway. PT405 -> HTTP 405.
-- Da psql request.method è NULL, quindi check_db.sh continua a funzionare.
-- search_path: "extensions" serve a risolvere crypt(), pg_temp va esplicitato
-- per ultimo o Postgres cercherebbe prima nello schema temporaneo, dove un
-- chiamante con DDL potrebbe piazzare una staff finta e farsi rispondere true
-- (la funzione è security definer, quindi gira senza RLS).
create or replace function verify_pin(p_staff_id uuid, p_pin text)
returns boolean language plpgsql security definer volatile
set search_path = public, extensions, pg_temp as $$
begin
  if current_setting('request.method', true) = 'GET' then
    raise exception 'verify_pin richiede POST: il PIN non va in querystring'
      using errcode = 'PT405';
  end if;
  return exists (
    select 1 from staff
    where id = p_staff_id and active and pin_hash = crypt(p_pin, pin_hash)
  );
end;
$$;
revoke execute on function verify_pin from anon;
-- Postgres concede EXECUTE a PUBLIC di default alla creazione di una funzione:
-- la revoke sopra da sola non basta, anon lo erediterebbe comunque da PUBLIC.
revoke execute on function verify_pin from public;
grant execute on function verify_pin to authenticated, service_role;

-- "Esaurito" può toccarlo qualsiasi postazione (cucina in primis), i prezzi no.
create or replace function set_sold_out(p_item_id uuid, p_flag boolean)
returns void language sql security definer
set search_path = public, extensions, pg_temp as $$
  update menu_items set sold_out = p_flag where id = p_item_id;
$$;
revoke execute on function set_sold_out from anon;
revoke execute on function set_sold_out from public;
grant execute on function set_sold_out to authenticated, service_role;

-- Realtime sugli aggiornamenti menu (esauriti in sala, spec §5 flusso 2).
alter publication supabase_realtime add table menu_items;
