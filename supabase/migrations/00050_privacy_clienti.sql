-- 00050: i dati personali dei clienti si esportano, si cancellano e scadono.
--
-- Un cliente non si poteva cancellare, e nomi e telefoni delle prenotazioni
-- restavano per sempre.
--
-- **Si rende anonimo, non si cancella la riga.** Incassi, punti, conti in
-- sospeso e registro delle azioni puntano a `customers`: togliendo la riga si
-- romperebbero, o cambierebbero il significato dei conti gia' chiusi. Resta una
-- riga senza nome, contatto e tessera, che le policy non mostrano a nessuno.

alter table customers add column anonymized_at timestamptz;
alter table customers add constraint customers_anonymous_has_no_data
  check (anonymized_at is null or (contact is null and card_code is null));

-- Le viste (`customer_points`, `customer_open_balance`) usano i privilegi del
-- chiamante: basta la policy perche' un cliente anonimo sparisca ovunque. Nel
-- `with check` perche' una postazione non possa rendere anonimo nessuno con un
-- update diretto, saltando i controlli di `erase_customer`.
drop policy read_customers on customers;
drop policy write_customers on customers;
create policy read_customers on customers for select to authenticated
  using (anonymized_at is null);
create policy write_customers on customers for all to authenticated
  using (anonymized_at is null and station_role() in ('cassa', 'admin'))
  with check (anonymized_at is null and station_role() in ('cassa', 'admin'));

alter table action_log drop constraint action_log_action_check;
alter table action_log add constraint action_log_action_check check (action in (
  'turno_aperto', 'turno_chiuso', 'pin_errato', 'annullamento', 'sconto',
  'reso', 'prezzo_libero', 'cambio_listino', 'riscatto_punti', 'sospeso',
  'storno', 'spostamento', 'unione',
  'pos_incerto', 'pos_verificato', 'preconto', 'cassetto', 'cassa_aperta',
  'movimento_cassa', 'cassa_chiusa', 'emergenza_fiscale', 'regolarizzazione',
  'cliente_esportato', 'cliente_cancellato'));

-- Le prenotazioni di un cliente: quelle legate a lui e quelle prese con il suo
-- numero prima che esistesse la scheda. Se lo stesso numero sta anche sulla
-- scheda di qualcun altro, valgono solo quelle legate: non si consegnano ne' si
-- cancellano i dati di una persona per la richiesta di un'altra.
create or replace function interno.prenotazioni_di(p_cliente uuid)
returns setof reservations language sql stable security definer
set search_path = public, pg_temp as $$
  with c as (select interno.cifre_telefono(contact) as cifre
               from customers where id = p_cliente)
  select r.* from reservations r, c
   where r.customer_id = p_cliente
      or (r.customer_id is null and length(c.cifre) = 9
          and interno.cifre_telefono(r.phone) = c.cifre
          and not exists (select 1 from customers altro
                           where altro.id <> p_cliente
                             and interno.cifre_telefono(altro.contact) = c.cifre))
$$;

-- Toglie i dati personali da una prenotazione. Coperti, orari, tavolo e stato
-- restano: servono ai numeri del locale e non dicono di chi erano.
create or replace function interno.anonimizza_prenotazioni(p_ids uuid[])
returns int language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_quante int;
begin
  -- L'evento del portale tiene lo stesso nome e lo stesso telefono.
  update webhook_events e set payload = '{}'::jsonb, import_request = null
    from reservations r
   where r.id = any (p_ids) and r.external_source is not null
     and e.source = r.external_source
     and (e.external_id = r.external_ref
          or e.import_request->>'p_external_ref' = r.external_ref);
  update reservations
     set customer_name = 'Dati cancellati', phone = null, note = null
   where id = any (p_ids);
  get diagnostics v_quante = row_count;
  return v_quante;
end;
$$;

