-- I permessi del database non dipendono piu' dal default della piattaforma.
--
-- Le migrazioni precedenti concedono ad `anon`/`authenticated` solo cio' che
-- serve (spesso per colonna, per esempio `update (status)` su `order_lines`),
-- ma non revocano i permessi di tabella che Supabase concedeva in automatico
-- con il comportamento legacy (`auto_expose_new_tables`). Su un database nato
-- con quel default i grant per colonna non limitano niente: una postazione
-- di sala poteva scrivere `orders.discount_cents` e `tip_cents` senza passare
-- dalle RPC che li controllano.
--
-- Questa migrazione porta qualunque database allo stato che le migrazioni
-- 00001-00033 producono con il default nuovo (nessuna esposizione
-- automatica), che e' quello verificato dagli harness `scripts/check_*_db.sh`.
-- Su un database gia' nato con il default nuovo non cambia niente.
-- `service_role` resta com'e': aggira comunque RLS ed e' usato solo dalle
-- Edge Functions.

-- 1. Le tabelle e le viste future non si espongono da sole.
alter default privileges for role postgres in schema public
  revoke all on tables from anon, authenticated;
alter default privileges for role postgres in schema public
  revoke all on sequences from anon, authenticated;
alter default privileges for role postgres in schema public
  revoke execute on functions from anon, authenticated;

-- 2. Via i permessi di tabella concessi solo dal default legacy.

revoke delete, insert, select, update on public.combo_groups from anon;
revoke delete, insert, select, update on public.combo_options from anon;
revoke delete, insert, references, trigger, truncate, update on public.customer_open_balance from authenticated;
revoke delete, insert, references, trigger, truncate, update on public.customer_points from authenticated;
revoke delete, insert, select, update on public.customers from anon;
revoke delete on public.customers from authenticated;
revoke delete, insert, references, trigger, truncate, update on public.daily_payments from authenticated;
revoke delete, insert, references, trigger, truncate, update on public.daily_sales from authenticated;
revoke delete, insert, select, update on public.devices from anon;
revoke delete, insert, references, trigger, truncate, update on public.dish_cost from authenticated;
revoke delete, insert, references, trigger, truncate, update on public.expiring_lots from authenticated;
revoke delete, insert, select, update on public.external_menu_map from anon;
revoke select on public.fiscal_documents from anon;
revoke delete, insert, references, trigger, truncate, update on public.hourly_sales from authenticated;
revoke delete, insert, references, trigger, truncate, update on public.item_sales from authenticated;
revoke delete, insert, references, trigger, truncate, update on public.kitchen_lines from authenticated;
revoke delete, insert, references, trigger, truncate, update on public.lot_residuals from authenticated;
revoke select on public.loyalty_movements from anon;
revoke delete, insert, select, update on public.loyalty_settings from anon;
revoke delete, insert on public.loyalty_settings from authenticated;
revoke delete, insert, select, update on public.menu_categories from anon;
revoke delete, insert, select, update on public.menu_items from anon;
revoke delete, references, trigger, truncate, update on public.metric_reports from authenticated;
revoke delete, select, update on public.order_lines from anon;
revoke delete, update on public.order_lines from authenticated;
revoke delete, insert, select, update on public.orders from anon;
revoke delete, insert, update on public.orders from authenticated;
revoke select on public.payments from anon;
revoke delete, insert, references, trigger, truncate, update on public.prep_times from authenticated;
revoke delete, insert, select, update on public.price_list_items from anon;
revoke delete, insert, select, update on public.price_lists from anon;
revoke delete, insert, references, trigger, truncate, update on public.product_cost from authenticated;
revoke delete, insert, references, trigger, truncate, update on public.product_stock from authenticated;
revoke delete, insert, select, update on public.products from anon;
revoke delete, insert, select, update on public.recipe_items from anon;
revoke select on public.reservations from anon;
revoke delete, insert, references, trigger, truncate, update on public.reservations_day from authenticated;
revoke delete, insert, select, update on public.rooms from anon;
revoke delete, insert, references, trigger, truncate, update on public.shopping_list from authenticated;
revoke delete, insert, select, update on public.staff from anon;
revoke delete, insert, select, update on public.stations from anon;
revoke select on public.stock_movements from anon;
revoke delete, insert, references, trigger, truncate, update on public.table_status from authenticated;
revoke delete, insert, select, update on public.tables from anon;
revoke select on public.tip_allocations from anon;
revoke delete, insert, select, update on public.tip_settings from anon;
revoke delete, insert on public.tip_settings from authenticated;
revoke delete, insert, references, trigger, truncate, update on public.tip_totals_by_staff from authenticated;
revoke select on public.webhook_events from anon;

-- 3. Le funzioni che anon non deve poter chiamare.
revoke execute on function public.set_my_station_feedback(p_sound_enabled boolean, p_haptics_enabled boolean, p_sound_volume smallint) from public, anon;

-- 4. Revocare un permesso di tabella toglie anche quello per colonna:
--    si rimettono i grant per colonna voluti dalle migrazioni precedenti.
grant update (status) on public.order_lines to authenticated;
grant update (closed_at, status) on public.orders to authenticated;
grant select (active, id, name, permissions) on public.staff to authenticated;
grant update (active, name, permissions) on public.staff to authenticated;
