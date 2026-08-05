-- Il conto sospeso: chiuso, ma in capo a una persona invece che a un tavolo.
--
-- L'habitue' che mangia e «segna», il rappresentante che passa venerdi', il
-- tavolo di lavoro che paga a fine mese. Oggi un sospeso o tiene il tavolo
-- occupato per sempre, o sparisce dai conti — e il locale tiene un quaderno.
--
-- Non e' uno stato nuovo. Un sospeso e' la combinazione di tre cose che
-- esistono gia': l'ordine e' `chiuso` (quindi il tavolo e' libero), ha
-- `settled_customer_id` valorizzato, e i pagamenti non coprono il dovuto. Uno
-- stato in piu' avrebbe voluto dire rivedere ogni `where status = ...` del
-- sistema; cosi' il tavolo si libera, il KDS smette di mostrarlo e la mappa lo
-- dimentica senza che nessuna di quelle query sappia cosa sia un sospeso.
--
-- Il documento fiscale lo batte la cassa PRIMA di chiamare `suspend_order`, con
-- l'importo non riscosso: la vendita si registra il giorno del pasto, com'e'
-- dovuto, e l'incasso di giorni dopo non e' una seconda vendita.

alter table orders add column settled_customer_id uuid references customers (id);
create index orders_by_settled_customer on orders (settled_customer_id)
  where settled_customer_id is not null;

-- Quanto deve, chi deve, e da quanto.
--
-- La lateral filtra gli ordini gia' saldati (`on conto.dovuto > conto.pagato`):
-- cosi' `oldest_at` e' davvero il piu' vecchio non pagato, e non la prima volta
-- che quel cliente ha mangiato qui. Un cliente che non deve niente non compare
-- affatto, che e' quello che serve a una sezione «Da saldare».
create view customer_open_balance with (security_invoker = true) as
select c.id                                            as customer_id,
       c.name,
       c.card_code,
       sum(conto.dovuto)::bigint                       as charged_cents,
       sum(conto.pagato)::bigint                       as paid_cents,
       (sum(conto.dovuto) - sum(conto.pagato))::bigint as balance_cents,
       min(o.closed_at)                                as oldest_at,
       count(*)::int                                   as orders_count
from customers c
join orders o
  on o.settled_customer_id = c.id and o.status = 'chiuso'
join lateral (
  select coalesce((select sum(ol.unit_price_cents::bigint * ol.quantity)
                     from order_lines ol where ol.order_id = o.id), 0)
         + (o.covers::bigint * o.cover_charge_cents)                 as dovuto,
         coalesce((select sum(p.amount_cents::bigint)
                     from payments p where p.order_id = o.id), 0)    as pagato
) conto on conto.dovuto > conto.pagato
group by c.id, c.name, c.card_code;
grant select on customer_open_balance to authenticated;
-- Residuo delle default privileges di Supabase: su ogni oggetto nuovo anon si
-- ritrova TRUNCATE/TRIGGER/REFERENCES. Su una vista non servono a nessuno, e
-- `check_db.sh` pretende che anon non abbia proprio niente. Stessa revoke che
-- la 00013 fa su `table_status`.
revoke all on table customer_open_balance from anon;

-- Lascia il conto in sospeso su un cliente.
--
-- Chiude l'ordine senza incassarlo: e' l'unico posto del sistema dove un ordine
-- si chiude con dei soldi ancora da prendere, e per questo pretende un cliente
-- a cui intestarlo. Senza, il debito non sarebbe di nessuno.
create or replace function suspend_order(p_order_id uuid, p_customer_id uuid)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_total bigint;
  v_paid bigint;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato a lasciare in sospeso' using errcode = '42501';
  end if;
  if not exists (select 1 from customers where id = p_customer_id) then
    raise exception 'cliente inesistente' using errcode = '23503';
  end if;

  -- Blocca l'ordine: serializza un sospeso e un incasso sullo stesso conto.
  perform 1 from orders where id = p_order_id and status = 'aperto' for update;
  if not found then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;

  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_total
    from order_lines where order_id = p_order_id;
  select v_total + coalesce(covers::bigint * cover_charge_cents, 0) into v_total
    from orders where id = p_order_id;
  select coalesce(sum(amount_cents::bigint), 0) into v_paid
    from payments where order_id = p_order_id;

  if v_paid >= v_total then
    raise exception 'il conto e gia saldato: non c e niente da sospendere'
      using errcode = '23514';
  end if;

  update orders
     set settled_customer_id = p_customer_id,
         status = 'chiuso',
         closed_at = now()
   where id = p_order_id;
end;
$$;
revoke execute on function suspend_order(uuid, uuid) from public, anon;
grant execute on function suspend_order(uuid, uuid) to authenticated;

-- record_payment: incassa anche un sospeso.
--
-- Fin qui pretendeva un ordine `aperto`, ed era giusto: un conto chiuso e'
-- incassato, e riaprirlo sarebbe stata la porta per riscrivere i conti di ieri.
-- Il sospeso e' l'unica eccezione, ed e' stretta: ordine chiuso, intestato a un
-- cliente, e per non piu' di quello che resta da prendere.
--
-- Corpo di 00016 con: la lettura di stato e cliente al posto del solo lock, il
-- ramo del sospeso col tetto sull'importo, e la chiusura che scatta solo per gli
-- ordini che erano aperti (un sospeso e' gia' chiuso).
create or replace function record_payment(
  p_order_id uuid, p_method text, p_amount_cents int,
  p_pos_reference text, p_fiscal_document text, p_staff_id uuid, p_customer_id uuid
) returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_payment uuid;
  v_total bigint;
  v_paid bigint;
  v_status text;
  v_settled uuid;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato a incassare' using errcode = '42501';
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 then
    raise exception 'importo non valido' using errcode = '23514';
  end if;

  -- Blocca l'ordine: serializza incassi concorrenti sullo stesso conto.
  select status, settled_customer_id into v_status, v_settled
    from orders where id = p_order_id for update;
  if not found then
    raise exception 'ordine inesistente' using errcode = '23514';
  end if;

  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_total
    from order_lines where order_id = p_order_id;
  -- Il coperto congelato sull'ordine: non e' una riga, ma e' dovuto lo stesso.
  select v_total + coalesce(covers::bigint * cover_charge_cents, 0) into v_total
    from orders where id = p_order_id;
  select coalesce(sum(amount_cents::bigint), 0) into v_paid
    from payments where order_id = p_order_id;

  if v_status = 'aperto' then
    null;   -- la strada normale
  elsif v_status = 'chiuso' and v_settled is not null and v_paid < v_total then
    -- Saldo di un sospeso. Piu' del residuo non si prende: un importo digitato
    -- storto creerebbe un credito fantasma che nessuna schermata mostra.
    if p_amount_cents::bigint > v_total - v_paid then
      raise exception 'importo superiore a quanto resta da saldare' using errcode = '23514';
    end if;
  else
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;

  insert into payments (order_id, method, amount_cents, pos_reference,
                        fiscal_document, staff_id, customer_id)
    values (p_order_id, p_method, p_amount_cents, p_pos_reference,
            p_fiscal_document, p_staff_id, p_customer_id)
    returning id into v_payment;

  if v_status = 'aperto' and v_paid + p_amount_cents::bigint >= v_total then
    update orders set status = 'chiuso', closed_at = now() where id = p_order_id;
  end if;
  return v_payment;
end;
$$;
