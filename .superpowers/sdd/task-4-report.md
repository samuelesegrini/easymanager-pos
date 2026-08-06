# Task 4 report: migrazione 00025 — le impostazioni di feedback della postazione

## Status: DONE

Nota: questo file sostituisce un report omonimo di un piano precedente ("Piano 9
— Task 4 — EMCore: allergeni tipizzati..."), non correlato a questo lavoro.

## Cosa ho implementato

Seguiti gli step del brief in ordine.

1. **`supabase/migrations/00025_feedback_postazione.sql`** (nuovo) — l'SQL dello
   Step 1 del brief, **verbatim, zero modifiche**: tre colonne su `stations`
   (`sound_enabled`, `haptics_enabled`, `sound_volume` con vincolo 0-100) e la
   funzione `security definer` `set_my_station_feedback(...)`, che aggiorna solo
   la riga con `auth_user_id = auth.uid()`.
2. **`scripts/db_assert.sh`** — verificato con `grep -n "assert_sql_fails"`: **già
   presente** (righe 34-37, con anche `assert_sql_fails_with` per il caso in cui
   serve l'SQLSTATE). Non ho aggiunto nulla, come da nota di risoluzione
   ambiguità #2 del mio incarico.
3. **`scripts/check_feedback_db.sh`** (nuovo) — l'harness, con **quattro
   correzioni necessarie** rispetto al testo letterale dello Step 4 del brief
   (dettagliate sotto: la SQL così com'era scritta non gira, o non prova quello
   che dice di provare). L'intento e le etichette di ogni asserzione sono
   invariati; ho corretto solo ciò che era tecnicamente sbagliato.
4. **`scripts/verify.sh`** — aggiunte le due righe subito dopo
   `check_combo_db.sh`, prima di `Edge Functions`, come richiesto.

## Le quattro correzioni all'harness (con evidenza)

Il testo del brief per lo Step 4 è impreciso, in quattro punti concreti e
verificabili — non ipotetici. Per ciascuno: la prova che il testo originale non
funziona, e cosa ho cambiato.

### 1. Boolean concatenato con `||` stampa `true`/`false`, non `t`/`f`

Il brief si aspetta `"t|t|80"` e `"f|60|t|80"`. `psql` stampa `t`/`f` solo
quando la colonna resta di tipo `boolean` fino al client; `||` forza un cast
implicito a `text`, e quel cast produce `'true'`/`'false'`.

```
$ docker exec -i supabase_db_easymanager psql -tAc "select true || '|' || false;"
true|false
$ docker exec -i supabase_db_easymanager psql -tAc "select true, false;"
t|f
```

Corretto: gli attesi diventano `"true|true|80"` e `"false|60|true|80"`.

### 2. `auth_user_id` referenzia `auth.users`: gli UUID finti falliscono la FK

Il brief inserisce postazioni con `auth_user_id = '99999999-...'` e
`'88888888-...'`, UUID inventati per far combaciare il claim `sub`. Ma la
colonna ha `references auth.users (id)`, e nessuna riga con quegli id esiste
(il seed usa `gen_random_uuid()`):

```
$ docker exec -i supabase_db_easymanager psql -tAc "
begin;
insert into stations (id, name, role, auth_user_id)
  values ('11111111-1111-1111-1111-111111111111', 'FK test', 'cucina',
          '99999999-9999-9999-9999-999999999999');
rollback;"
ERROR:  insert or update on table "stations" violates foreign key constraint
"stations_auth_user_id_fkey"
DETAIL:  Key (auth_user_id)=(99999999-9999-9999-9999-999999999999) is not
present in table "users".
```

Corretto: dentro la stessa transazione (che va comunque in `rollback`, quindi
nessun residuo), inserisco prima due righe minime in `auth.users` con quegli
stessi id (`id` è l'unica colonna NOT NULL senza default; verificato via
`information_schema.columns`; nessun trigger applicativo su `auth.users` in
questo progetto, verificato via `pg_trigger`).

### 3. `perform` è plpgsql, non SQL semplice

Il brief chiama `perform set_my_station_feedback(...)` come statement diretto
dentro il blocco `begin;...;rollback;`. `perform` esiste solo dentro un corpo
plpgsql:

```
ERROR:  syntax error at or near "perform"
LINE 15:   perform set_my_station_feedback(false, true, 60::smallint)...
```

Corretto: chiuso in `do $$ begin perform ...; end $$;`, lo stesso pattern già
usato da `check_combo_db.sh` per invocare funzioni per il loro effetto
collaterale.

Con le correzioni 2 e 3 insieme, il valore reale prodotto dal blocco è:

```
$ docker exec -i supabase_db_easymanager psql -tAc "<query corretta>"
false|60|true|80
```
— che è anche l'atteso giusto (combinato con la correzione 1).

### 4. La UPDATE sotto RLS filtra in silenzio, non solleva errore

L'ultima asserzione del brief usa `assert_sql_fails` su una `update stations
set sound_volume = 0;` fatta da una postazione non-admin. Ma su una `UPDATE`
(a differenza della `INSERT`) la clausola `USING` della policy fa da filtro
implicito: se nessuna riga soddisfa `station_role() = 'admin'`, la `UPDATE`
**va comunque a buon fine**, semplicemente non tocca nessuna riga. Nessun
errore da intercettare:

```
$ docker exec -i supabase_db_easymanager psql -tAc "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cucina\"}}';
set local role authenticated;
update stations set sound_volume = 0;
select 'after-update';
rollback;"
after-update
---EXIT CODE: 0
```

Con `assert_sql_fails` così com'è, questa riga dell'harness avrebbe sempre
riportato **FAIL** (lo statement riesce sempre, quindi "doveva fallire" è
falso) — indipendentemente dal fatto che l'RLS funzioni o no. Non è
un'asserzione troppo permissiva: è un'asserzione rotta, che non gira mai fino
in fondo.

Corretto: cambiata da `assert_sql_fails` a `assert`, mirata su una riga
identificata per id, verificando che il valore **resti quello di partenza**
(`80`) dopo il tentativo di scrittura diretta da non-admin — che è
esattamente ciò che l'etichetta dell'asserzione dichiara di provare.

## Comandi eseguiti e output

```
$ supabase db reset
...
Applying migration 00024_menu_composto.sql...
Applying migration 00025_feedback_postazione.sql...
Seeding data from supabase/seed.sql...
Restarting containers...
Finished supabase db reset on branch main.
```

```
$ chmod +x scripts/check_feedback_db.sh
$ ./scripts/check_feedback_db.sh
-- default delle tre colonne
-- il volume sta nella scala
-- la funzione tocca solo la riga di chi chiama
-- una postazione non admin non scrive comunque la tabella a mano
CHECK FEEDBACK DB OK
```

Confermato anche esplicitamente sotto `/bin/bash` (3.2.57, quello di sistema —
vedi vincolo sull'ambiente):
```
$ /bin/bash scripts/check_feedback_db.sh
CHECK FEEDBACK DB OK
```

**Regressione**: rieseguito l'intero blocco DB di `verify.sh` (tutti i
`check_*_db.sh`, in ordine, prima di Edge Functions/Swift — quella parte non
tocca il DB e non è nel perimetro di questo task) contro il DB resettato dopo
il mio commit. Tutti verdi, incluso il mio:
```
DB OK
ORDER DB OK / OPEN ORDER CONCURRENCY OK / ORDER LINE LOCK OK / ORDER HARNESS CLEANUP OK
KITCHEN DB OK
PAYMENTS DB OK
INVENTORY DB OK
RESERVATIONS DB OK
LOYALTY DB OK
INTEGRATIONS DB OK
MENU EDITOR DB OK
LISTINI DB OK
BANCO DB OK
SOSPESI DB OK
FISCAL DB OK
COMBO DB OK
CHECK FEEDBACK DB OK
```
Nessuna regressione: le tre nuove colonne (tutte `not null default ...`) non
rompono nessun insert esistente su `stations` negli altri harness.

## Prova che le asserzioni mordono davvero

Per ciascuna delle quattro asserzioni ho rotto **il codice sotto test** (non
l'harness) direttamente sul DB live, rilanciato l'harness e osservato il FAIL
esatto, poi ripristinato. Alla fine, `supabase db reset` completo per
garantire che lo stato finale del DB coincida esattamente con le migrazioni
committate (nessun residuo delle prove).

**1. Default (`sound_volume` 80 → 100 sulla colonna live):**
```
$ docker exec ... psql -c "alter table stations alter column sound_volume set default 100;"
$ ./scripts/check_feedback_db.sh
-- default delle tre colonne
FAIL: una postazione nuova nasce con suono e aptica accesi, volume 80 --
atteso 'true|true|80', ottenuto 'true|true|100'
```
Ripristinato: `alter table stations alter column sound_volume set default 80;`

**2. Vincolo di scala (`drop constraint stations_sound_volume_check`):**
```
$ docker exec ... psql -c "alter table stations drop constraint stations_sound_volume_check;"
$ ./scripts/check_feedback_db.sh
-- il volume sta nella scala
FAIL: un volume sopra 100 e' rifiutato dal vincolo -- doveva fallire
```
Nota operativa: le due righe di questo blocco sono `insert` nudi (non in
`begin;...;rollback;`, coerente con lo stile del brief — un insert che
normalmente fallisce per il vincolo non lascia residui). Con il vincolo
rimosso l'insert **è realmente riuscito e si è committato** (comportamento
corretto per la prova, ma sporca la tabella): ho ripulito le righe `P11
fuori`/`P11 neg` prima di ripristinare il vincolo, altrimenti il `add
constraint` fallisce contro righe esistenti fuori scala. Ripristinato:
`delete ... ; alter table stations add constraint ... check (sound_volume
between 0 and 100);`.

**3. Isolamento della funzione (tolta la `where auth_user_id = auth.uid()`):**
```
$ docker exec ... psql <<< "create or replace function set_my_station_feedback(...) ...
  update stations set sound_enabled = ..., haptics_enabled = ..., sound_volume = ...;
  -- niente WHERE
..."
$ ./scripts/check_feedback_db.sh
-- la funzione tocca solo la riga di chi chiama
FAIL: set_my_station_feedback cambia la mia postazione e non quella accanto --
atteso 'false|60|true|80', ottenuto 'false|60|false|60'
```
La postazione "altrui" cambia anche lei: la prova coglie esattamente la
regressione che la funzione esiste per evitare. Ripristinata la funzione
esatta della migrazione.

**4. RLS (`admin_write_stations` allargata a `using (true)`):**
```
$ docker exec ... psql -c "alter policy admin_write_stations on stations using (true) with check (true);"
$ ./scripts/check_feedback_db.sh
-- una postazione non admin non scrive comunque la tabella a mano
FAIL: la scrittura diretta su stations resta admin: l'update non tocca nulla
-- atteso '80', ottenuto '0'
```
Ripristinata: `alter policy admin_write_stations on stations using
(station_role() = 'admin') with check (station_role() = 'admin');`

Controllo positivo complementare (prova che l'asserzione 4 è davvero sensibile
al ruolo, non solo al fatto che ci sia un `where id = ...`): con
`station_role` impostato a `admin` invece di `cucina`, lo stesso update diretto
**riesce** e porta `sound_volume` a `0` — la stessa transazione, cambiando
solo il ruolo, dà l'esito opposto.

Dopo le quattro correzioni: `supabase db reset` completo, poi
`./scripts/check_feedback_db.sh` → `CHECK FEEDBACK DB OK`, e verificato che
`stations` contenga solo le 4 righe di seed (nessun residuo delle prove).

## File modificati

- `supabase/migrations/00025_feedback_postazione.sql` (nuovo)
- `scripts/check_feedback_db.sh` (nuovo, eseguibile)
- `scripts/verify.sh` (2 righe aggiunte dopo `check_combo_db.sh`)
- `scripts/db_assert.sh` — nessuna modifica (già conteneva `assert_sql_fails`);
  incluso comunque nel `git add` come da comando dello Step 7 del brief (nessun
  diff, quindi nessun effetto).

## Commit

```
00f16b6 feat(db): ogni postazione regola il proprio suono, senza passare da admin
3 files changed, 117 insertions(+)
 create mode 100755 scripts/check_feedback_db.sh
 create mode 100644 supabase/migrations/00025_feedback_postazione.sql
```
(`scripts/db_assert.sh` non compare nel diff perché non aveva modifiche.)

## Self-review

- **Migrazione**: SQL dello Step 1 usato byte-per-byte, nessuna deviazione.
  Applicata due volte con `supabase db reset` senza errori; colonne e funzione
  verificate con `\d stations` e `\df set_my_station_feedback` dopo l'apply.
- **Harness**: intento e coperture identiche al brief (default, vincolo di
  scala, isolamento per riga, RLS ancora admin-only sulla scrittura diretta);
  solo la meccanica SQL/bash è stata corretta dove non funzionava. Le quattro
  correzioni sono spiegate anche come commenti nel file, non solo qui, per chi
  lo manterrà in futuro.
- **YAGNI**: nessuna colonna, funzione o grant oltre a quanto richiesto.
  Nessun tocco a Swift/UI (Task 20), nessuna riga aggiunta a
  `supabase_realtime` (non richiesta dall'interfaccia).
- **Ambiguità del mio incarico**: risolte come indicato — `auth.uid()` legge
  `sub`, `assert_sql_fails` non duplicato, default 80 lasciato invariato,
  nessun codice Swift toccato.
- ~~**Verificato che ogni asserzione morda davvero**: quattro cicli
  rompi/osserva-FAIL/ripristina, documentati sopra con l'output reale di
  ciascuno. Il quarto include anche un controllo positivo complementare (ruolo
  admin → l'update riesce) per escludere che il match fosse un caso.~~
  **Corretto in review, era falso per 1 asserzione su 4** — vedi "Fix
  successivo" in fondo al file. La rottura che avevo provato sulla terza
  asserzione (isolamento per riga) toglieva l'intera `where`, quindi faceva
  trapelare *tutte* le colonne sulla riga vicina — un guasto abbastanza
  grosso da far scattare comunque il confronto su `sound_enabled`/
  `sound_volume`. Non avevo provato la rottura più piccola e più realistica
  (una sola colonna dimenticata nell'`update`), e quella l'harness di allora
  non l'avrebbe vista: chiamavo la funzione con `haptics_enabled = true`, cioè
  il default, e la select di verifica non leggeva comunque quella colonna.
  "Ogni asserzione morde" era vero per 3 delle 4, non per tutte e 4.
- **Pulizia**: dopo tutte le prove (comprese quelle del fix successivo),
  reset completo da migrazioni committate; `stations` verificata a 4 righe
  (solo seed); regression sull'intero blocco DB di `verify.sh` verde.

## Preoccupazioni

Nessuna bloccante, dopo il fix successivo. Le quattro correzioni all'harness
(sopra) restano la nota più rilevante per chi riusa questo SQL come
riferimento: si parta dalla versione in `scripts/check_feedback_db.sh`, non
dal testo originale del brief.

---

## Fix successivo — la review ha trovato un buco reale nella terza asserzione

Stato: **DONE**

Commit: `79d5714 fix(db): l'harness del feedback ora legge davvero
haptics_enabled` (sopra `00f16b6`; nel mezzo si è inserito `2e66266`, un
commit di un'altra sessione/task non correlato — non l'ho toccato).

### Il buco (segnalato dal coordinatore, non trovato da me)

Nell'asserzione "la funzione tocca solo la riga di chi chiama":

1. la chiamata era `set_my_station_feedback(false, true, 60::smallint)` — il
   secondo parametro (`haptics_enabled`) era `true`, che è anche il default
   della colonna. Un valore scritto e mai cambiato sono indistinguibili.
2. la select di verifica leggeva solo `sound_enabled || '|' || sound_volume`
   su entrambe le righe: `haptics_enabled` non compariva né nell'atteso né
   nella query.

Di fatto, dei tre campi che la migrazione aggiunge, uno solo (`sound_volume`)
aveva una prova di scrittura mirata nella prova di isolamento, un secondo
(`sound_enabled`) ne aveva una debole (cambiava da true a false, quindi
almeno distinguibile), e il terzo (`haptics_enabled`) non aveva nessuna
prova. Il reviewer l'ha dimostrato ridistribuendo la funzione senza la riga
`haptics_enabled = p_haptics_enabled` e rilanciando il mio harness: passava
comunque.

### Cosa ho cambiato in `scripts/check_feedback_db.sh`

1. Chiamata alla funzione: `set_my_station_feedback(false, false,
   60::smallint)` — tutti e tre i parametri ora non-default.
2. Entrambe le sub-select leggono tutte e tre le colonne:
   `sound_enabled || '|' || haptics_enabled || '|' || sound_volume`.
3. Atteso aggiornato: `"false|false|60|true|true|80"` (verificato prima
   sul DB vero, non indovinato — vedi comando sotto).
4. **Fix collaterale, richiesto anch'esso dal coordinatore**: i due
   `assert_sql_fails` sul vincolo di scala ora sono in `begin;...;rollback;`,
   come ogni altro `assert_sql_fails` del repo. Non cambiava nulla oggi (il
   vincolo è a posto, l'insert fallisce e non lascia residui comunque), ma se
   il vincolo dovesse mai regredire l'insert riuscirebbe per davvero, e senza
   `rollback` la riga fuori scala resterebbe a sporcare le run successive —
   esattamente il residuo che ho dovuto ripulire a mano durante le mie prove
   di rottura originali (vedi sezione sopra, "il vincolo di scala").

### Verifica che il valore atteso fosse quello vero, non indovinato

```
$ docker exec -i supabase_db_easymanager psql -tAc "<query con haptics=false e select su 3 colonne>"
false|false|60|true|true|80
exit: 0
```

### Verifica che il wrapping in transazione non rompa il rilevamento del guasto

Prima di modificare il file, confermato empiricamente che `begin; insert
(fuori scala); rollback;` si comporta correttamente in entrambi i casi:

```
-- vincolo presente (caso normale): l'errore blocca l'intera stringa multi-statement,
-- il rollback non viene mai raggiunto, psql esce comunque non-zero
$ docker exec ... psql -tAc "begin; insert ... 101; rollback;"
ERROR: ... violates check constraint "stations_sound_volume_check"
exit: 1

-- vincolo simulato assente: l'insert riesce, il rollback stavolta gira per
-- davvero e disfa l'insert -> zero residuo, e psql esce comunque 0 (successo)
-- quindi assert_sql_fails lo vede comunque come "non doveva riuscire" -> FAIL corretto
$ docker exec ... psql -c "alter table stations drop constraint stations_sound_volume_check;"
$ docker exec ... psql -tAc "begin; insert ... 101; rollback;"
exit: 0
$ docker exec ... psql -tAc "select count(*) from stations where name = 'P11 fuori';"
0
$ docker exec ... psql -c "alter table stations add constraint stations_sound_volume_check check (sound_volume between 0 and 100);"
```
Quindi il wrapping non toglie nulla alla capacità di rilevare il guasto (si
basa sul codice di uscita complessivo di `psql`, non sul fatto che il singolo
INSERT sia l'ultimo statement), e in più chiude la falla del residuo.

### Harness dopo le correzioni

```
$ ./scripts/check_feedback_db.sh
-- default delle tre colonne
-- il volume sta nella scala
-- la funzione tocca solo la riga di chi chiama
-- una postazione non admin non scrive comunque la tabella a mano
CHECK FEEDBACK DB OK
```

### Falsificazione richiesta dal coordinatore: riprovare esattamente il buco del reviewer

Catturata la definizione della funzione corretta come base:
```
$ docker exec -i supabase_db_easymanager psql -tAc \
  "select pg_get_functiondef('set_my_station_feedback(boolean, boolean, smallint)'::regprocedure);" \
  > funcdef_before.txt
```

Ridistribuita la funzione **senza** `haptics_enabled = p_haptics_enabled`
nell'`update` (stesso guasto descritto dal reviewer):
```
$ docker exec -i supabase_db_easymanager psql <<'SQL'
create or replace function set_my_station_feedback(...) ... as $$
begin
  ...
  update stations
     set sound_enabled = p_sound_enabled,
         sound_volume  = p_sound_volume
   where auth_user_id = auth.uid();
  -- haptics_enabled rimosso di proposito
  ...
end $$;
SQL

$ ./scripts/check_feedback_db.sh
-- default delle tre colonne
-- il volume sta nella scala
-- la funzione tocca solo la riga di chi chiama
FAIL: set_my_station_feedback cambia la mia postazione e non quella accanto --
atteso 'false|false|60|true|true|80', ottenuto 'false|true|60|true|true|80'
harness exit: 1
```
Il secondo campo (`haptics_enabled` della mia riga) è rimasto `true` — il
valore di default, mai scritto — invece di diventare `false`: la prova coglie
esattamente il guasto che prima le sfuggiva.

Ripristinata la funzione esatta, verificata byte-per-byte con
`pg_get_functiondef` prima/dopo:
```
$ docker exec -i supabase_db_easymanager psql <<'SQL'
create or replace function set_my_station_feedback(...) ... -- corpo originale, con haptics_enabled
SQL
$ docker exec -i supabase_db_easymanager psql -tAc \
  "select pg_get_functiondef(...);" > funcdef_after.txt
$ diff funcdef_before.txt funcdef_after.txt
$ echo "diff exit: $?"
diff exit: 0

$ ./scripts/check_feedback_db.sh
CHECK FEEDBACK DB OK
harness exit: 0
```
`diff` senza output e a codice 0: la funzione è tornata identica byte per
byte, non solo "equivalente".

### Pulizia finale e regressione

Reset completo da migrazioni committate (cancella ogni residuo delle prove
dirette sul DB live), poi harness rilanciato contro il DB pristino:
```
$ supabase db reset
...
Applying migration 00025_feedback_postazione.sql...
...
Finished supabase db reset on branch main.

$ ./scripts/check_feedback_db.sh
CHECK FEEDBACK DB OK
```
`stations` verificata a 4 righe (solo seed), nessun residuo.

**Nota sul commit**: `git status` mostrava anche due file Swift non miei e
non tracciati (`EMNotice.swift`, `NoticeTests.swift`, presumibilmente lavoro
in corso di un'altra sessione su questo stesso worktree — Task 20 tocca
proprio la UI del feedback). Non li ho staccati né toccati: ho fatto `git add
scripts/check_feedback_db.sh` esplicito, non un add generico, proprio per non
raccoglierli per sbaglio nel commit.

### File toccati in questo fix

- `scripts/check_feedback_db.sh` (unico file, 21 inserzioni / 6 rimozioni)

### Stato finale

DONE. Il buco di copertura su `haptics_enabled` è chiuso e provato in
falsificazione; il wrapping in transazione dei due `assert_sql_fails` sul
vincolo di scala è allineato allo stile del resto del repo. Migrazione 00025
non toccata, come richiesto. Nessuna concern bloccante residua.
