#!/bin/bash
# scripts/check_feedback_db.sh
# Verifica la 00025: default, vincolo di scala, e -- il punto vero -- che la
# funzione tocchi soltanto la postazione di chi chiama.
set -euo pipefail
cd "$(dirname "$0")/.."
source "$(dirname "$0")/db_assert.sh"

echo "-- default delle tre colonne"
# `||` forza il cast a text: un boolean concatenato stampa 'true'/'false', non
# 't'/'f' (quello e' solo l'output diretto di una colonna boolean non concatenata).
assert "true|true|80" "una postazione nuova nasce con suono e aptica accesi, volume 80" \
"begin;
  insert into stations (name, role) values ('P11 default', 'cucina');
  select sound_enabled || '|' || haptics_enabled || '|' || sound_volume
    from stations where name = 'P11 default';
rollback;"

echo "-- il volume sta nella scala"
# In begin/rollback come ogni altro assert_sql_fails del repo (check_combo_db.sh,
# check_fiscal_db.sh, ecc.): se il vincolo dovesse mai regredire l'insert
# riuscirebbe davvero, e senza rollback la riga fuori scala resterebbe a
# sporcare le run successive invece di limitarsi a far fallire l'asserzione.
assert_sql_fails "un volume sopra 100 e' rifiutato dal vincolo" \
"begin;
insert into stations (name, role, sound_volume) values ('P11 fuori', 'sala', 101);
rollback;"
assert_sql_fails "un volume negativo e' rifiutato dal vincolo" \
"begin;
insert into stations (name, role, sound_volume) values ('P11 neg', 'sala', -1);
rollback;"

echo "-- la funzione tocca solo la riga di chi chiama"
# auth_user_id referenzia auth.users: senza una riga li' per i due UUID finti,
# l'insert sulle postazioni fallirebbe di foreign key prima ancora di arrivare
# al punto della prova. `perform` e' plpgsql, non SQL semplice: va chiuso in un
# `do $$ ... $$` come fa il resto degli harness quando invocano una funzione
# void per il suo effetto (vedi check_combo_db.sh).
#
# I tre parametri sono TUTTI non-default (false, false, 60 contro true, true,
# 80): con haptics_enabled=true la chiamata sarebbe indistinguibile da un
# haptics_enabled mai scritto. Per lo stesso motivo entrambe le sub-select
# leggono tutte e tre le colonne, non solo due: altrimenti una funzione che
# dimentica di scrivere haptics_enabled passerebbe questa prova.
assert "false|false|60|true|true|80" \
  "set_my_station_feedback cambia la mia postazione e non quella accanto" \
"begin;
  insert into auth.users (id) values
    ('99999999-9999-9999-9999-999999999999'),
    ('88888888-8888-8888-8888-888888888888');
  insert into stations (id, name, role, auth_user_id)
    values ('11111111-1111-1111-1111-111111111111', 'P11 mia', 'cucina',
            '99999999-9999-9999-9999-999999999999');
  insert into stations (id, name, role, auth_user_id)
    values ('22222222-2222-2222-2222-222222222222', 'P11 altrui', 'sala',
            '88888888-8888-8888-8888-888888888888');
  set local \"request.jwt.claims\" =
    '{\"sub\":\"99999999-9999-9999-9999-999999999999\",\"app_metadata\":{\"station_role\":\"cucina\"}}';
  set local role authenticated;
  do \$\$ begin perform set_my_station_feedback(false, false, 60::smallint); end \$\$;
  reset role;
  select (select sound_enabled || '|' || haptics_enabled || '|' || sound_volume from stations
            where id = '11111111-1111-1111-1111-111111111111')
      || '|' ||
         (select sound_enabled || '|' || haptics_enabled || '|' || sound_volume from stations
            where id = '22222222-2222-2222-2222-222222222222');
rollback;"

echo "-- una postazione non admin non scrive comunque la tabella a mano"
# Su una UPDATE la RLS filtra invece di sollevare (a differenza della INSERT):
# la USING clause di admin_write_stations esclude in silenzio tutte le righe,
# la UPDATE va comunque a buon fine ma non tocca nulla. assert_sql_fails non
# vedrebbe mai l'errore che non arriva; si verifica invece che il valore sia
# rimasto quello di partenza.
assert "80" "la scrittura diretta su stations resta admin: l'update non tocca nulla" \
"begin;
  insert into stations (id, name, role, sound_volume)
    values ('33333333-3333-3333-3333-333333333333', 'P11 guardia', 'sala', 80);
  set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cucina\"}}';
  set local role authenticated;
  update stations set sound_volume = 0
   where id = '33333333-3333-3333-3333-333333333333';
  reset role;
  select sound_volume from stations where id = '33333333-3333-3333-3333-333333333333';
rollback;"

echo "CHECK FEEDBACK DB OK"
