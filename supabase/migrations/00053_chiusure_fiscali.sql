-- Le chiusure giornaliere della RT, e i documenti che ognuna ha portato via.
--
-- «Verifica invio» chiede alla RT com'e' andato l'ultimo invio, e l'invio e' di
-- una chiusura. Il database pero' non sapeva quando si era chiuso, e l'esito
-- finiva sui documenti del giorno in cui si toccava il pulsante: dopo mezzanotte
-- quelli del giorno sbagliato, a pranzo quelli non ancora chiusi. Ora ogni
-- documento sa con quale chiusura e' partito, e l'esito si scrive su quella.

create table fiscal_closings (
  -- Lo sceglie l'app prima di registrare: ripetere la registrazione dopo una
  -- risposta persa e' la stessa chiusura, non una seconda.
  id uuid primary key,
  -- Quando la RT ha chiuso, non quando la riga e' arrivata.
  closed_at timestamptz not null,
  -- Chiusa dal pannello della RT, e solo annotata qui.
  from_panel boolean not null default false,
  staff_id uuid references staff (id),
  transmission_status text not null default 'sconosciuto'
    check (transmission_status in ('sconosciuto', 'ok', 'errore')),
  transmission_detail text,
  -- La risposta intera della RT, per l'assistenza. `text` come in
  -- fiscal_documents: puo' non essere XML valido.
  raw_response text,
  verified_at timestamptz,
  created_at timestamptz not null default now()
);
create index fiscal_closings_by_time on fiscal_closings (closed_at desc);

alter table fiscal_closings enable row level security;
revoke all on table fiscal_closings from anon, authenticated;
grant select on fiscal_closings to authenticated;
create policy read_fiscal_closings on fiscal_closings for select to authenticated using (true);

alter table fiscal_documents add column closing_id uuid references fiscal_closings (id);
create index fiscal_documents_by_closing on fiscal_documents (closing_id);

alter table action_log drop constraint action_log_action_check;
alter table action_log add constraint action_log_action_check check (action in (
  'turno_aperto', 'turno_chiuso', 'pin_errato', 'annullamento', 'sconto',
  'reso', 'prezzo_libero', 'cambio_listino', 'riscatto_punti', 'sospeso',
  'storno', 'spostamento', 'unione',
  'pos_incerto', 'pos_verificato', 'preconto', 'cassetto', 'cassa_aperta',
  'movimento_cassa', 'cassa_chiusa', 'emergenza_fiscale', 'regolarizzazione',
  'cliente_esportato', 'cliente_cancellato',
  'chiusura_fiscale'));

-- Annota una chiusura gia' fatta e le assegna i suoi documenti. Ritorna quanti.
--
-- Non chiede un permesso ne' un turno aperto: la RT ha gia' chiuso, e rifiutare
-- la riga non riapre la giornata.
--
-- Prende i documenti battuti nelle 24 ore prima, che una RT chiude almeno una
-- volta al giorno. Uno piu' vecchio e' di una chiusura che nessuno ha annotato:
-- resta con l'esito sconosciuto invece di prendere quello di un'altra. Preconti
-- e vendite in emergenza non passano dalla RT, quindi restano fuori.
--
-- `p_seconds_ago` e' quanto tempo fa la RT ha chiuso, per chi registra al secondo
-- tentativo. Non un orario: l'orologio dell'iPad puo' essere indietro, e gli
-- ultimi scontrini resterebbero fuori dalla loro chiusura.
create function record_fiscal_closing(
  p_id uuid, p_seconds_ago int default 0, p_from_panel boolean default false)
returns int language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_chiusa timestamptz := now() - make_interval(secs => greatest(coalesce(p_seconds_ago, 0), 0));
  v_staff uuid; v_quanti int;
begin
  if station_role() not in ('cassa', 'admin') then
    raise exception 'ruolo non autorizzato a registrare una chiusura' using errcode = '42501';
  end if;
  v_staff := current_staff_id();
  insert into fiscal_closings (id, closed_at, from_panel, staff_id)
    values (p_id, v_chiusa, coalesce(p_from_panel, false), v_staff)
    on conflict (id) do nothing;
  if not found then
    return (select count(*) from fiscal_documents where closing_id = p_id);
  end if;
  update fiscal_documents
     set closing_id = p_id
   where closing_id is null
     and kind not in ('preconto', 'emergenza')
     and created_at <= v_chiusa
     and created_at > v_chiusa - interval '24 hours';
  get diagnostics v_quanti = row_count;
  -- Annotare dal pannello una giornata gia' annotata non fa una chiusura vuota:
  -- diventerebbe l'ultima, e l'esito dell'invio finirebbe su nessun documento.
  if v_quanti = 0 and p_from_panel then
    delete from fiscal_closings where id = p_id;
    return 0;
  end if;
  perform interno.registra('chiusura_fiscale', v_staff, null, null,
    jsonb_build_object('chiusura', p_id, 'documenti', v_quanti,
                       'dal_pannello', coalesce(p_from_panel, false)));
  return v_quanti;
end;
$$;
revoke execute on function record_fiscal_closing(uuid, int, boolean) from public, anon;
grant execute on function record_fiscal_closing(uuid, int, boolean) to authenticated;

-- Scrive l'esito dell'invio su una chiusura e sui suoi documenti. Ritorna quanti.
drop function set_transmission_status(date, text, text, text);

create function set_transmission_status(
  p_closing_id uuid, p_status text, p_detail text, p_raw text)
returns int language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_quanti int;
begin
  if station_role() not in ('cassa', 'admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  if p_status is null or p_status not in ('sconosciuto', 'ok', 'errore') then
    raise exception 'esito di trasmissione non valido' using errcode = '23514';
  end if;
  update fiscal_closings
     set transmission_status = p_status, transmission_detail = p_detail,
         raw_response = coalesce(p_raw, raw_response), verified_at = now()
   where id = p_closing_id;
  if not found then
    raise exception 'chiusura inesistente' using errcode = '23514';
  end if;
  update fiscal_documents
     set transmission_status = p_status, transmission_detail = p_detail
   where closing_id = p_closing_id;
  get diagnostics v_quanti = row_count;
  return v_quanti;
end;
$$;
revoke execute on function set_transmission_status(uuid, text, text, text) from public, anon;
grant execute on function set_transmission_status(uuid, text, text, text) to authenticated;

-- Il registro contiene un'azione che le app precedenti non sanno leggere, e
-- «Verifica invio» chiede una funzione che prima non c'era.
update app_requirements set minimum_version = '1.0.0';
