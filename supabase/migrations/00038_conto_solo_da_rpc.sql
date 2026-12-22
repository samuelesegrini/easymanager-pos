-- 00038: lo stato di un conto lo cambiano solo le RPC.
--
-- La 00036 ha messo il turno, il permesso e il registro davanti a `cancel_order`
-- e ai pagamenti, ma dalla 00003 restava aperta la porta accanto: il grant per
-- colonna `update (status, closed_at)` su `orders`. Una postazione sala, anche
-- senza turno, poteva annullare o chiudere un conto con una PATCH diretta:
-- niente permesso, niente riga nel registro, e `closed_at` deciso dall'orologio
-- del dispositivo, cioe' dal giorno di incasso che preferiva.
--
-- L'app non usa quella strada: apre con `open_order`, chiude incassando o
-- sospendendo, annulla con `cancel_order`, tutte `security definer`. Quindi si
-- toglie il grant, e con lui la policy che non ha piu' niente da autorizzare.
revoke update on public.orders from anon, authenticated;
revoke update (status, closed_at) on public.orders from anon, authenticated;
drop policy staff_update_orders on public.orders;

-- Il conto sospeso era l'altra chiusura rimasta fuori dalla 00036: bastava una
-- postazione cassa, anche senza turno, per far uscire un conto non pagato, e non
-- restava scritto chi lo aveva deciso. Stesso involucro delle altre RPC: il
-- corpo della 00033 va in `interno`, davanti ci sta il permesso di chi incassa.
alter table action_log drop constraint action_log_action_check;
alter table action_log add constraint action_log_action_check check (action in (
  'turno_aperto', 'turno_chiuso', 'pin_errato', 'annullamento', 'sconto',
  'reso', 'prezzo_libero', 'cambio_listino', 'riscatto_punti', 'sospeso'));

alter function public.suspend_order(uuid, uuid) set schema interno;

create function suspend_order(p_order_id uuid, p_customer_id uuid)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid; v_residuo bigint;
begin
  v_staff := interno.chi_agisce('cassiere', null);
  perform interno.suspend_order(p_order_id, p_customer_id);
  -- Lo stesso totale del corpo: righe, coperto, meno sconto e gia' incassato.
  select coalesce((select sum(unit_price_cents::bigint * quantity)
                     from order_lines where order_id = o.id), 0)
         + coalesce(o.covers::bigint * o.cover_charge_cents, 0)
         - coalesce(o.discount_cents, 0)
         - coalesce((select sum(amount_cents::bigint)
                       from payments where order_id = o.id), 0)
    into v_residuo from orders o where o.id = p_order_id;
  perform interno.registra('sospeso', v_staff, p_order_id, v_residuo,
    jsonb_build_object('cliente', p_customer_id));
end;
$$;
revoke execute on function suspend_order(uuid, uuid) from public, anon;
grant execute on function suspend_order(uuid, uuid) to authenticated;
revoke all on all functions in schema interno from public, anon, authenticated;
