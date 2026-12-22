-- Identita', permessi e registro delle azioni (Piano 16).
--
-- L'audit del 6 agosto (§C1, §C2) lo diceva in una riga: l'app non produce
-- prove. Le RLS guardano il ruolo della POSTAZIONE, mai la persona; le RPC
-- ricevono lo `staff_id` dal client, cioe' un'autocertificazione; dei permessi
-- in `staff.permissions` ne era applicato uno solo; `cancel_order` non sapeva
-- chi annullava.
--
-- Da qui:
--   1. il PIN corretto apre un TURNO lato server (`staff_sessions`), legato
--      all'utente di autenticazione della postazione;
--   2. le RPC sensibili prendono la persona dal turno, non dal parametro, e
--      controllano che abbia il permesso;
--   3. ogni azione sensibile finisce in `action_log`, che non si modifica e
--      non si cancella.
--
-- **Il contesto di servizio.** Un JWT di una postazione ha sempre `sub`. Chi
-- chiama senza (`auth.uid()` nullo: le Edge Functions con la service role, la
-- manutenzione da SQL, gli harness) non e' una persona davanti a un iPad: per
-- lui vale ancora l'identita' dichiarata e i permessi non si controllano. Non
-- e' un'apertura: `anon` non esegue nessuna di queste funzioni, e un JWT
-- `authenticated` senza `sub` lo firma solo chi ha il segreto del progetto.

create schema if not exists interno;
revoke all on schema interno from public, anon, authenticated;

-- 1. IL TURNO ---------------------------------------------------------------
--
-- Una riga per ogni volta che qualcuno entra con il PIN su una postazione. Un
-- solo turno aperto per postazione: chi entra chiude quello di prima.
create table staff_sessions (
  id uuid primary key default gen_random_uuid(),
  station_user_id uuid not null,
  staff_id uuid not null references staff (id),
  opened_at timestamptz not null default now(),
  closed_at timestamptz
);
create unique index staff_sessions_one_open
  on staff_sessions (station_user_id) where closed_at is null;
create index staff_sessions_by_staff on staff_sessions (staff_id, opened_at);

alter table staff_sessions enable row level security;
revoke all on table staff_sessions from anon, authenticated;
grant select on staff_sessions to authenticated;
create policy admin_reads_staff_sessions on staff_sessions for select to authenticated
  using (station_role() = 'admin');

-- Un turno dimenticato aperto non vale per sempre: dopo sedici ore (un doppio
-- turno lungo) la postazione deve rientrare con il PIN.
create or replace function current_staff_id()
returns uuid language sql stable security definer
set search_path = public, pg_temp as $$
  select s.staff_id
    from staff_sessions s join staff st on st.id = s.staff_id and st.active
   where s.station_user_id = auth.uid()
     and s.closed_at is null
     and s.opened_at > now() - interval '16 hours'
$$;
revoke execute on function current_staff_id() from public, anon;
grant execute on function current_staff_id() to authenticated;

-- 2. I PERMESSI -------------------------------------------------------------
--
-- Il vocabolario applicato dal server:
--   titolare       tutto quello che segue;
--   cassiere       incassare, registrare mance, riscattare punti;
--   sconto         applicare uno sconto al conto;
--   annulla_conto  annullare un conto aperto;
--   reso           emettere un reso;
--   prezzo_libero  derogare al listino (gia' dalla 00014) e cambiarlo a un conto.
-- `cameriere` e `cuoco` descrivono il mestiere e non sbloccano niente.
create or replace function has_permission(p_permission text)
returns boolean language plpgsql stable security definer
set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then
    return true;   -- contesto di servizio, vedi l'intestazione
  end if;
  return exists (
    select 1 from staff
     where id = current_staff_id() and active
       and (p_permission = any (permissions) or 'titolare' = any (permissions)));
end;
$$;
revoke execute on function has_permission(text) from public, anon;
grant execute on function has_permission(text) to authenticated;

-- La persona che sta agendo, con il permesso richiesto. Rifiuta con `42501`
-- una postazione senza turno aperto e una persona senza il permesso.
create or replace function interno.chi_agisce(p_permission text, p_dichiarato uuid)
returns uuid language plpgsql stable security definer
set search_path = public, pg_temp as $$
declare v_staff uuid;
begin
  if auth.uid() is null then
    return p_dichiarato;
  end if;
  v_staff := current_staff_id();
  if v_staff is null then
    raise exception 'nessun turno aperto: rientra con il PIN' using errcode = '42501';
  end if;
  if p_permission is not null and not has_permission(p_permission) then
    raise exception 'permesso mancante: %', p_permission using errcode = '42501';
  end if;
  return v_staff;
end;
$$;

-- Chi era gia' cassiere continua a fare quello che faceva: senza, la prima
-- sera dopo l'aggiornamento nessuno potrebbe piu' annullare un conto.
update staff
   set permissions = array(select distinct unnest(permissions || '{sconto,annulla_conto,reso}'::text[])
                           order by 1)
 where 'cassiere' = any (permissions);

-- 3. IL REGISTRO DELLE AZIONI -----------------------------------------------
create table action_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  action text not null check (action in (
    'turno_aperto', 'turno_chiuso', 'pin_errato', 'annullamento', 'sconto',
    'reso', 'prezzo_libero', 'cambio_listino', 'riscatto_punti')),
  staff_id uuid references staff (id),
  station_user_id uuid,
  station_role text,
  order_id uuid references orders (id),
  amount_cents bigint,
  detail jsonb not null default '{}'::jsonb
);
create index action_log_by_time on action_log (at desc);

