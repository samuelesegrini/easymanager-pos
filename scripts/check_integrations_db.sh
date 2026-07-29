#!/bin/bash
# Nota sul metodo: le RPC di import si chiamano DAVVERO come `service_role` (così la
# GRANT è messa alla prova, non solo il controllo su auth.role()), ma le verifiche si
# fanno dopo `reset role`. In questo progetto `service_role` non ha grant sulle
# tabelle — è una scelta della review di sicurezza del Piano 1 — e in produzione non
# ne ha bisogno: passa dalla funzione `security definer`.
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

assert f "authenticated non scrive gli eventi webhook" \
  "select has_table_privilege('authenticated','webhook_events','insert')"
assert t "il servizio scrive il diario eventi" \
  "select has_table_privilege('service_role','webhook_events','insert')"
assert t "il servizio puo' chiamare l'import ordini" \
  "select has_function_privilege('service_role','import_external_order(text,text,text,int,text,jsonb)','execute')"
assert f "authenticated NON puo' chiamare l'import ordini" \
  "select has_function_privilege('authenticated','import_external_order(text,text,text,int,text,jsonb)','execute')"
assert t "import_external_order usa security definer" \
  "select prosecdef from pg_proc where oid='public.import_external_order(text,text,text,int,text,jsonb)'::regprocedure"
assert t "ordini e prenotazioni hanno l'identita esterna unica" \
  "select count(*)=2 from pg_constraint
    where conname in ('orders_external_identity','reservations_external_identity')"

# Il cuore: ordine delivery senza tavolo, prezzi congelati dal trigger, idempotente,
# e magazzino scaricato come per un ordine interno.
assert_sql_succeeds "import ordine delivery: senza tavolo, congelato, idempotente, scarica" "
begin;
-- Setup da proprietario: la mappa piatti la gestisce l'admin dall'app, non il servizio.
insert into external_menu_map (source, external_ref, menu_item_id)
  select 'deliverect','SKU-MARGHERITA', id from menu_items where name='Margherita'
  on conflict do nothing;
select set_config('em.prod',
  (select ri.product_id::text from recipe_items ri
     join menu_items mi on mi.id = ri.menu_item_id where mi.name='Margherita' limit 1), true);
select set_config('em.giacenza_prima',
  (select giacenza::text from product_stock
    where product_id = current_setting('em.prod')::uuid), true);

-- Da qui in poi si è il servizio, come l'Edge Function.
select set_config('request.jwt.claims','{\"role\":\"service_role\"}', true);
set local role service_role;
do \$\$
declare v_first uuid; v_second uuid; v_lines jsonb;
begin
  v_lines := jsonb_build_array(jsonb_build_object(
    'external_item_ref','SKU-MARGHERITA','quantity',2,'note','senza basilico'));
  v_first  := import_external_order('deliverect','DLV-T1','delivery',2,'Mario Rossi', v_lines);
  -- Stesso evento due volte (i portali riprovano): stesso ordine.
  v_second := import_external_order('deliverect','DLV-T1','delivery',2,'Mario Rossi', v_lines);
  if v_first <> v_second then raise exception 'import non idempotente'; end if;
  perform set_config('em.ordine', v_first::text, true);

  -- Un piatto non mappato non si inventa: solleva.
  begin
    perform import_external_order('deliverect','DLV-T2','delivery',1,'X',
      jsonb_build_array(jsonb_build_object('external_item_ref','SKU-IGNOTO','quantity',1)));
    raise exception 'piatto non mappato accettato';
  exception when foreign_key_violation then null;
  end;
end
\$\$;

-- Verifiche da proprietario.
reset role;
do \$\$
declare v_order uuid := current_setting('em.ordine')::uuid; v_dopo numeric; v_prima numeric;
begin
  if (select table_id from orders where id=v_order) is not null then
    raise exception 'ordine delivery ha un tavolo';
  end if;
  if (select channel from orders where id=v_order) <> 'delivery' then
    raise exception 'canale errato';
  end if;
  if (select count(*) from order_lines where order_id=v_order) <> 1 then
    raise exception 'il retry ha duplicato le righe';
  end if;
  if (select unit_price_cents from order_lines where order_id=v_order) <= 0
     or (select department from order_lines where order_id=v_order) is null
     or (select vat_rate from order_lines where order_id=v_order) is null then
    raise exception 'riga importata senza snapshot di prezzo/reparto/IVA';
  end if;
  if (select note from order_lines where order_id=v_order) <> 'senza basilico' then
    raise exception 'nota persa nell import';
  end if;
  -- Lo scarico automatico per ricetta vale anche per il delivery.
  v_prima := current_setting('em.giacenza_prima')::numeric;
  select giacenza into v_dopo from product_stock
    where product_id = current_setting('em.prod')::uuid;
  if v_dopo >= v_prima then
    raise exception 'ordine delivery non ha scaricato il magazzino (% -> %)', v_prima, v_dopo;
  end if;
end
\$\$;
rollback;"

assert_sql_succeeds "import prenotazione esterna: senza tavolo, in agenda, idempotente" "
begin;
select set_config('request.jwt.claims','{\"role\":\"service_role\"}', true);
set local role service_role;
do \$\$
declare v_a uuid; v_b uuid; v_start timestamptz := now() + interval '2 days';
begin
  v_a := import_external_reservation('thefork','TF-1','Anna Bianchi','333',
                                     v_start, v_start + interval '2 hours', 4, 'vicino finestra');
  v_b := import_external_reservation('thefork','TF-1','Anna Bianchi','333',
                                     v_start, v_start + interval '2 hours', 4, 'vicino finestra');
  if v_a <> v_b then raise exception 'import prenotazione non idempotente'; end if;
  perform set_config('em.pren', v_a::text, true);
end
\$\$;
reset role;
do \$\$
declare v_id uuid := current_setting('em.pren')::uuid;
begin
  if (select table_id from reservations where id=v_id) is not null then
    raise exception 'prenotazione esterna arriva con un tavolo gia assegnato';
  end if;
  if not exists (select 1 from reservations_day where id = v_id) then
    raise exception 'prenotazione esterna non compare in agenda';
  end if;
  if (select external_source from reservations where id=v_id) <> 'thefork' then
    raise exception 'origine della prenotazione persa';
  end if;
end
\$\$;
rollback;"

assert_sql_succeeds "una postazione non puo' importare dall'esterno" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"},\"role\":\"authenticated\"}', true);
set local role authenticated;
do \$\$
begin
  begin
    perform import_external_order('deliverect','DLV-X','delivery',1,'Z','[]'::jsonb);
    raise exception 'la cassa ha importato un ordine esterno';
  exception when insufficient_privilege then null;
  end;
  begin
    perform import_external_reservation('thefork','TF-X','A',null,now(),now()+interval '1 hour',2,null);
    raise exception 'la cassa ha importato una prenotazione esterna';
  exception when insufficient_privilege then null;
  end;
end
\$\$;
rollback;"

echo "INTEGRATIONS DB OK"
