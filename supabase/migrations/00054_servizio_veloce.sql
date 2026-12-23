-- 00054: il servizio piu' veloce (1.1).
--
-- Quattro cose che la sala teneva a mente: quali tavoli vanno sparecchiati,
-- quanto ci resta la gente, chi aspetta alla porta, e chi e' il cliente che si
-- siede.

-- Il controllo di ruolo di quasi tutte le funzioni qui sotto.
create or replace function interno.solo_servizio()
returns void language plpgsql stable security definer
set search_path = public, pg_temp as $$
begin
  if station_role() is null or station_role() not in ('sala', 'cassa', 'admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
end;
$$;


-- 1. IL TAVOLO DA PULIRE ----------------------------------------------------
--
-- Si accende quando il conto si chiude e si spegne quando qualcuno lo dice, o
-- quando il tavolo si riapre: chi non usa lo stato non ha un tocco in piu' da
-- fare. Dopo un'ora la vista lo dimentica da sola.
alter table tables add column cleaning_since timestamptz;

create or replace function interno.segna_da_pulire()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if new.table_id is null then
    return new;
  end if;
  if new.status = 'aperto' then
    update tables set cleaning_since = null
     where id = new.table_id and cleaning_since is not null;
  end if;
  -- Il tavolo lasciato: dal conto che si chiude, o da chi si e' spostato altrove.
  if tg_op = 'UPDATE' and old.status = 'aperto' and old.channel = 'sala'
     and (new.status = 'chiuso' or new.table_id <> old.table_id) then
    update tables t set cleaning_since = now()
      from rooms r
     where t.id = old.table_id and r.id = t.room_id and not r.is_counter;
  end if;
  return new;
end;
$$;
create trigger orders_mark_table_cleaning
  after insert or update of status, table_id on orders
  for each row execute function interno.segna_da_pulire();

create or replace function mark_table_clean(p_table_id uuid)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  perform interno.solo_servizio();
  update tables set cleaning_since = null where id = p_table_id;
end;
$$;

-- La mappa ascoltava gia' questa tabella, ma il database non la annunciava.
alter publication supabase_realtime add table tables;

-- Corpo di 00042, con una colonna in coda.
create or replace view table_status with (security_invoker = true) as
  select t.id as table_id, t.room_id, t.name, t.seats, t.pos_x, t.pos_y, t.shape,
         o.id as order_id, o.covers, o.opened_at,
         (o.id is not null) as occupied,
         r.starts_at as reserved_at, r.customer_name as reserved_name,
         coalesce(p.ready_count, 0) as ready_count,
         rm.is_counter,
         o.bill_requested_at,
         case when o.id is null and t.cleaning_since > now() - interval '1 hour'
              then t.cleaning_since end as cleaning_since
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

-- 2. QUANTO RESTA UN TAVOLO -------------------------------------------------
--
-- Quattro fasce di coperti. Vale la durata scritta dal locale, se c'e'; se no
-- quella vera, letta dai conti chiusi negli ultimi novanta giorni: il tempo
-- entro cui si alzano tre tavoli su quattro. Con meno di venti conti la fascia
-- non dice niente, e restano le due ore di sempre.
create table stay_overrides (
  min_covers int primary key check (min_covers in (1, 3, 5, 7)),
  minutes int not null check (minutes between 30 and 480)
);
alter table stay_overrides enable row level security;
revoke all on table stay_overrides from anon, authenticated;

create or replace function interno.fascia_coperti(p_covers int)
returns int language sql immutable as $$
  select case when p_covers <= 2 then 1 when p_covers <= 4 then 3
              when p_covers <= 6 then 5 else 7 end
$$;

-- Una riga per fascia con `room_id` nullo, e una per le sale che hanno
-- abbastanza conti da farsi una durata loro.
create or replace function interno.durate()
returns table (min_covers int, room_id uuid, minutes int, samples int, manual boolean)
language sql stable security definer
set search_path = public, pg_temp as $$
  with conti as (
    select interno.fascia_coperti(o.covers) as fascia, t.room_id as sala,
           extract(epoch from o.closed_at - o.opened_at) / 60 as minuti
      from orders o
      join tables t on t.id = o.table_id
      join rooms r on r.id = t.room_id
     where o.status = 'chiuso' and o.channel = 'sala' and not r.is_counter
       and o.closed_at > now() - interval '90 days'
       and o.closed_at - o.opened_at between interval '15 minutes' and interval '6 hours'),
  misure as (
    select fascia, sala, count(*)::int as quanti,
           greatest(30, ceil(percentile_cont(0.75) within group (order by minuti) / 15) * 15)::int as minuti
      from conti group by grouping sets ((fascia), (fascia, sala)))
  select f.fascia, null::uuid,
         coalesce(s.minutes, case when m.quanti >= 20 then m.minuti end, 120),
         coalesce(m.quanti, 0), s.minutes is not null
    from (values (1), (3), (5), (7)) f (fascia)
    left join stay_overrides s on s.min_covers = f.fascia
    left join misure m on m.fascia = f.fascia and m.sala is null
  union all
  select m.fascia, m.sala, m.minuti, m.quanti, false
    from misure m
   where m.sala is not null and m.quanti >= 20
     and not exists (select 1 from stay_overrides s where s.min_covers = m.fascia)
$$;

create or replace function stay_estimates()
returns table (min_covers int, room_id uuid, minutes int, samples int, manual boolean)
language plpgsql stable security definer
set search_path = public, pg_temp as $$
begin
  perform interno.solo_servizio();
  return query select * from interno.durate() d order by d.min_covers, d.room_id nulls first;
end;
$$;

-- `null` torna alla durata misurata.
create or replace function set_stay(p_min_covers int, p_minutes int)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if station_role() is distinct from 'admin' then
    raise exception 'solo l''amministrazione cambia le durate' using errcode = '42501';
  end if;
  if p_minutes is null then
    delete from stay_overrides where min_covers = p_min_covers;
  else
    insert into stay_overrides values (p_min_covers, p_minutes)
      on conflict (min_covers) do update set minutes = excluded.minutes;
  end if;
end;
$$;

-- 3. LA LISTA D'ATTESA ------------------------------------------------------

-- Il nome serve finche' uno aspetta: il giorno dopo la riga non c'e' piu'.
create table waitlist_entries (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 80),
  covers int not null check (covers between 1 and 99),
  phone text check (length(phone) <= 30),
  note text check (length(note) <= 200),
  status text not null default 'attesa' check (status in ('attesa', 'seduto', 'rinuncia')),
  created_at timestamptz not null default now(),
  order_id uuid references orders (id) on delete set null
);
create index waitlist_waiting on waitlist_entries (created_at) where status = 'attesa';
alter table waitlist_entries enable row level security;
revoke all on table waitlist_entries from anon, authenticated;
select cron.schedule('pulisci-lista-attesa', '40 3 * * *',
  $$delete from public.waitlist_entries where created_at < now() - interval '12 hours'$$);