alter table action_log enable row level security;
revoke all on table action_log from anon, authenticated;
grant select on action_log to authenticated;
create policy admin_reads_action_log on action_log for select to authenticated
  using (station_role() = 'admin');

-- Un registro che si corregge non e' una prova. Nemmeno il proprietario lo
-- modifica senza togliere prima il trigger, e quello lascia traccia nelle
-- migrazioni.
create or replace function interno.registro_immutabile()
returns trigger language plpgsql as $$
begin
  raise exception 'il registro delle azioni non si modifica' using errcode = '42501';
end;
$$;
create trigger action_log_append_only before update or delete or truncate on action_log
  for each statement execute function interno.registro_immutabile();

create or replace function interno.registra(
  p_action text, p_staff_id uuid, p_order_id uuid, p_amount_cents bigint,
  p_detail jsonb default '{}'::jsonb)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  insert into action_log (action, staff_id, station_user_id, station_role,
                          order_id, amount_cents, detail)
  values (p_action, p_staff_id, auth.uid(), nullif(station_role(), ''),
          p_order_id, p_amount_cents, coalesce(p_detail, '{}'::jsonb));
end;
$$;

-- La lettura per l'app: con il nome della persona, dal piu' recente.
create or replace function action_log_between(p_from timestamptz, p_to timestamptz)
returns table (id bigint, at timestamptz, action text, staff_id uuid, staff_name text,
               station_role text, order_id uuid, amount_cents bigint, detail jsonb)
language plpgsql stable security definer
set search_path = public, pg_temp as $$
begin
  if station_role() <> 'admin' then
    raise exception 'solo il titolare legge il registro' using errcode = '42501';
  end if;
  return query
    select l.id, l.at, l.action, l.staff_id, s.name, l.station_role, l.order_id,
           l.amount_cents, l.detail
      from action_log l left join staff s on s.id = l.staff_id
     where l.at >= p_from and l.at < p_to
     order by l.at desc
     limit 1000;
end;
$$;
revoke execute on function action_log_between(timestamptz, timestamptz) from public, anon;
grant execute on function action_log_between(timestamptz, timestamptz) to authenticated;

-- 4. IL PIN APRE IL TURNO ---------------------------------------------------
--
-- La firma resta quella della 00001: l'app gia' la chiama per sbloccare la
-- postazione, e il turno nasce li', senza un secondo giro.
create or replace function verify_pin(p_staff_id uuid, p_pin text)
returns boolean language plpgsql security definer volatile
set search_path = public, extensions, pg_temp as $$
declare v_ok boolean;
begin
  if current_setting('request.method', true) = 'GET' then
    raise exception 'verify_pin richiede POST: il PIN non va in querystring'
      using errcode = 'PT405';
  end if;
  v_ok := exists (
    select 1 from staff
    where id = p_staff_id and active and pin_hash = crypt(p_pin, pin_hash)
  );
  if auth.uid() is not null then
    if v_ok then
      update staff_sessions set closed_at = now()
       where station_user_id = auth.uid() and closed_at is null;
      insert into staff_sessions (station_user_id, staff_id) values (auth.uid(), p_staff_id);
      perform interno.registra('turno_aperto', p_staff_id, null, null);
    elsif exists (select 1 from staff where id = p_staff_id) then
      perform interno.registra('pin_errato', p_staff_id, null, null);
    end if;
  end if;
  return v_ok;
