-- 00054: il cliente prenota e disdice da solo.
--
-- La pagina pubblica non parla col database: chiama la Edge Function `prenota`,
-- che usa le quattro funzioni `web_booking_*` con la chiave di servizio. `anon`
-- resta senza niente, come prima.
--
-- Per dire se c'e' posto servono due cose che il locale finora teneva a mente:
-- quando si prendono i tavoli, e quanto ci resta chi arriva.

-- 1. LE REGOLE DEL LOCALE ---------------------------------------------------

-- Gli orari in cui si comincia a mangiare, non quelli di apertura della porta:
-- l'ultimo e' l'ultima prenotazione accettata. Un servizio non scavalca la
-- mezzanotte.
create table service_hours (
  id uuid primary key default gen_random_uuid(),
  weekday int not null check (weekday between 1 and 7),   -- 1 = lunedi' (ISO)
  first_seating time not null,
  last_seating time not null,
  check (last_seating >= first_seating)
);

create table closed_days (day date primary key);

-- Quanto resta un gruppo: vale la riga col numero di coperti piu' alto che non
-- supera quello della prenotazione. La riga da 1 c'e' sempre, cosi' una durata
-- si trova per tutti. Due ore e' quanto l'agenda ha sempre proposto.
create table stay_durations (
  min_covers int primary key check (min_covers > 0),
  minutes int not null check (minutes between 30 and 480)
);
insert into stay_durations values (1, 120);

alter table reservation_settings
  add column online_enabled boolean not null default false,
  -- Sopra questo numero si telefona: un gruppo grande si concorda.
  add column online_max_party int not null default 8 check (online_max_party between 1 and 50),
  -- I coperti lasciati alla pagina, dentro la capienza. `null` = tutti.
  add column online_max_covers int check (online_max_covers is null or online_max_covers > 0),
  add column online_notice_minutes int not null default 120
    check (online_notice_minutes between 0 and 10080),
  add column online_days_ahead int not null default 60 check (online_days_ahead between 1 and 365),
  add column slot_minutes int not null default 30 check (slot_minutes in (15, 30, 60));

-- Quello che la pagina mostra al cliente. Nome e recapito sono anche il titolare
-- del trattamento nell'informativa: senza, la pagina non si accende.
alter table venue_settings
  add column phone text not null default '' check (length(phone) <= 30),
  add column address text not null default '' check (length(address) <= 160);

alter table service_hours enable row level security;
alter table closed_days enable row level security;
alter table stay_durations enable row level security;
revoke all on table service_hours, closed_days, stay_durations from anon, authenticated;

-- Le regole si leggono e si scrivono intere: meta' orari vecchi e meta' nuovi
-- aprirebbero la pagina in un'ora sbagliata.
create or replace function booking_rules()
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('cassa', 'admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  return (select jsonb_build_object(
      'online_enabled', s.online_enabled,
      'online_max_party', s.online_max_party,
      'online_max_covers', s.online_max_covers,
      'online_notice_minutes', s.online_notice_minutes,
      'online_days_ahead', s.online_days_ahead,
      'slot_minutes', s.slot_minutes,
      'venue_name', v.name, 'venue_phone', v.phone, 'venue_address', v.address,
      'hours', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'weekday', h.weekday,
                 'first_seating', to_char(h.first_seating, 'HH24:MI'),
                 'last_seating', to_char(h.last_seating, 'HH24:MI'))
               order by h.weekday, h.first_seating) from service_hours h), '[]'::jsonb),
      'durations', (
        select jsonb_agg(jsonb_build_object('min_covers', d.min_covers, 'minutes', d.minutes)
               order by d.min_covers) from stay_durations d),
      'closed_days', coalesce((
        select jsonb_agg(to_char(c.day, 'YYYY-MM-DD') order by c.day) from closed_days c
         where c.day >= (now() at time zone 'Europe/Rome')::date), '[]'::jsonb))
    from reservation_settings s, venue_settings v);
end;
$$;

create or replace function save_booking_rules(p_rules jsonb)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if station_role() is distinct from 'admin' then
    raise exception 'solo l''amministrazione cambia le regole' using errcode = '42501';
  end if;
  -- Due salvataggi insieme mescolerebbero gli orari dell'uno e dell'altro.
  perform 1 from reservation_settings for update;

  update venue_settings
     set name = trim(p_rules->>'venue_name'), phone = trim(p_rules->>'venue_phone'),
         address = trim(p_rules->>'venue_address'), updated_at = now()
   where id;
  update reservation_settings
     set online_enabled = (p_rules->>'online_enabled')::boolean,
         online_max_party = (p_rules->>'online_max_party')::int,
         online_max_covers = (p_rules->>'online_max_covers')::int,
         online_notice_minutes = (p_rules->>'online_notice_minutes')::int,
         online_days_ahead = (p_rules->>'online_days_ahead')::int,
         slot_minutes = (p_rules->>'slot_minutes')::int
   where id;

  delete from service_hours where true;
  insert into service_hours (weekday, first_seating, last_seating)
    select (h->>'weekday')::int, (h->>'first_seating')::time, (h->>'last_seating')::time
      from jsonb_array_elements(p_rules->'hours') h;
  delete from stay_durations where true;
  insert into stay_durations (min_covers, minutes)
    select (d->>'min_covers')::int, (d->>'minutes')::int
      from jsonb_array_elements(p_rules->'durations') d;
  delete from closed_days where true;
  insert into closed_days (day)
    select distinct d::date from jsonb_array_elements_text(p_rules->'closed_days') d;

  if not exists (select 1 from stay_durations where min_covers = 1) then
    raise exception 'manca la durata per un coperto' using errcode = '23514';
  end if;
  if (p_rules->>'online_enabled')::boolean and (
       not exists (select 1 from service_hours)
       or exists (select 1 from venue_settings where name = '' or phone = '')) then
    raise exception 'per accendere la pagina servono nome, telefono e un orario'
      using errcode = 'EMWEB';
  end if;
