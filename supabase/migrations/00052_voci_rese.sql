-- Quali voci sono tornate indietro con un reso (0.9).
--
-- `[{"id": "<riga d'ordine>", "quantity": 1}, ...]`. Senza, la cassa sapeva solo
-- quanto era stato reso e non cosa, e lo stesso piatto si poteva rendere due
-- volte. Il limite lo mette la cassa prima di stampare: qui un reso si accetta
-- comunque, perche' quando arriva e' gia' uscito dalla RT e rifiutarlo
-- lascerebbe un documento fiscale fuori dal registro. I resi di prima della 0.9
-- restano senza.
alter table fiscal_documents add column refunded_items jsonb
  check (refunded_items is null or jsonb_typeof(refunded_items) = 'array');

drop function public.record_fiscal_document(text, uuid, uuid, text, int, text, text, text, uuid, jsonb, text);

create function record_fiscal_document(
  p_kind text, p_order_id uuid, p_parent_document_id uuid, p_doc_number text,
  p_total_cents int, p_transmission_status text, p_transmission_detail text,
  p_raw_response text, p_staff_id uuid,
  p_vat_breakdown jsonb default null, p_refund_method text default null,
  p_refunded_items jsonb default null)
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
                                vat_breakdown, refund_method, refunded_items)
    values (p_kind, p_order_id, p_parent_document_id, p_doc_number, p_total_cents,
            coalesce(p_transmission_status, 'sconosciuto'), p_transmission_detail,
            p_raw_response, v_staff, p_vat_breakdown,
            case when p_kind = 'reso' then p_refund_method end,
            case when p_kind = 'reso' then p_refunded_items end)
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
  text, uuid, uuid, text, int, text, text, text, uuid, jsonb, text, jsonb) from public, anon;
grant execute on function record_fiscal_document(
  text, uuid, uuid, text, int, text, text, text, uuid, jsonb, text, jsonb) to authenticated;