end;
$$;

-- A fine turno l'app riblocca la postazione: il turno si chiude anche qui,
-- cosi' un iPad lasciato sul bancone non agisce a nome di chi se n'e' andato.
create or replace function end_staff_session()
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid;
begin
  update staff_sessions set closed_at = now()
   where station_user_id = auth.uid() and closed_at is null
  returning staff_id into v_staff;
  if v_staff is not null then
    perform interno.registra('turno_chiuso', v_staff, null, null);
  end if;
end;
$$;
revoke execute on function end_staff_session() from public, anon;
grant execute on function end_staff_session() to authenticated;

-- 5. LE RPC SENSIBILI -------------------------------------------------------
--
-- Il corpo di ciascuna resta quello collaudato delle migrazioni precedenti: si
-- sposta in `interno` (fuori dallo schema esposto da PostgREST) e al suo posto,
-- con la stessa firma, c'e' un involucro che decide chi agisce, controlla il
-- permesso, chiama il corpo con la persona vera e registra.

alter function public.cancel_order(uuid) set schema interno;
alter function public.apply_order_discount(uuid, int, uuid, text) set schema interno;
alter function public.record_fiscal_document(text, uuid, uuid, text, int, text, text, text, uuid) set schema interno;
alter function public.record_payment(uuid, text, int, text, text, uuid, uuid) set schema interno;
alter function public.record_tip(uuid, int, uuid) set schema interno;
alter function public.redeem_points(uuid, int) set schema interno;
alter function public.redeem_points_as_payment(uuid, uuid, int, uuid) set schema interno;
alter function public.set_order_price_list(uuid, uuid, uuid) set schema interno;
revoke all on all functions in schema interno from public, anon, authenticated;

create or replace function cancel_order(p_order_id uuid)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid; v_totale bigint;
begin
  v_staff := interno.chi_agisce('annulla_conto', null);
  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_totale
    from order_lines where order_id = p_order_id;
  perform interno.cancel_order(p_order_id);
  perform interno.registra('annullamento', v_staff, p_order_id, v_totale);
end;
$$;

create or replace function apply_order_discount(
  p_order_id uuid, p_discount_cents int, p_staff_id uuid, p_reason text)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid;
begin
  v_staff := interno.chi_agisce('sconto', p_staff_id);
  perform interno.apply_order_discount(p_order_id, p_discount_cents, v_staff, p_reason);
  perform interno.registra('sconto', v_staff, p_order_id, p_discount_cents,
    jsonb_build_object('motivo', nullif(btrim(coalesce(p_reason, '')), '')));
end;
$$;

-- Lo scontrino lo batte chi incassa; il reso chiede il suo permesso.
create or replace function record_fiscal_document(
  p_kind text, p_order_id uuid, p_parent_document_id uuid, p_doc_number text,
  p_total_cents int, p_transmission_status text, p_transmission_detail text,
  p_raw_response text, p_staff_id uuid)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid; v_id uuid;
begin
  v_staff := interno.chi_agisce(case when p_kind = 'reso' then 'reso' else 'cassiere' end,
                                p_staff_id);
  v_id := interno.record_fiscal_document(p_kind, p_order_id, p_parent_document_id,
    p_doc_number, p_total_cents, p_transmission_status, p_transmission_detail,
    p_raw_response, v_staff);
  if p_kind = 'reso' then
    perform interno.registra('reso', v_staff, p_order_id, p_total_cents,
      jsonb_build_object('documento', v_id, 'stornato', p_parent_document_id));
  end if;
  return v_id;
end;
$$;

create or replace function record_payment(
  p_order_id uuid, p_method text, p_amount_cents int, p_pos_reference text,
  p_fiscal_document text, p_staff_id uuid, p_customer_id uuid)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  return interno.record_payment(p_order_id, p_method, p_amount_cents, p_pos_reference,
    p_fiscal_document, interno.chi_agisce('cassiere', p_staff_id), p_customer_id);
end;
$$;

