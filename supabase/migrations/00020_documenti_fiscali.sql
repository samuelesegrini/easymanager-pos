-- Il registro di cio' che la RT ha davvero emesso.
--
-- Finora l'unica traccia era `payments.fiscal_document`: una stringa attaccata a
-- un incasso. Non sa dire se il documento e' stato trasmesso all'Agenzia delle
-- Entrate, non regge un reso (che fiscalmente e' un documento che ne rettifica un
-- altro, non una cancellazione) e non si puo' sfogliare.
--
-- `payments.fiscal_document` resta dov'e': e' il legame incasso-documento e non
-- si tocca. Questo registro sta accanto e risponde a domande diverse.
--
-- Niente 'fattura' fra i tipi: il titolare ha detto che il locale emette solo
-- scontrini e resi (decisione del 2026-08-03). Il giorno che servisse e' una
-- `check` da allargare piu' il lavoro della fattura, non un buco lasciato
-- aperto adesso.

create table fiscal_documents (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('scontrino','reso','preconto')),
  order_id uuid references orders (id) on delete set null,
  -- Il reso punta al documento che rettifica.
  parent_document_id uuid references fiscal_documents (id),
  doc_number text,
  doc_date date not null default current_date,
  total_cents int not null,
  transmission_status text not null default 'sconosciuto'
    check (transmission_status in ('sconosciuto','ok','errore')),
  transmission_detail text,
  -- `text` e non `xml`: qui finisce anche la risposta di una RT che sta
  -- rispondendo male, e il tipo `xml` la rifiuterebbe proprio nel momento in cui
  -- conservarla serve di piu'.
  raw_response text,
  staff_id uuid references staff (id),
  created_at timestamptz not null default now(),
  -- Un reso senza l'originale non e' un reso: e' una vendita negativa, che la RT
  -- rifiuta e l'Agenzia delle Entrate pure.
  constraint fiscal_documents_reso_ha_un_padre
    check (kind <> 'reso' or parent_document_id is not null)
);
create index fiscal_documents_by_date on fiscal_documents (doc_date desc);
create index fiscal_documents_by_order on fiscal_documents (order_id);

alter table fiscal_documents enable row level security;
grant select on fiscal_documents to authenticated;
revoke insert, update, delete on fiscal_documents from anon, authenticated;
revoke truncate, trigger, references on fiscal_documents from anon, authenticated;
-- Lo legge ogni postazione: e' il titolare che deve poterlo guardare, e la cassa
-- che da li' fa partire un reso.
create policy read_fiscal_documents on fiscal_documents for select to authenticated
  using (true);

-- La scrittura passa solo di qui, come per payments: un registro fiscale che si
-- puo' scrivere con una insert diretta non e' un registro.
create or replace function record_fiscal_document(
  p_kind text, p_order_id uuid, p_parent_document_id uuid, p_doc_number text,
  p_total_cents int, p_transmission_status text, p_transmission_detail text,
  p_raw_response text, p_staff_id uuid
) returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_id uuid;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato a registrare documenti fiscali'
      using errcode = '42501';
  end if;
  insert into fiscal_documents (kind, order_id, parent_document_id, doc_number,
                                total_cents, transmission_status,
                                transmission_detail, raw_response, staff_id)
    values (p_kind, p_order_id, p_parent_document_id, p_doc_number,
            p_total_cents, coalesce(p_transmission_status, 'sconosciuto'),
            p_transmission_detail, p_raw_response, p_staff_id)
    returning id into v_id;
  return v_id;
end;
$$;
revoke execute on function record_fiscal_document(text,uuid,uuid,text,int,text,text,text,uuid)
  from public, anon;
grant execute on function record_fiscal_document(text,uuid,uuid,text,int,text,text,text,uuid)
  to authenticated;

-- Timbra l'esito di trasmissione su tutti i documenti di una giornata.
--
-- La trasmissione dei corrispettivi e' per giornata, non per scontrino: la RT
-- risponde «l'ultimo invio e' andato cosi'», e quell'esito vale per i documenti
-- di quel giorno. Ritorna quanti ne ha timbrati, cosi' la schermata puo' dire
-- «12 documenti verificati» invece di restare muta.
create or replace function set_transmission_status(
  p_doc_date date, p_status text, p_detail text, p_raw text
) returns int language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_count int;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  if p_status not in ('sconosciuto','ok','errore') then
    raise exception 'esito di trasmissione non valido' using errcode = '23514';
  end if;
  update fiscal_documents
     set transmission_status = p_status,
         transmission_detail = p_detail,
         raw_response = coalesce(p_raw, raw_response)
   where doc_date = p_doc_date;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;
revoke execute on function set_transmission_status(date,text,text,text) from public, anon;
grant execute on function set_transmission_status(date,text,text,text) to authenticated;

-- L'INCASSO DI GIORNATA, RIFATTO SUI PAGAMENTI -------------------------------
--
-- Fino a qui `revenue_today` sommava le righe (piu' il coperto) degli ordini
-- *chiusi* oggi. Reggeva su un'equivalenza che sta per saltare: «chiuso» ha
-- voluto dire «incassato» finche' non e' esistito il conto sospeso (00021), che
-- e' chiuso e non incassato. Con la vecchia formula un sospeso avrebbe gonfiato
-- l'incasso del giorno del pasto e non avrebbe mai contato il giorno del saldo:
-- soldi contati quando non c'erano, e mai piu' dopo.
--
-- La nuova definizione e' quella che userebbe un cassiere: **quanto e' entrato
-- oggi**, meno i resi di oggi. Per un conto aperto e pagato per intero il numero
-- e' identico a prima. Per il sospeso conta il giorno del saldo, che e' quando i
-- soldi arrivano davvero.
--
-- Cosa resta dentro, per non fingere di aver risolto anche questo: uno sconto
-- punti (Piano 7) e' registrato come pagamento di metodo `altro`, quindi entra
-- nel totale esattamente come entrava prima. Toglierlo cambierebbe il significato
-- del numero che il titolare guarda ogni sera: si decide con lui, non qui.
--
-- security definer e search_path vuoto come le versioni precedenti (00005,
-- 00016): la funzione restituisce solo un aggregato, mai le righe.
create or replace function revenue_today(p_tz text default 'Europe/Rome')
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select (
    coalesce((select sum(p.amount_cents::bigint) from public.payments p
               where (p.created_at at time zone p_tz)::date
                   = (now() at time zone p_tz)::date), 0)
    - coalesce((select sum(d.total_cents::bigint) from public.fiscal_documents d
                 where d.kind = 'reso'
                   and (d.created_at at time zone p_tz)::date
                     = (now() at time zone p_tz)::date), 0)
  )::bigint;
$$;