create or replace function interno.controlla_privacy()
returns uuid language plpgsql stable security definer
set search_path = public, pg_temp as $$
begin
  if auth.uid() is not null and station_role() not in ('cassa', 'admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  return interno.chi_agisce('titolare', null);
end;
$$;

-- Tutto quello che il locale sa di un cliente, come testo JSON da consegnargli.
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

-- Rende anonimo un cliente. Rifiuta con `EMDEB` se deve ancora dei soldi e con
-- `EMPRE` se ha una prenotazione da onorare: in tutti e due i casi il nome
-- serve ancora, e l'app dice che cosa chiudere prima.
create or replace function erase_customer(p_customer_id uuid)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid; v_prenotazioni uuid[]; v_quante int;
begin
  v_staff := interno.controlla_privacy();
  -- Blocca il cliente: un conto lasciato in sospeso nello stesso momento
  -- aspetta, e poi trova un cliente che non c'e' piu' (il trigger qui sotto).
  perform 1 from customers where id = p_customer_id and anonymized_at is null for update;
  if not found then
    raise exception 'cliente inesistente' using errcode = '23503';
  end if;
  if exists (select 1 from customer_open_balance where customer_id = p_customer_id) then
    raise exception 'il cliente ha un conto da saldare' using errcode = 'EMDEB';
  end if;
  if exists (select 1 from interno.prenotazioni_di(p_customer_id) r
              where r.status in ('attesa', 'confermata') and r.ends_at > now()) then
    raise exception 'il cliente ha una prenotazione da onorare' using errcode = 'EMPRE';
  end if;
  select coalesce(array_agg(r.id), '{}') into v_prenotazioni
    from interno.prenotazioni_di(p_customer_id) r;
  v_quante := interno.anonimizza_prenotazioni(v_prenotazioni);
  update customers
     set name = 'Cliente cancellato', contact = null, card_code = null, anonymized_at = now()
   where id = p_customer_id;
  perform interno.registra('cliente_cancellato', v_staff, null, null,
    jsonb_build_object('cliente', p_customer_id, 'prenotazioni', v_quante));
end;
$$;

-- Un debito non si intesta a nessuno.
create or replace function interno.rifiuta_cliente_anonimo()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  perform 1 from customers
    where id = new.settled_customer_id and anonymized_at is null for share;
  if not found then
    raise exception 'cliente inesistente' using errcode = '23503';
  end if;
  return new;
end;
$$;
create trigger orders_settled_customer_is_known
  before insert or update of settled_customer_id on orders
  for each row when (new.settled_customer_id is not null)
  execute function interno.rifiuta_cliente_anonimo();

revoke execute on function export_customer(uuid) from public, anon;
revoke execute on function erase_customer(uuid) from public, anon;
grant execute on function export_customer(uuid) to authenticated;
grant execute on function erase_customer(uuid) to authenticated;

-- I DATI CHE SCADONO --------------------------------------------------------
--
-- Dodici mesi per nome, telefono e note di una prenotazione: abbastanza per
-- riconoscere chi torna l'anno dopo e chi non si presenta mai. Trenta giorni
-- per il messaggio originale di un portale, che serve solo a capire un import
-- sbagliato. Le schede dei clienti non scadono: hanno dei punti da spendere, e
-- si cancellano a richiesta.
create or replace function interno.pulisci_dati_personali(
  p_prenotazioni interval default interval '12 months',
  p_portali interval default interval '30 days')
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  perform interno.anonimizza_prenotazioni(coalesce((
    select array_agg(id) from reservations
     where ends_at < now() - p_prenotazioni
       and (phone is not null or note is not null or customer_name <> 'Dati cancellati')), '{}'));
  update webhook_events set payload = '{}'::jsonb, import_request = null
   where received_at < now() - p_portali
     and (payload <> '{}'::jsonb or import_request is not null);
end;
$$;
revoke all on all functions in schema interno from public, anon, authenticated;

-- Ogni notte alle 3:30 UTC, a locale chiuso.
create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule('pulisci-dati-personali', '30 3 * * *',
                     'select interno.pulisci_dati_personali()');
