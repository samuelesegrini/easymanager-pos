-- Il servizio al banco: si batte un conto, arriva chi vuole solo il caffe', si
-- mette da parte il primo, si incassa il veloce, si riprende.
--
-- Nessuna entita' nuova. Una sala si dichiara «banco»: i suoi tavoli sono gli
-- slot di parcheggio, e tutto il resto — apertura, comanda, stampa, KDS, split,
-- incasso — continua a funzionare com'e'. L'indice `orders_one_open_per_table`
-- garantisce gia' un conto per slot, e il numero di parcheggi possibili e' il
-- numero di slot che il titolare crea.
--
-- ponytail: il banco e' una sala nascosta con N slot. Il tetto e' N: oltre,
-- servono ordini con table_id null e un canale 'banco', che vuol dire riscrivere
-- submit_order. Per un banco vero gli slot sono quattro o cinque: non vale il
-- cambio finche' non lo chiede qualcuno.

alter table rooms add column is_counter boolean not null default false;

-- La vista dice a chi disegna se quella riga e' uno slot di banco: la mappa di
-- sala li salta, la cassa mostra solo quelli. `create or replace view` ammette
-- di aggiungere colonne in coda, non di cambiarne di esistenti: il corpo e'
-- quello di 00013 (ultima versione della vista) con la join su `rooms` e
-- `rm.is_counter` in fondo alla select.
create or replace view table_status with (security_invoker = true) as
select t.id as table_id, t.room_id, t.name, t.seats, t.pos_x, t.pos_y, t.shape,
       o.id as order_id, o.covers, o.opened_at,
       (o.id is not null) as occupied,
       r.starts_at as reserved_at,
       r.customer_name as reserved_name,
       coalesce(p.ready_count, 0) as ready_count,
       rm.is_counter
from tables t
join rooms rm on rm.id = t.room_id
left join orders o on o.table_id = t.id and o.status = 'aperto'
left join lateral (
  select rr.starts_at, rr.customer_name
  from reservations rr
  where rr.table_id = t.id
    and rr.status in ('attesa','confermata')
    and rr.starts_at between now() - interval '30 minutes' and now() + interval '3 hours'
  order by rr.starts_at
  limit 1
) r on true
left join lateral (
  select count(*)::int as ready_count
  from order_lines l
  where l.order_id = o.id and l.status = 'pronta'
) p on true;
grant select on table_status to authenticated;
revoke all on table table_status from anon;

-- «Svuotare uno scontrino»: il conto sbagliato si annulla.
--
-- Non si cancella: le righe sono gia' passate in cucina e nel magazzino, e un
-- delete le farebbe sparire dallo storico come se non fossero mai esistite. Un
-- conto con incassi sopra non si annulla affatto — quello e' un reso, che e' un
-- documento fiscale, non una gomma da cancellare.
create or replace function cancel_order(p_order_id uuid)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('sala','cassa','admin') then
    raise exception 'ruolo non autorizzato ad annullare un conto' using errcode = '42501';
  end if;
  if exists (select 1 from payments where order_id = p_order_id) then
    raise exception 'un conto con incassi registrati non si annulla: si fa un reso'
      using errcode = '23514';
  end if;
  update orders set status = 'annullato', closed_at = now()
   where id = p_order_id and status = 'aperto';
  if not found then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;
end;
$$;
revoke execute on function cancel_order(uuid) from public, anon;
grant execute on function cancel_order(uuid) to authenticated;
