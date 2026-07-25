-- Read model per il Kitchen Display: le righe ancora "vive" (ordine aperto, riga
-- non ancora servita) con il contesto d'ordine che serve al passe (tavolo, canale,
-- istante d'apertura). Una sola vista per tutti i reparti: il filtro per reparto lo
-- mette il chiamante con WHERE department = ..., sfruttando l'indice
-- order_lines_by_department (department, status) creato nel Piano 3.
-- security_invoker: valgono le RLS delle tabelle sotto (read_order_lines, read_orders,
-- read_tables concedono già il select ad authenticated), niente permessi nuovi.
create view kitchen_lines with (security_invoker = true) as
select l.id,
       l.order_id,
       l.item_name,
       l.quantity,
       l.variants,
       l.note,
       l.department,
       l.course,
       l.status,
       l.created_at,
       o.channel,
       o.opened_at as order_opened_at,
       t.name      as table_name
from order_lines l
join orders o on o.id = l.order_id
left join tables t on t.id = o.table_id
where o.status = 'aperto'
  and l.status <> 'servita';

grant select on kitchen_lines to authenticated;
