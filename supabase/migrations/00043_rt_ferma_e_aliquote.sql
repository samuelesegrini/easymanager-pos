-- Lo scomposto per aliquota e il servizio con la RT ferma (0.5).

-- 1. COSA C'ERA SU OGNI DOCUMENTO --------------------------------------------
--
-- `[{"aliquota": 10.0, "lordo_cents": 5230}, ...]`, scritto quando il documento
-- esce e dalle stesse righe mandate alla RT: rifare il conto dopo, dalle righe
-- dell'ordine, darebbe un numero diverso appena uno sconto o un'aliquota
-- cambiano. I documenti di prima della 0.5 restano senza.
alter table fiscal_documents
  add column vat_breakdown jsonb,
  add column refund_method text check (refund_method in ('contanti', 'pos')),
  add column regularized_at timestamptz,
  add column regularized_by uuid references staff (id),
  add column regularized_reference text;

-- 2. UNA VENDITA SENZA SCONTRINO --------------------------------------------
--
-- Se la RT non va, il servizio non si ferma: il conto si chiude e resta scritto
-- «da regolarizzare», con lo scomposto che la procedura di emergenza chiede.
-- Non ha un numero, perche' nessuna RT gliel'ha dato.
alter table fiscal_documents drop constraint fiscal_documents_kind_check;
alter table fiscal_documents add constraint fiscal_documents_kind_check
  check (kind in ('scontrino', 'reso', 'preconto', 'saldo_sospeso', 'emergenza'));
alter table fiscal_documents add constraint fiscal_documents_emergenza
  check (kind <> 'emergenza' or (doc_number is null and order_id is not null
                                 and vat_breakdown is not null));
alter table fiscal_documents add constraint fiscal_documents_regolarizzato
  check (regularized_at is null or (kind = 'emergenza' and regularized_reference is not null));
create unique index fiscal_documents_one_emergency_per_order
  on fiscal_documents (order_id) where kind = 'emergenza';

-- Lo scomposto deve fare il totale: uno che non lo fa e' un errore di chi lo ha
-- calcolato, e scoperto a fine mese non si aggiusta piu'.
create or replace function interno.controlla_scomposto(p_scomposto jsonb, p_totale int)
returns void language plpgsql immutable
set search_path = public, pg_temp as $$
begin
  if p_scomposto is null then return; end if;
  if jsonb_typeof(p_scomposto) <> 'array' or exists (
       select 1 from jsonb_array_elements(p_scomposto) r
        where jsonb_typeof(r.value->'aliquota') is distinct from 'number'
           or jsonb_typeof(r.value->'lordo_cents') is distinct from 'number'
           or (r.value->>'aliquota')::numeric not between 0 and 100) then
    raise exception 'scomposto per aliquota malformato' using errcode = '23514';
  end if;
  if (select coalesce(sum((r.value->>'lordo_cents')::bigint), 0)
        from jsonb_array_elements(p_scomposto) r) <> p_totale then
    raise exception 'lo scomposto non fa il totale del documento' using errcode = '23514';
  end if;
end;
$$;
revoke all on function interno.controlla_scomposto(jsonb, int) from public, anon, authenticated;

drop function public.record_fiscal_document(text, uuid, uuid, text, int, text, text, text, uuid);
drop function interno.record_fiscal_document(text, uuid, uuid, text, int, text, text, text, uuid);

create function record_fiscal_document(
  p_kind text, p_order_id uuid, p_parent_document_id uuid, p_doc_number text,
  p_total_cents int, p_transmission_status text, p_transmission_detail text,
  p_raw_response text, p_staff_id uuid,
  p_vat_breakdown jsonb default null, p_refund_method text default null)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid; v_id uuid; v_ordine orders; v_dovuto bigint; v_pagato bigint;