-- `p_id` lo sceglie chi chiama: rimandare la stessa richiesta non mette in coda
-- due volte lo stesso gruppo.
create or replace function join_waitlist(
  p_id uuid, p_name text, p_covers int, p_phone text, p_note text)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  perform interno.solo_servizio();
  insert into waitlist_entries (id, name, covers, phone, note)
    values (p_id, trim(p_name), p_covers, nullif(trim(p_phone), ''), nullif(trim(p_note), ''))
    on conflict (id) do nothing;
end;
$$;

create or replace function leave_waitlist(p_id uuid)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  perform interno.solo_servizio();
  update waitlist_entries set status = 'rinuncia' where id = p_id and status = 'attesa';
end;
$$;

-- Quanto resta un gruppo cosi' in quella sala: la durata della sala, se ne ha
-- una sua, se no quella della fascia.
create or replace function interno.durata(p_covers int, p_room uuid)
returns interval language sql stable security definer
set search_path = public, pg_temp as $$
  select make_interval(mins => d.minutes) from interno.durate() d
   where d.min_covers = interno.fascia_coperti(p_covers)
     and (d.room_id = p_room or d.room_id is null)
   order by d.room_id nulls last limit 1
$$;

-- Chi aspetta, in ordine d'arrivo, con il tavolo proposto. Il primo della coda
-- sceglie per primo, e un tavolo si propone a un gruppo solo. Fra i tavoli
-- liberi vince il pulito e poi il piu' piccolo che basta; se non ce ne sono,
-- quello che si libera prima. Resta fuori il tavolo con una prenotazione che
-- arriverebbe a meta' cena. Chi e' oltre la durata prevista, o ha chiesto il
-- conto, si conta come libero fra dieci minuti: meglio di cosi' non si sa.
create or replace function waitlist()
returns table (id uuid, name text, covers int, phone text, note text, created_at timestamptz,
               table_id uuid, table_name text, free_at timestamptz, table_free boolean,
               needs_cleaning boolean)
