-- Correzioni dalla review trasversale (tutti e 8 i piani guardati insieme).

-- 1. `revenue_today` era eseguibile da `anon`: bastava la chiave pubblica — quella
-- dentro ogni iPad, estraibile in un minuto — per leggere l'incasso del locale.
-- La causa: in Postgres una funzione nasce con EXECUTE a PUBLIC, quindi la
-- `grant ... to authenticated` non restringeva nulla. Tutte le altre RPC del
-- progetto hanno la revoca; questa era sfuggita.
revoke execute on function revenue_today(text) from public, anon;

-- 2. `payments.order_id` cascadeva: cancellare un ordine portava via anche i suoi
-- incassi. Oggi nessun ruolo dell'app può cancellare ordini, quindi non era una
-- falla — ma un record di pagamento non deve poter sparire come effetto
-- collaterale. Con `restrict` la cancellazione viene rifiutata finché ci sono
-- incassi collegati: i soldi si stornano, non si fanno evaporare.
alter table payments drop constraint payments_order_id_fkey;
alter table payments add constraint payments_order_id_fkey
  foreign key (order_id) references orders (id) on delete restrict;

-- 3. Le viste avevano ancora i privilegi di default verso `anon`
-- (TRUNCATE/REFERENCES/TRIGGER). Inerti in pratica — `anon` non ha CREATE su
-- `public` e una vista non si tronca — ma le tabelle base li revocano
-- esplicitamente: o la convenzione vale ovunque, o non è una convenzione.
revoke all on table
  table_status, kitchen_lines, product_stock, expiring_lots,
  shopping_list, customer_points, reservations_day, metric_reports
  from anon;