begin
  -- Il reso resta alla cassa: al tavolo si incassa, non si restituisce.
  if not (case when p_kind = 'reso' then station_role() in ('cassa', 'admin')
               else interno.puo_incassare() end) then
    raise exception 'ruolo non autorizzato a registrare documenti fiscali'
      using errcode = '42501';
  end if;
  v_staff := interno.chi_agisce(case when p_kind = 'reso' then 'reso' else 'cassiere' end,
                                p_staff_id);
  perform interno.controlla_scomposto(p_vat_breakdown, p_total_cents);

  if p_kind = 'emergenza' then
    select * into v_ordine from orders where id = p_order_id for update;
    if not found then
      raise exception 'ordine inesistente' using errcode = '23514';
    end if;
    -- Ripetere la registrazione e' la stessa registrazione.
    select id into v_id from fiscal_documents where order_id = p_order_id and kind = 'emergenza';
    if found then return v_id; end if;
    if exists (select 1 from fiscal_documents
                where order_id = p_order_id and kind in ('scontrino', 'saldo_sospeso')) then
      raise exception 'il conto ha gia uno scontrino' using errcode = '23514';
    end if;
    select coalesce(sum(unit_price_cents::bigint * quantity), 0)
           + v_ordine.covers::bigint * v_ordine.cover_charge_cents - v_ordine.discount_cents
      into v_dovuto from order_lines where order_id = p_order_id;
    select coalesce(sum(amount_cents::bigint), 0) into v_pagato
      from payments where order_id = p_order_id;
    if v_pagato < v_dovuto then
      raise exception 'il conto non e ancora pagato' using errcode = '23514';
    end if;
  end if;

  insert into fiscal_documents (kind, order_id, parent_document_id, doc_number, total_cents,
                                transmission_status, transmission_detail, raw_response, staff_id,
                                vat_breakdown, refund_method)
    values (p_kind, p_order_id, p_parent_document_id, p_doc_number, p_total_cents,
            coalesce(p_transmission_status, 'sconosciuto'), p_transmission_detail,
            p_raw_response, v_staff, p_vat_breakdown,
            case when p_kind = 'reso' then p_refund_method end)
    returning id into v_id;
  if p_kind = 'reso' then
    perform interno.registra('reso', v_staff, p_order_id, p_total_cents,
      jsonb_build_object('documento', v_id, 'stornato', p_parent_document_id,
                         'rimborso', p_refund_method));
  elsif p_kind = 'emergenza' then
    perform interno.registra('emergenza_fiscale', v_staff, p_order_id, p_total_cents,
      jsonb_build_object('documento', v_id, 'motivo', p_transmission_detail));
  end if;
  return v_id;
end;
$$;
revoke execute on function record_fiscal_document(
  text, uuid, uuid, text, int, text, text, text, uuid, jsonb, text) from public, anon;
grant execute on function record_fiscal_document(
  text, uuid, uuid, text, int, text, text, text, uuid, jsonb, text) to authenticated;