language plpgsql stable security definer
set search_path = public, pg_temp as $$
#variable_conflict use_column
declare v_attesa waitlist_entries; v_tavolo record; v_presi uuid[] := '{}';
begin
  perform interno.solo_servizio();
  for v_attesa in
    select * from waitlist_entries w
     where w.status = 'attesa' and w.created_at > now() - interval '12 hours'
     order by w.created_at, w.id
  loop
    select c.* into v_tavolo
      from (
        select t.id, t.name, t.seats, t.room_id, o.id is null as libero,
               o.id is null and coalesce(t.cleaning_since > now() - interval '1 hour', false) as sporco,
               case when o.id is null then now()
                    when o.bill_requested_at is not null then now() + interval '10 minutes'
                    else greatest(o.opened_at + interno.durata(o.covers, t.room_id),
                                  now() + interval '10 minutes') end as quando
          from tables t
          join rooms r on r.id = t.room_id and not r.is_counter
          left join orders o on o.table_id = t.id and o.status = 'aperto'
         where t.seats >= v_attesa.covers and t.id <> all (v_presi)) c
     where not exists (
        select 1 from reservations p
         where p.table_id = c.id and p.status in ('attesa', 'confermata')
           -- Chi e' in ritardo di mezz'ora non tiene piu' il tavolo.
           and p.starts_at > now() - interval '30 minutes'
           and p.starts_at < c.quando + interno.durata(v_attesa.covers, c.room_id)
           and p.ends_at > c.quando)
     order by c.libero desc, c.sporco, case when c.libero then c.seats end, c.quando, c.seats, c.name
     limit 1;
    if found then
      v_presi := v_presi || v_tavolo.id;
    end if;
    id := v_attesa.id; name := v_attesa.name; covers := v_attesa.covers;
    phone := v_attesa.phone; note := v_attesa.note; created_at := v_attesa.created_at;
    table_id := v_tavolo.id; table_name := v_tavolo.name; free_at := v_tavolo.quando;
    table_free := coalesce(v_tavolo.libero, false);
    needs_cleaning := coalesce(v_tavolo.sporco, false);
    return next;
  end loop;
end;
$$;

-- Fa sedere chi aspetta. Rimandata dopo una risposta persa restituisce lo stesso
-- conto. Se nel frattempo il tavolo l'ha preso qualcun altro rifiuta con
-- `EMOCC`, invece di mettere due gruppi sullo stesso conto.
create or replace function seat_waitlist(p_id uuid, p_table_id uuid, p_waiter_id uuid)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_attesa waitlist_entries; v_order uuid;
begin
  perform interno.solo_servizio();
  select * into v_attesa from waitlist_entries where id = p_id for update;
  if not found or v_attesa.status = 'rinuncia' then
    raise exception 'non e piu in lista' using errcode = '23503';
  end if;
  if v_attesa.status = 'seduto' then
    return v_attesa.order_id;
  end if;
  v_order := open_order(p_table_id, v_attesa.covers, p_waiter_id);
  -- `open_order` restituisce il conto che trova: se non e' nato adesso, il
  -- tavolo era gia' di qualcuno.
  if (select opened_at from orders where id = v_order) <> now() then
    raise exception 'il tavolo e occupato' using errcode = 'EMOCC';
  end if;
  update waitlist_entries set status = 'seduto', order_id = v_order where id = p_id;
  return v_order;