end;
$$;

revoke execute on function booking_rules() from public, anon;
revoke execute on function save_booking_rules(jsonb) from public, anon;
grant execute on function booking_rules() to authenticated;
grant execute on function save_booking_rules(jsonb) to authenticated;

-- 2. I POSTI LIBERI ---------------------------------------------------------

-- `reservation_peak_covers` guardando solo le prenotazioni della pagina.
create or replace function interno.picco_web(p_starts_at timestamptz, p_ends_at timestamptz)
returns int language sql stable security definer
set search_path = public, pg_temp as $$
  with vive as (
    select starts_at, ends_at, covers from reservations
     where external_source = 'web' and status in ('attesa', 'confermata', 'arrivata')
       and starts_at < p_ends_at and ends_at > p_starts_at)
  select coalesce(max((select sum(v.covers) from vive v
                        where v.starts_at <= t.istante and v.ends_at > t.istante)), 0)::int
    from (select p_starts_at as istante
          union select starts_at from vive where starts_at > p_starts_at) t
$$;

-- Gli orari di un giorno per un gruppo, con scritto se c'e' posto. Senza una
-- capienza impostata il limite sono i posti ai tavoli: al telefono qualcuno se
-- ne accorge, qui no.
create or replace function interno.orari_web(p_day date, p_covers int)
returns table (starts_at timestamptz, ends_at timestamptz, libero boolean)
language sql stable security definer
set search_path = public, pg_temp as $$
  with s as (
    select *, coalesce(max_covers, (select coalesce(sum(seats), 0)::int from tables)) as posti
      from reservation_settings),
  durata as (
    select make_interval(mins => minutes) as quanto from stay_durations
     where min_covers <= p_covers order by min_covers desc limit 1),
  orari as (
    select distinct g at time zone 'Europe/Rome' as inizio
      from s, service_hours h,
           generate_series(p_day + h.first_seating, p_day + h.last_seating,
                           make_interval(mins => s.slot_minutes)) g
     where h.weekday = extract(isodow from p_day)
       and s.online_enabled
       and p_covers between 1 and s.online_max_party
       and p_day <= (now() at time zone 'Europe/Rome')::date + s.online_days_ahead
       and not exists (select 1 from closed_days c where c.day = p_day))
  select o.inizio, o.inizio + d.quanto,
         reservation_peak_covers(o.inizio, o.inizio + d.quanto) + p_covers <= s.posti
           and (s.online_max_covers is null
                or interno.picco_web(o.inizio, o.inizio + d.quanto) + p_covers <= s.online_max_covers)
    from orari o, durata d, s
   where o.inizio >= now() + make_interval(mins => s.online_notice_minutes)
   order by o.inizio
$$;

-- 3. LA PAGINA --------------------------------------------------------------

-- Da quale rete e' arrivata una prenotazione, come impronta: serve solo a
-- fermare chi ne manda a raffica, e dopo un giorno si butta (ogni ora, perche'
-- l'informativa della pagina dice un giorno e non due).
create table web_booking_origins (
  reservation_id uuid primary key references reservations (id) on delete cascade,
  origin_hash text not null,
  created_at timestamptz not null default now()
);
create index web_booking_origins_recent on web_booking_origins (origin_hash, created_at);
alter table web_booking_origins enable row level security;
revoke all on table web_booking_origins from anon, authenticated;
select cron.schedule('pulisci-origini-web', '15 * * * *',
  $$delete from public.web_booking_origins where created_at < now() - interval '1 day'$$);

create or replace function web_booking_info()
returns jsonb language sql stable security definer
set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'enabled', s.online_enabled, 'name', v.name, 'phone', v.phone, 'address', v.address,
    'max_party', s.online_max_party,
    'first_day', (now() at time zone 'Europe/Rome')::date,
    'last_day', (now() at time zone 'Europe/Rome')::date + s.online_days_ahead)
    from reservation_settings s, venue_settings v
$$;