create or replace function record_tip(p_order_id uuid, p_amount_cents int, p_staff_id uuid)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  perform interno.record_tip(p_order_id, p_amount_cents,
                             interno.chi_agisce('cassiere', p_staff_id));
end;
$$;

create or replace function redeem_points(p_customer_id uuid, p_points int)
returns int language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid; v_cents int;
begin
  v_staff := interno.chi_agisce('cassiere', null);
  v_cents := interno.redeem_points(p_customer_id, p_points);
  perform interno.registra('riscatto_punti', v_staff, null, v_cents,
    jsonb_build_object('cliente', p_customer_id, 'punti', p_points));
  return v_cents;
end;
$$;

-- Il corpo chiama `record_payment`, che risolve sull'involucro: il pagamento
-- passa dallo stesso controllo di ogni altro incasso.
create or replace function redeem_points_as_payment(
  p_customer_id uuid, p_order_id uuid, p_points int, p_staff_id uuid)
returns int language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid; v_cents int;
begin
  v_staff := interno.chi_agisce('cassiere', p_staff_id);
  v_cents := interno.redeem_points_as_payment(p_customer_id, p_order_id, p_points, v_staff);
  perform interno.registra('riscatto_punti', v_staff, p_order_id, v_cents,
    jsonb_build_object('cliente', p_customer_id, 'punti', p_points));
  return v_cents;
end;
$$;

create or replace function set_order_price_list(
  p_order_id uuid, p_price_list_id uuid, p_staff_id uuid)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid;
begin
  v_staff := interno.chi_agisce('prezzo_libero', p_staff_id);
  perform interno.set_order_price_list(p_order_id, p_price_list_id, v_staff);
  perform interno.registra('cambio_listino', v_staff, p_order_id, null,
    jsonb_build_object('listino', p_price_list_id));
end;
$$;

revoke execute on function cancel_order(uuid) from public, anon;
revoke execute on function apply_order_discount(uuid, int, uuid, text) from public, anon;
revoke execute on function record_fiscal_document(text, uuid, uuid, text, int, text, text, text, uuid) from public, anon;
revoke execute on function record_payment(uuid, text, int, text, text, uuid, uuid) from public, anon;
revoke execute on function record_tip(uuid, int, uuid) from public, anon;
revoke execute on function redeem_points(uuid, int) from public, anon;
revoke execute on function redeem_points_as_payment(uuid, uuid, int, uuid) from public, anon;
revoke execute on function set_order_price_list(uuid, uuid, uuid) from public, anon;
grant execute on function cancel_order(uuid) to authenticated;
grant execute on function apply_order_discount(uuid, int, uuid, text) to authenticated;
grant execute on function record_fiscal_document(text, uuid, uuid, text, int, text, text, text, uuid) to authenticated;
grant execute on function record_payment(uuid, text, int, text, text, uuid, uuid) to authenticated;
grant execute on function record_tip(uuid, int, uuid) to authenticated;
grant execute on function redeem_points(uuid, int) to authenticated;
grant execute on function redeem_points_as_payment(uuid, uuid, int, uuid) to authenticated;
grant execute on function set_order_price_list(uuid, uuid, uuid) to authenticated;

-- 6. IL PREZZO LIBERO SI VEDE ------------------------------------------------
--
-- La deroga al listino la autorizza gia' `submit_order` (00014, 00024). Non la
-- si sposta qui: una comanda puo' arrivare dalla coda della postazione dopo che
-- il turno e' cambiato, e l'identita' giusta e' quella di quando e' stata
-- presa. Si registra pero' ogni riga che la usa, con chi l'ha dichiarata.
create or replace function interno.registra_prezzo_libero()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  perform interno.registra('prezzo_libero',
    (select waiter_id from orders where id = new.order_id), new.order_id,
    new.price_override_cents::bigint * new.quantity,
    jsonb_build_object('piatto', new.item_name, 'riga', new.id));
  return new;
end;
$$;
create trigger order_lines_log_price_override after insert on order_lines
  for each row when (new.price_override_cents is not null)
  execute function interno.registra_prezzo_libero();

-- In Postgres una funzione nasce eseguibile da PUBLIC. Lo schema `interno` non
-- e' raggiungibile dalle postazioni, ma la revoca si scrive lo stesso: e'
-- quello che l'harness verifica, e non dipende da un secondo confine.
revoke all on all functions in schema interno from public, anon, authenticated;