end;
$$;

-- 4. LA SCHEDA DEL CLIENTE --------------------------------------------------
--
-- Le allergie di una persona sono dati sulla salute: si scrivono solo con il
-- suo consenso, che resta con la data e chi l'ha raccolto. La tabella non si
-- legge direttamente: passa tutto dalle funzioni qui sotto.
create table customer_profiles (
  customer_id uuid primary key references customers (id) on delete cascade,
  note text check (length(note) <= 500),
  tags text[] not null default '{}' check (cardinality(tags) <= 10),
  allergies text check (length(allergies) between 1 and 300),
  allergies_consent_at timestamptz,
  allergies_consent_staff_id uuid references staff (id),
  constraint allergies_need_consent
    check ((allergies is null) = (allergies_consent_at is null))
);
alter table customer_profiles enable row level security;
revoke all on table customer_profiles from anon, authenticated;

-- I conti di un cliente: quelli delle sue prenotazioni, quelli pagati con la sua
-- tessera e quelli lasciati in sospeso a suo nome.
create or replace function interno.conti_di(p_cliente uuid)
returns setof orders language sql stable security definer
set search_path = public, pg_temp as $$
  select o.* from orders o
   where o.status = 'chiuso' and o.id in (
     select r.order_id from interno.prenotazioni_di(p_cliente) r where r.order_id is not null
     union select p.order_id from payments p where p.customer_id = p_cliente
     union select s.id from orders s where s.settled_customer_id = p_cliente)
$$;
create index if not exists payments_by_customer on payments (customer_id)
  where customer_id is not null;

create or replace function customer_card(p_customer_id uuid)
returns table (customer_id uuid, name text, note text, tags text[], allergies text,
               allergies_consent_at timestamptz, visits int, last_visit timestamptz,
               spent_cents bigint, no_shows int, favourites text[])
language plpgsql stable security definer
set search_path = public, pg_temp as $$
#variable_conflict use_column
begin
  perform interno.solo_servizio();
  return query
    with conti as materialized (select o.id, o.opened_at from interno.conti_di(p_customer_id) o)
    select c.id, c.name, p.note, coalesce(p.tags, '{}'), p.allergies, p.allergies_consent_at,
           (select count(*)::int from conti),
           (select max(opened_at) from conti),
           (select coalesce(sum(m.amount_cents), 0)::bigint
              from payments m where m.order_id in (select id from conti)),
           (select count(*)::int from interno.prenotazioni_di(p_customer_id) r
             where r.status = 'no_show'),
           array(select l.item_name from order_lines l
                  where l.order_id in (select id from conti) and l.parent_line_id is null
                  group by l.item_name
                  order by sum(l.quantity) desc, l.item_name limit 5)
      from customers c
      left join customer_profiles p on p.customer_id = c.id
     where c.id = p_customer_id and c.anonymized_at is null;
end;
$$;

-- Scrive la scheda. `p_consent` dice che il cliente ha acconsentito adesso a far
-- segnare le sue allergie; un consenso gia' dato vale finche' il testo non
-- cambia. Testo vuoto = allergie e consenso cancellati insieme.
create or replace function save_customer_profile(
  p_customer_id uuid, p_note text, p_tags text[], p_allergies text, p_consent boolean)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_staff uuid;
  v_allergie text := nullif(trim(p_allergies), '');
  v_prima customer_profiles;
  v_etichette text[];
