-- Il coperto entra nel conto anche dalla parte del server.
--
-- Il Task 3 (00014) ha congelato `orders.cover_charge_cents` all'apertura, ma le
-- due funzioni che contano i soldi guardavano ancora le sole righe:
--
--   * `record_payment` (00007) chiudeva l'ordine appena i pagamenti coprivano la
--     somma delle righe. Con il coperto a schermo ma non nel dovuto, il conto si
--     saldava con il coperto NON incassato e il tavolo si liberava lo stesso.
--   * `revenue_today` (00005) sommava anch'essa le sole righe: l'incasso che vede
--     il titolare sarebbe stato corto del coperto, tutti i giorni.
--
-- Il coperto di un ordine vale `covers * cover_charge_cents`, presi dall'ordine e
-- non dalla sala: e' il valore congelato, quindi ritoccare la tariffa a meta'
-- servizio non muove ne' i conti aperti ne' l'incasso gia' fatto.
--
-- Un ordine con `cover_charge_cents = 0` (asporto, delivery, sale senza coperto)
-- somma zero: entrambe le funzioni tornano, numero per numero, a quello che
-- facevano prima di questa migrazione.
--
-- `create or replace function` non ammette patch parziali: i corpi sono ricopiati
-- per intero dalla loro ultima versione (00005 e 00007, mai piu' ridefinite) con
-- le sole righe indicate cambiate. Nessuna funzione nuova, quindi nessuna
-- `revoke`: `create or replace` non tocca l'ACL, e le due funzioni conservano
-- quella che avevano (00007 per `record_payment`, 00012 per `revenue_today`, che
-- ad `anon` l'aveva gia' tolta).

-- record_payment: il dovuto sono le righe PIU' il coperto. Il resto e' 00007.
create or replace function record_payment(
  p_order_id uuid, p_method text, p_amount_cents int,
  p_pos_reference text, p_fiscal_document text, p_staff_id uuid, p_customer_id uuid
) returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_payment uuid;
  v_total bigint;
  v_paid bigint;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato a incassare' using errcode = '42501';
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 then
    raise exception 'importo non valido' using errcode = '23514';
  end if;
  -- Blocca l'ordine: serializza incassi concorrenti sullo stesso conto.
  perform 1 from orders where id = p_order_id and status = 'aperto' for update;
  if not found then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;

  insert into payments (order_id, method, amount_cents, pos_reference,
                        fiscal_document, staff_id, customer_id)
    values (p_order_id, p_method, p_amount_cents, p_pos_reference,
            p_fiscal_document, p_staff_id, p_customer_id)
    returning id into v_payment;

  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_total
    from order_lines where order_id = p_order_id;
  -- Il coperto congelato sull'ordine: non e' una riga, ma e' dovuto lo stesso.
  select v_total + coalesce(covers::bigint * cover_charge_cents, 0) into v_total
    from orders where id = p_order_id;
  select coalesce(sum(amount_cents::bigint), 0) into v_paid
    from payments where order_id = p_order_id;

  if v_paid >= v_total then
    update orders set status = 'chiuso', closed_at = now() where id = p_order_id;
  end if;
  return v_payment;
end;
$$;

-- revenue_today: l'incasso di giornata sono le righe PIU' il coperto.
--
-- La join sulle righe diventa una lateral: con la inner join di 00005 l'ordine
-- compariva una volta per riga, e il coperto si sarebbe moltiplicato per il
-- numero di piatti. Cosi' le righe si sommano una volta sola per ordine e il
-- coperto si aggiunge una volta sola. Un ordine chiuso senza righe prima non
-- contava (la inner join lo scartava) e continua a non contare quando il coperto
-- e' zero; con un coperto vero conta il coperto, che e' incassato davvero.
-- Il resto e' 00005: stessa firma, stesso `security definer`, stesso
-- `search_path` vuoto con i nomi schema-qualificati.
create or replace function revenue_today(p_tz text default 'Europe/Rome')
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum((o.covers::bigint * o.cover_charge_cents)
                      + coalesce(righe.totale, 0)), 0)::bigint
  from public.orders o
  left join lateral (
    select sum(ol.unit_price_cents::bigint * ol.quantity) as totale
    from public.order_lines ol
    where ol.order_id = o.id
  ) righe on true
  where o.status = 'chiuso'
    and (o.closed_at at time zone p_tz)::date = (now() at time zone p_tz)::date;
$$;
