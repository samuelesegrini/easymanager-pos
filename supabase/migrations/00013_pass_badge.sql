-- Il ritorno cucina→sala (spec §5 flusso 2), che mancava: il cuoco segna «pronta»
-- ma il cameriere non lo sapeva, perché la mappa di sala non riportava nulla.
--
-- Il conteggio sta nella vista che la sala già legge: nessuna query nuova, nessuna
-- sottoscrizione in più per ottenere il dato. La colonna va in coda, così
-- `create or replace` è lecito e chi legge solo le vecchie non se ne accorge.
create or replace view table_status with (security_invoker = true) as
select t.id as table_id, t.room_id, t.name, t.seats, t.pos_x, t.pos_y, t.shape,
       o.id as order_id, o.covers, o.opened_at,
       (o.id is not null) as occupied,
       r.starts_at as reserved_at,
       r.customer_name as reserved_name,
       coalesce(p.ready_count, 0) as ready_count
from tables t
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