begin
  if station_role() is null or station_role() not in ('cassa', 'admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  v_staff := interno.chi_agisce(null, null);
  perform 1 from customers where id = p_customer_id and anonymized_at is null for update;
  if not found then
    raise exception 'cliente inesistente' using errcode = '23503';
  end if;
  select coalesce(array_agg(distinct left(trim(e), 30)), '{}') into v_etichette
    from unnest(p_tags) e where trim(e) <> '';
  select * into v_prima from customer_profiles where customer_id = p_customer_id;
  if v_allergie is not null and not coalesce(p_consent, false)
     and v_allergie is distinct from v_prima.allergies then
    raise exception 'serve il consenso del cliente per segnare le allergie'
      using errcode = 'EMCON';
  end if;
  insert into customer_profiles as c
      (customer_id, note, tags, allergies, allergies_consent_at, allergies_consent_staff_id)
    values (p_customer_id, nullif(trim(p_note), ''), v_etichette, v_allergie,
            case when v_allergie is null then null
                 when v_allergie = v_prima.allergies then v_prima.allergies_consent_at
                 else now() end,
            case when v_allergie is null then null
                 when v_allergie = v_prima.allergies then v_prima.allergies_consent_staff_id
                 else v_staff end)
    on conflict (customer_id) do update
      set note = excluded.note, tags = excluded.tags, allergies = excluded.allergies,
          allergies_consent_at = excluded.allergies_consent_at,
          allergies_consent_staff_id = excluded.allergies_consent_staff_id;
end;
$$;

-- 5. IL FOGLIO DEL SERVIZIO, E CHI E' SEDUTO --------------------------------

-- Le prenotazioni attive fra due istanti con quello che serve sapere prima di
-- aprire. Senza tavolo in fondo alla loro ora: sono quelle da sistemare.
create or replace function service_sheet(p_from timestamptz, p_to timestamptz)
returns table (reservation_id uuid, starts_at timestamptz, customer_name text, covers int,
               room_name text, table_name text, seats int, status text, note text,
               order_id uuid, customer_id uuid, tags text[], allergies text,
               profile_note text, visits int)
language plpgsql stable security definer
set search_path = public, pg_temp as $$
#variable_conflict use_column
begin
  perform interno.solo_servizio();
  return query
    select r.id, r.starts_at, r.customer_name, r.covers, s.name, t.name, t.seats, r.status,
           r.note, r.order_id, c.id, coalesce(p.tags, '{}'), p.allergies, p.note,
           case when c.id is null then 0
                else (select count(*)::int from interno.conti_di(c.id)) end
      from reservations r
      left join tables t on t.id = r.table_id
      left join rooms s on s.id = t.room_id
      left join customers c on c.id = r.customer_id and c.anonymized_at is null
      left join customer_profiles p on p.customer_id = c.id
     where r.starts_at >= p_from and r.starts_at < p_to and r.status <> 'no_show'
     order by r.starts_at, t.name nulls last, r.customer_name;
end;
$$;

-- Chi e' seduto a questo conto, se e' arrivato con una prenotazione.
create or replace function order_guest(p_order_id uuid)
returns table (customer_name text, note text, customer_id uuid, tags text[],
               allergies text, profile_note text, visits int)
language plpgsql stable security definer
set search_path = public, pg_temp as $$
#variable_conflict use_column
begin
  perform interno.solo_servizio();
  return query
    select r.customer_name, r.note, c.id, coalesce(p.tags, '{}'), p.allergies, p.note,
           case when c.id is null then 0
                else (select count(*)::int from interno.conti_di(c.id)) end
      from reservations r
      left join customers c on c.id = r.customer_id and c.anonymized_at is null
      left join customer_profiles p on p.customer_id = c.id
     where r.order_id = p_order_id
     order by r.starts_at, r.id;
end;
$$;

-- 6. ESPORTARE E CANCELLARE -------------------------------------------------

-- La scheda se ne va insieme al nome, per qualunque strada il cliente diventi
-- anonimo.
create or replace function interno.cancella_scheda()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  delete from customer_profiles where customer_id = new.id;
  return new;
end;
$$;
create trigger customers_erase_profile after update of anonymized_at on customers
  for each row when (new.anonymized_at is not null)
  execute function interno.cancella_scheda();

-- Corpo di 00050, con la scheda in piu'.
create or replace function export_customer(p_customer_id uuid)
returns text language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid; v_cliente customers; v_dati jsonb;
begin
  v_staff := interno.controlla_privacy();
  select * into v_cliente from customers where id = p_customer_id and anonymized_at is null;
  if not found then
    raise exception 'cliente inesistente' using errcode = '23503';
  end if;
  v_dati := jsonb_build_object(
    'esportato_il', now(),
    'cliente', jsonb_build_object(
      'nome', v_cliente.name, 'contatto', v_cliente.contact,
      'tessera', v_cliente.card_code, 'registrato_il', v_cliente.created_at),
    'scheda', (
      select jsonb_build_object('note', c.note, 'etichette', c.tags, 'allergie', c.allergies,
                                'consenso_allergie_il', c.allergies_consent_at)
        from customer_profiles c where c.customer_id = p_customer_id),
    'punti', coalesce((
      select jsonb_agg(jsonb_build_object('data', m.created_at, 'punti', m.points,
                                          'motivo', m.reason) order by m.created_at)
        from loyalty_movements m where m.customer_id = p_customer_id), '[]'::jsonb),
    'pagamenti', coalesce((
      select jsonb_agg(jsonb_build_object('data', p.created_at, 'metodo', p.method,
                                          'importo_cents', p.amount_cents,
                                          'documento', p.fiscal_document) order by p.created_at)
        from payments p where p.customer_id = p_customer_id), '[]'::jsonb),
    'conti_in_sospeso', coalesce((
      select jsonb_agg(jsonb_build_object('aperto_il', o.opened_at, 'chiuso_il', o.closed_at)
                       order by o.closed_at)
        from orders o where o.settled_customer_id = p_customer_id), '[]'::jsonb),
    'prenotazioni', coalesce((
      select jsonb_agg(jsonb_build_object('nome', r.customer_name, 'telefono', r.phone,
                                          'dalle', r.starts_at, 'alle', r.ends_at,
                                          'coperti', r.covers, 'stato', r.status,
                                          'nota', r.note, 'portale', r.external_source)
                       order by r.starts_at)
        from interno.prenotazioni_di(p_customer_id) r), '[]'::jsonb));
  perform interno.registra('cliente_esportato', v_staff, null, null,
    jsonb_build_object('cliente', p_customer_id));
  return jsonb_pretty(v_dati);
end;
$$;

-- 7. CHI PUO' CHIAMARE ------------------------------------------------------
revoke execute on function mark_table_clean(uuid) from public, anon;
grant execute on function mark_table_clean(uuid) to authenticated;
revoke execute on function stay_estimates() from public, anon;
grant execute on function stay_estimates() to authenticated;
revoke execute on function set_stay(int, int) from public, anon;
grant execute on function set_stay(int, int) to authenticated;
revoke execute on function join_waitlist(uuid, text, int, text, text) from public, anon;
grant execute on function join_waitlist(uuid, text, int, text, text) to authenticated;
revoke execute on function leave_waitlist(uuid) from public, anon;
grant execute on function leave_waitlist(uuid) to authenticated;
revoke execute on function waitlist() from public, anon;
grant execute on function waitlist() to authenticated;
revoke execute on function seat_waitlist(uuid, uuid, uuid) from public, anon;
grant execute on function seat_waitlist(uuid, uuid, uuid) to authenticated;
revoke execute on function customer_card(uuid) from public, anon;
grant execute on function customer_card(uuid) to authenticated;
revoke execute on function save_customer_profile(uuid, text, text[], text, boolean) from public, anon;
grant execute on function save_customer_profile(uuid, text, text[], text, boolean) to authenticated;
revoke execute on function service_sheet(timestamptz, timestamptz) from public, anon;
grant execute on function service_sheet(timestamptz, timestamptz) to authenticated;
revoke execute on function order_guest(uuid) from public, anon;
grant execute on function order_guest(uuid) to authenticated;
revoke all on all functions in schema interno from public, anon, authenticated;
