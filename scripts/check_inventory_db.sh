#!/bin/bash
set -euo pipefail
CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"
if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2; exit 1
fi
db_query() { docker exec -i "$CONTAINER" psql -U postgres -d postgres -tAc "$1"; }
assert() {
  local expected="$1" label="$2" sql="$3" actual
  actual="$(db_query "$sql")"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $label -- atteso '$expected', ottenuto '$actual'" >&2; exit 1
  fi
}
assert_sql_succeeds() {
  local label="$1" sql="$2"
  if ! db_query "$sql" >/dev/null; then echo "FAIL: $label" >&2; exit 1; fi
}

assert f "authenticated non inserisce movimenti direttamente" \
  "select has_table_privilege('authenticated','stock_movements','insert')"
assert t "record_movement usa security definer" \
  "select prosecdef from pg_proc where oid='public.record_movement(uuid,numeric,text,date,text,uuid,integer)'::regprocedure"

# Lo scarico automatico per ricetta scarica gli ingredienti quando si invia una comanda.
assert_sql_succeeds "submit_order scarica la ricetta; piatto senza ricetta non tocca il magazzino" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"sala\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_staff uuid; v_item uuid; v_prod uuid;
  v_before numeric; v_after numeric; v_sub uuid := gen_random_uuid();
  v_plain uuid; v_moves_before int; v_moves_after int; v_sub2 uuid := gen_random_uuid();
begin
  select id into v_table from tables where name='1';
  select id into v_staff from staff where name='Mario';
  -- Margherita ha una ricetta di seed (vedi seed.sql): scarica farina.
  select id into v_item from menu_items where name='Margherita';
  select product_id into v_prod from recipe_items where menu_item_id=v_item limit 1;
  if v_prod is null then raise exception 'seed: manca la ricetta della Margherita'; end if;
  select giacenza into v_before from product_stock where product_id=v_prod;

  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',2,'variants','[]'::jsonb,'course',1)));

  select giacenza into v_after from product_stock where product_id=v_prod;
  if v_after >= v_before then
    raise exception 'scarico ricetta non applicato (prima % dopo %)', v_before, v_after;
  end if;
  -- 2 pizze x 0.2 kg = 0.4 kg scaricati
  if (v_before - v_after) <> 0.4 then
    raise exception 'quantita scaricata errata: %', (v_before - v_after);
  end if;

  -- Un piatto SENZA ricetta non deve generare movimenti (ne errori).
  select mi.id into v_plain from menu_items mi
    where not exists (select 1 from recipe_items r where r.menu_item_id = mi.id)
    limit 1;
  if v_plain is null then raise exception 'seed: serve un piatto senza ricetta'; end if;
  select count(*) into v_moves_before from stock_movements;
  perform submit_order(v_sub2, (select id from tables where name='2'), 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_plain,'quantity',1,'variants','[]'::jsonb,'course',1)));
  select count(*) into v_moves_after from stock_movements;
  if v_moves_after <> v_moves_before then
    raise exception 'piatto senza ricetta ha mosso il magazzino';
  end if;
end
\$\$;
rollback;"

# La lista della spesa e una vista: i prodotti sotto soglia ci compaiono da soli.
assert_sql_succeeds "lista spesa mostra i prodotti sotto soglia" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"admin\"}}', true);
-- Le condizioni se le crea l'harness, dentro la transazione: la giacenza di seed
-- deriva coi run (ogni comanda con ricetta scarica davvero), e un assert legato a
-- quel valore fallirebbe col tempo pur essendo corretta la vista. Qui si porta la
-- farina sopra soglia e si azzera il pomodoro, poi si verifica. Il rollback pulisce.
insert into stock_movements (product_id, quantity, kind)
  select id, min_stock + 1000, 'carico' from products where name = 'Farina';
insert into stock_movements (product_id, quantity, kind)
  select id, -(select coalesce(giacenza,0) from product_stock where name = 'Pomodoro'),
         'rettifica'
  from products where name = 'Pomodoro'
    and (select coalesce(giacenza,0) from product_stock where name = 'Pomodoro') <> 0;
set local role authenticated;
do \$\$
begin
  -- Pomodoro a giacenza 0 con soglia 3 -> deve comparire in lista.
  if not exists (select 1 from shopping_list where name = 'Pomodoro') then
    raise exception 'Pomodoro non e in lista della spesa';
  end if;
  -- Farina appena caricata ben oltre la soglia -> NON deve comparire.
  if exists (select 1 from shopping_list where name = 'Farina') then
    raise exception 'Farina in lista pur essendo sopra soglia';
  end if;
end
\$\$;
rollback;"

echo "INVENTORY DB OK"
