-- Il riscatto punti era in due atti, e fra i due c'era la rete.
--
-- `redeem_points` scalava i punti sul registro e restituiva lo sconto; il client
-- registrava poi il pagamento con `record_payment`. Se la seconda chiamata non
-- arrivava — rete caduta, ordine chiuso nel frattempo, qualunque cosa — i punti
-- erano gia' scalati e lo sconto non esisteva. Il conto restava intero, quindi
-- nessuna quadratura di cassa se ne accorgeva: il cliente pagava tutto e aveva
-- perso i punti. E l'errore che il cassiere vedeva era un guasto di rete
-- generico, davanti al quale la reazione giusta e' riprovare — bruciando altri
-- punti a ogni tentativo.
--
-- Qui i due atti diventano uno solo. `loyalty_movements.payment_id` esiste dal
-- 00010 proprio per legare il movimento al pagamento che lo incarna: per i
-- riscatti era sempre rimasto nullo, e adesso e' la chiave che rende il legame
-- verificabile a posteriori (un riscatto senza pagamento diventa una riga che
-- non puo' esistere, non un'ipotesi da controllare a mano).
--
-- `redeem_points` resta: EMLoyalty la usa per il riscatto fuori cassa, dove non
-- c'e' un ordine su cui registrare nulla.
create or replace function redeem_points_as_payment(
  p_customer_id uuid, p_order_id uuid, p_points int, p_staff_id uuid
) returns int language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_saldo int;
  v_value int;
  v_cents int;
  v_payment uuid;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato al riscatto' using errcode = '42501';
  end if;
  if p_points is null or p_points <= 0 then
    raise exception 'punti non validi' using errcode = '23514';
  end if;

  -- Blocca il cliente: due casse non possono riscattare lo stesso saldo insieme.
  perform 1 from customers where id = p_customer_id for update;
  if not found then
    raise exception 'cliente inesistente' using errcode = '23503';
  end if;

  select coalesce(sum(points), 0) into v_saldo
    from loyalty_movements where customer_id = p_customer_id;
  if v_saldo < p_points then
    raise exception 'punti insufficienti' using errcode = '23514';
  end if;

  select point_value_cents into v_value from loyalty_settings limit 1;
  v_cents := p_points * v_value;
  if v_cents is null or v_cents <= 0 then
    raise exception 'sconto non valido' using errcode = '23514';
  end if;

  -- Il pagamento passa da `record_payment` invece di essere inserito qui: cosi'
  -- il riscatto eredita senza copiarle il lock sull'ordine, il controllo di
  -- ruolo e la chiusura del conto quando il saldo e' raggiunto. Se quella alza
  -- un'eccezione — ordine non aperto, importo non valido — siamo dentro la
  -- stessa transazione e il movimento punti qui sotto non viene mai scritto.
  v_payment := record_payment(
    p_order_id, 'altro', v_cents, null, null, p_staff_id, p_customer_id
  );

  insert into loyalty_movements (customer_id, points, payment_id, reason)
    values (p_customer_id, -p_points, v_payment, 'riscatto');

  return v_cents;
end;
$$;
revoke execute on function redeem_points_as_payment(uuid,uuid,int,uuid) from public, anon;
grant execute on function redeem_points_as_payment(uuid,uuid,int,uuid) to authenticated;