-- Una vendita chiusa senza scontrino, quando e' stata trasmessa per altra via.
create or replace function regularize_fiscal_document(p_id uuid, p_reference text)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid; v_doc fiscal_documents; v_rif text := nullif(btrim(coalesce(p_reference, '')), '');
begin
  if station_role() not in ('cassa', 'admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  v_staff := interno.chi_agisce('cassiere', null);
  if v_rif is null then
    raise exception 'serve il riferimento della trasmissione' using errcode = '23514';
  end if;
  update fiscal_documents
     set regularized_at = now(), regularized_by = v_staff, regularized_reference = v_rif
   where id = p_id and kind = 'emergenza' and regularized_at is null
  returning * into v_doc;
  if not found then
    raise exception 'documento non da regolarizzare' using errcode = '23514';
  end if;
  perform interno.registra('regolarizzazione', v_staff, v_doc.order_id, v_doc.total_cents,
    jsonb_build_object('documento', p_id, 'riferimento', v_rif));
end;
$$;
revoke execute on function regularize_fiscal_document(uuid, text) from public, anon;
grant execute on function regularize_fiscal_document(uuid, text) to authenticated;

-- I conti pagati rimasti senza alcun documento: l'app si e' chiusa fra
-- l'incasso e la RT. Senza questo elenco spariscono, perche' un conto pagato
-- non sta piu' fra quelli aperti.
create or replace function unfiscalized_orders(p_dal date, p_al date)
returns table (order_id uuid, table_name text, closed_at timestamptz, total_cents bigint)
language plpgsql stable security definer
set search_path = public, pg_temp as $$
begin
  if not interno.puo_incassare() then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  return query
    select o.id, t.name, o.closed_at,
           (select sum(p.amount_cents) from payments p where p.order_id = o.id)
      from orders o left join tables t on t.id = o.table_id
     where o.status = 'chiuso' and o.settled_customer_id is null
       and o.external_source is null
       and (o.closed_at at time zone 'Europe/Rome')::date between p_dal and p_al
       and exists (select 1 from payments p where p.order_id = o.id)
       and not exists (select 1 from fiscal_documents d where d.order_id = o.id
                        and d.kind in ('scontrino', 'saldo_sospeso', 'emergenza'))
       -- Prima della 0.5 il timbro sull'incasso poteva esserci senza il documento.
       and not exists (select 1 from payments p
                        where p.order_id = o.id and p.fiscal_document is not null)
     order by o.closed_at desc;
end;
$$;
revoke execute on function unfiscalized_orders(date, date) from public, anon;
grant execute on function unfiscalized_orders(date, date) to authenticated;

-- 3. I CORRISPETTIVI PER GIORNO E ALIQUOTA -----------------------------------
--
-- Una riga per giornata e aliquota; `aliquota` nulla raccoglie i documenti
-- senza scomposto, che si mostrano invece di sparire dal totale.
--
-- Il saldo di un sospeso NON entra: richiama una vendita gia' contata il giorno
-- del pasto. Le vendite in emergenza stanno in una colonna loro, gia' comprese
-- fra quelle da trasmettere ma non passate dalla RT.
create or replace function vat_report(p_dal date, p_al date)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('cassa', 'admin') then
    raise exception 'ruolo non autorizzato a leggere i corrispettivi' using errcode = '42501';
  end if;
  if p_dal is null or p_al is null or p_al < p_dal or p_al - p_dal > 366 then
    raise exception 'periodo non valido' using errcode = '22023';
  end if;
  return coalesce((
    with righe as (
      select d.doc_date, d.kind, (r.value->>'aliquota')::numeric as aliquota,
             (r.value->>'lordo_cents')::bigint as lordo, d.regularized_at
        from fiscal_documents d, jsonb_array_elements(d.vat_breakdown) r
       where d.doc_date between p_dal and p_al and d.vat_breakdown is not null
      union all
      select d.doc_date, d.kind, null, d.total_cents, d.regularized_at
        from fiscal_documents d
       where d.doc_date between p_dal and p_al and d.vat_breakdown is null
    ), somme as (
      select doc_date, aliquota,
             coalesce(sum(lordo) filter (where kind = 'scontrino'), 0) as vendite,
             coalesce(sum(lordo) filter (where kind = 'emergenza'), 0) as emergenza,
             coalesce(sum(lordo) filter (where kind = 'emergenza'
                                           and regularized_at is null), 0) as da_regolarizzare,
             coalesce(sum(lordo) filter (where kind = 'reso'), 0) as resi
        from righe where kind in ('scontrino', 'emergenza', 'reso')
       group by doc_date, aliquota
    )
    select jsonb_agg(jsonb_build_object(
             'giornata', doc_date, 'aliquota', aliquota,
             'vendite_cents', vendite, 'emergenza_cents', emergenza,
             'da_regolarizzare_cents', da_regolarizzare, 'resi_cents', resi,
             'netto_cents', vendite + emergenza - resi,
             'imponibile_cents', case when aliquota is not null then
               round((vendite + emergenza - resi) / (1 + aliquota / 100))::bigint end)
           order by doc_date, aliquota nulls last)
      from somme), '[]'::jsonb);
end;
$$;
revoke execute on function vat_report(date, date) from public, anon;
grant execute on function vat_report(date, date) to authenticated;