create or replace function web_booking_slots(p_day date, p_covers int)
returns jsonb language sql stable security definer
set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'starts_at', o.starts_at,
           'time', to_char(o.starts_at at time zone 'Europe/Rome', 'HH24:MI'),
           'available', o.libero) order by o.starts_at), '[]'::jsonb)
    from interno.orari_web(p_day, p_covers) o
$$;

-- La chiave la inventa il telefono del cliente e fa due mestieri: rimandare la
-- stessa richiesta non prenota due volte, e chi ce l'ha puo' disdire. Qui ne
-- resta solo l'impronta, come per una password.
create or replace function interno.impronta_web(p_key text)
returns text language plpgsql immutable
set search_path = public, pg_temp as $$
begin
  if p_key is null or p_key !~ '^[0-9a-f]{32}$' then
    raise exception 'chiave non valida' using errcode = '22023';
  end if;
  return encode(sha256(convert_to(p_key, 'UTF8')), 'hex');
end;
$$;

create or replace function web_booking_get(p_key text)
returns jsonb language sql stable security definer
set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'name', r.customer_name, 'covers', r.covers, 'status', r.status,
    'starts_at', r.starts_at, 'ends_at', r.ends_at,
    'day', to_char(r.starts_at at time zone 'Europe/Rome', 'YYYY-MM-DD'),
    'time', to_char(r.starts_at at time zone 'Europe/Rome', 'HH24:MI'),
    'cancellable', r.status in ('attesa', 'confermata') and r.starts_at > now())
    from reservations r
   where r.external_source = 'web' and r.external_ref = interno.impronta_web(p_key)
     and r.ends_at > now() - interval '1 day'
$$;

create or replace function web_booking_create(
  p_key text, p_starts_at timestamptz, p_covers int,
  p_name text, p_phone text, p_note text, p_origin text)
returns jsonb language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_ref text := interno.impronta_web(p_key);
  v_name text := trim(coalesce(p_name, ''));
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_cifre text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
  v_orario record;
  v_id uuid;
begin
  -- Lo stesso lock dell'agenda: la pagina e la cassa non si contendono gli
  -- ultimi posti.
  perform pg_advisory_xact_lock(hashtext('reservation_capacity'));
  if exists (select 1 from reservations where external_source = 'web' and external_ref = v_ref) then
    return web_booking_get(p_key);
  end if;

  if length(v_name) not between 2 and 80 or length(v_cifre) not between 8 and 15
     or length(coalesce(v_note, '')) > 300 then
    raise exception 'nome, telefono o nota non validi' using errcode = '23514';
  end if;
  if (select count(*) from web_booking_origins
       where origin_hash = p_origin and created_at > now() - interval '1 hour') >= 5
     or (select count(*) from reservations
          where external_source = 'web' and status in ('attesa', 'confermata')
            and starts_at > now()
            and interno.cifre_telefono(phone) = interno.cifre_telefono(p_phone)) >= 3 then
    raise exception 'troppe prenotazioni' using errcode = 'EMLIM';
  end if;

  select * into v_orario
    from interno.orari_web((p_starts_at at time zone 'Europe/Rome')::date, p_covers) o
   where o.starts_at = p_starts_at and o.libero;
  if not found then
    raise exception 'orario non disponibile' using errcode = 'EMCAP';
  end if;

  insert into reservations (customer_name, phone, starts_at, ends_at, covers, status, note,
                            external_source, external_ref)
    values (v_name, trim(p_phone), v_orario.starts_at, v_orario.ends_at, p_covers, 'confermata',
            v_note, 'web', v_ref)
    returning id into v_id;
  insert into web_booking_origins (reservation_id, origin_hash) values (v_id, p_origin);
  return web_booking_get(p_key);
end;
$$;

-- `null` se la chiave non dice niente. Disdire due volte non e' un errore.
create or replace function web_booking_cancel(p_key text)
returns jsonb language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_riga reservations;
begin
  select * into v_riga from reservations
   where external_source = 'web' and external_ref = interno.impronta_web(p_key) for update;
  if not found then
    return null;
  end if;
  if v_riga.status <> 'disdetta' then
    if v_riga.status not in ('attesa', 'confermata') or v_riga.starts_at <= now() then
      raise exception 'la prenotazione non si disdice piu' using errcode = '23514';
    end if;
    update reservations set status = 'disdetta' where id = v_riga.id;
  end if;
  return web_booking_get(p_key);
end;
$$;

revoke execute on function web_booking_info() from public, anon, authenticated;
revoke execute on function web_booking_slots(date, int) from public, anon, authenticated;
revoke execute on function web_booking_get(text) from public, anon, authenticated;
revoke execute on function web_booking_create(text, timestamptz, int, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function web_booking_cancel(text) from public, anon, authenticated;
grant execute on function web_booking_info() to service_role;
grant execute on function web_booking_slots(date, int) to service_role;
grant execute on function web_booking_get(text) to service_role;
grant execute on function web_booking_create(text, timestamptz, int, text, text, text, text)
  to service_role;
grant execute on function web_booking_cancel(text) to service_role;
revoke all on all functions in schema interno from public, anon, authenticated;
