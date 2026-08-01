# Autonomia del locale (Piano 9) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Il ristorante può andare in produzione e gestire il proprio menù, i propri prezzi e il proprio coperto senza SQL e senza lo sviluppatore.

**Architecture:** Due correzioni di configurazione che oggi impediscono il go-live (rete locale per le stampanti, endpoint Supabase nelle build reali), poi una migrazione che apre in scrittura ciò che il DB già consente ma l'app non espone, poi l'editor di menù in admin e gli override di riga in presa comanda. Il server resta l'autorità sui prezzi: gli override passano dal trigger esistente, non lo aggirano.

**Tech Stack:** SwiftUI, Swift 6 strict concurrency, Supabase (Postgres + RLS + RPC), Swift Testing, XcodeGen, harness DB in bash+psql.

## Global Constraints

- Swift 6, `SWIFT_APPROACHABLE_CONCURRENCY: YES`, strict concurrency: ogni tipo condiviso è `Sendable`.
- Denaro sempre in **centesimi interi** (`Int`), mai `Double`. Vedi `EMHardwareKit/Money.swift`.
- I feature package **non si importano tra loro**: comunicano solo attraverso i dati di `EMCore`. L'app è l'unico compositore (spec §4).
- Testi UI in italiano nei catalogo `.xcstrings`; i test verificano le frasi italiane, lo scheme fissa `language: it`.
- Migrazioni numerate progressive in `supabase/migrations/`, mai modificare una migrazione già applicata.
- Ogni migrazione con logica ha un harness `scripts/check_*_db.sh` agganciato a `scripts/verify.sh` sotto `EM_IT=1`.
- Commit frequenti, messaggio in italiano, formato `tipo(ambito): descrizione`.

**Contraddizione nota da risolvere prima del Task 1:** la spec §2 dice iOS 17+, `project.yml` dice `deploymentTarget: "27.0"`. Il piano non la risolve — chiedere al titolare quali iPad sono in sala e allineare i due documenti. Nessun task qui dipende dalla risposta.

---

### Task 1: La stampa LAN deve funzionare su dispositivo reale

Oggi `EMEpsonEPOS` fa POST HTTP a `http://<ip>/cgi-bin/epos/service.cgi`. Su simulatore passa. Su dispositivo **no**: App Transport Security blocca il cleartext verso IP, e da iOS 14 il primo accesso alla rete locale richiede il permesso utente, che senza `NSLocalNetworkUsageDescription` non viene mai chiesto. L'errore che arriva a schermo è "connessione fallita", quindi si perde tempo a cercarlo nella rete del locale.

**Files:**
- Modify: `project.yml:73-80` (blocco `info.properties` del target `EasyManager`)
- Test: `AppTests/InfoPlistTests.swift` (create)

**Interfaces:**
- Consumes: niente.
- Produces: niente per il codice; le chiavi Info.plist `NSAppTransportSecurity`, `NSLocalNetworkUsageDescription`, `NSBonjourServices` diventano disponibili a runtime via `Bundle.main.object(forInfoDictionaryKey:)`.

- [ ] **Step 1: Write the failing test**

```swift
// AppTests/InfoPlistTests.swift
import Testing
import Foundation
@testable import EasyManager

@Suite("Info.plist")
struct InfoPlistTests {
    @Test("ATS consente la rete locale, altrimenti le stampanti LAN non rispondono")
    func allowsLocalNetworking() {
        let ats = Bundle.main.object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Any]
        #expect(ats?["NSAllowsLocalNetworking"] as? Bool == true)
    }

    @Test("La descrizione d'uso della rete locale c'è e non è vuota")
    func hasLocalNetworkUsageDescription() {
        let text = Bundle.main.object(forInfoDictionaryKey: "NSLocalNetworkUsageDescription") as? String
        #expect(text?.isEmpty == false)
    }

    @Test("Bonjour dichiara i servizi di stampa, altrimenti la discovery non vede nulla")
    func declaresBonjourServices() {
        let services = Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") as? [String]
        #expect(services?.contains("_printer._tcp") == true)
        #expect(services?.contains("_ipp._tcp") == true)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodegen generate && xcodebuild test -project EasyManager.xcodeproj -scheme EasyManager -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:EasyManagerTests/InfoPlistTests`
Expected: FAIL — tutti e tre gli `#expect` falliscono, le chiavi non esistono.

- [ ] **Step 3: Add the keys**

In `project.yml`, dentro `targets.EasyManager.info.properties`, dopo `NSCameraUsageDescription`:

```yaml
        NSLocalNetworkUsageDescription: L'app parla in rete locale con le stampanti di comanda, il registratore di cassa e il POS del locale.
        NSBonjourServices:
          - _printer._tcp
          - _ipp._tcp
          - _pdl-datastream._tcp
        NSAppTransportSecurity:
          NSAllowsLocalNetworking: true
```

`NSAllowsLocalNetworking` esenta dal blocco cleartext gli indirizzi privati (10.x, 172.16-31.x, 192.168.x, 169.254.x e gli equivalenti IPv6) e i nomi `.local`, senza aprire l'app al traffico HTTP verso Internet — che resta bloccato, come deve essere.

- [ ] **Step 4: Run test to verify it passes**

Run: `xcodegen generate && xcodebuild test -project EasyManager.xcodeproj -scheme EasyManager -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:EasyManagerTests/InfoPlistTests`
Expected: PASS, 3 test.

- [ ] **Step 5: Commit**

```bash
git add project.yml AppTests/InfoPlistTests.swift
git commit -m "fix(app): la rete locale e' dichiarata, cosi' le stampanti rispondono anche su dispositivo"
```

---

### Task 2: L'endpoint Supabase deve sopravvivere a TestFlight

`SupabaseConfig.makeClient()` legge `EM_SUPABASE_URL` da `ProcessInfo.processInfo.environment`. Le variabili d'ambiente di uno scheme Xcode **esistono solo quando l'app la lancia Xcode**: in una build TestFlight l'ambiente è vuoto e il fallback porta l'app di produzione a `http://127.0.0.1:54321`. La postazione parte, non trova nulla, e finisce nella schermata di setup.

La correzione: la configurazione entra nell'Info.plist dalle build settings (che sono compilate dentro il binario), e l'ambiente resta come override per i test.

**Files:**
- Modify: `Packages/EMCore/Sources/EMCore/SupabaseConfig.swift:13-20`
- Modify: `project.yml:73-80` (info.properties) e `project.yml:82-88` (settings.base)
- Test: `Packages/EMCore/Tests/EMCoreTests/SupabaseConfigTests.swift` (create)

**Interfaces:**
- Consumes: niente.
- Produces: `SupabaseConfig.endpoint(environment:bundleValues:) -> (url: URL, key: String)` — funzione pura, usata da `makeClient()` e dai test.

- [ ] **Step 1: Write the failing test**

```swift
// Packages/EMCore/Tests/EMCoreTests/SupabaseConfigTests.swift
import Testing
import Foundation
@testable import EMCore

@Suite("SupabaseConfig")
struct SupabaseConfigTests {
    @Test("Senza ambiente usa i valori compilati nel bundle: e' il caso TestFlight")
    func bundleWins() {
        let (url, key) = SupabaseConfig.endpoint(
            environment: [:],
            bundleValues: ["EMSupabaseURL": "https://abc.supabase.co", "EMSupabaseAnonKey": "chiave-prod"]
        )
        #expect(url.absoluteString == "https://abc.supabase.co")
        #expect(key == "chiave-prod")
    }

    @Test("L'ambiente vince sul bundle: serve ai test d'integrazione")
    func environmentOverridesBundle() {
        let (url, key) = SupabaseConfig.endpoint(
            environment: ["EM_SUPABASE_URL": "http://127.0.0.1:54321", "EM_SUPABASE_ANON_KEY": "chiave-locale"],
            bundleValues: ["EMSupabaseURL": "https://abc.supabase.co", "EMSupabaseAnonKey": "chiave-prod"]
        )
        #expect(url.absoluteString == "http://127.0.0.1:54321")
        #expect(key == "chiave-locale")
    }

    @Test("Un placeholder non sostituito vale come assente, non come URL valido")
    func placeholderIsIgnored() {
        let (url, _) = SupabaseConfig.endpoint(
            environment: [:],
            bundleValues: ["EMSupabaseURL": "$(EM_SUPABASE_URL)", "EMSupabaseAnonKey": ""]
        )
        #expect(url.absoluteString == "http://127.0.0.1:54321")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd Packages/EMCore && swift test --filter SupabaseConfig`
Expected: FAIL con errore di compilazione — `endpoint(environment:bundleValues:)` non esiste.

- [ ] **Step 3: Implement**

In `Packages/EMCore/Sources/EMCore/SupabaseConfig.swift`, sostituire le prime righe di `makeClient()` e aggiungere la funzione pura:

```swift
    /// Risolve endpoint e chiave: prima l'ambiente (test d'integrazione e
    /// sviluppo da Xcode), poi i valori compilati nel bundle (build reali),
    /// poi il Supabase locale.
    ///
    /// Un valore che è ancora un placeholder `$(...)` o è vuoto conta come
    /// assente: senza questo, una build con la variabile non impostata
    /// partirebbe con un URL letteralmente `$(EM_SUPABASE_URL)`.
    static func endpoint(
        environment: [String: String],
        bundleValues: [String: String]
    ) -> (url: URL, key: String) {
        func value(_ envKey: String, _ bundleKey: String) -> String? {
            for candidate in [environment[envKey], bundleValues[bundleKey]] {
                guard let candidate, !candidate.isEmpty, !candidate.hasPrefix("$(") else { continue }
                return candidate
            }
            return nil
        }
        let raw = value("EM_SUPABASE_URL", "EMSupabaseURL") ?? "http://127.0.0.1:54321"
        let key = value("EM_SUPABASE_ANON_KEY", "EMSupabaseAnonKey") ?? localAnonKey
        return (URL(string: raw) ?? URL(string: "http://127.0.0.1:54321")!, key)
    }

    public static func makeClient() -> SupabaseClient {
        let env = ProcessInfo.processInfo.environment
        let bundle = Bundle.main.infoDictionary?.compactMapValues { $0 as? String } ?? [:]
        let (url, key) = endpoint(environment: env, bundleValues: bundle)
        // …il resto del corpo resta invariato: `sandboxed`, le due `SupabaseClient(...)`.
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd Packages/EMCore && swift test --filter SupabaseConfig`
Expected: PASS, 3 test.

- [ ] **Step 5: Wire the build settings**

In `project.yml`, dentro `targets.EasyManager.info.properties`:

```yaml
        EMSupabaseURL: $(EM_SUPABASE_URL)
        EMSupabaseAnonKey: $(EM_SUPABASE_ANON_KEY)
```

e dentro `targets.EasyManager.settings.base`, i valori di default per lo sviluppo locale:

```yaml
        EM_SUPABASE_URL: http://127.0.0.1:54321
        EM_SUPABASE_ANON_KEY: ""
```

Per la build di produzione i due valori si sovrascrivono da riga di comando
(`xcodebuild EM_SUPABASE_URL=https://…`) o in un `.xcconfig` non versionato. **Non
committare la chiave di produzione**: è anon, quindi pubblica per definizione, ma
versionarla rende impossibile ruotarla senza toccare la storia del repo.

- [ ] **Step 6: Verify the app still builds and boots against local Supabase**

Run: `xcodegen generate && xcodebuild -project EasyManager.xcodeproj -scheme EasyManager -destination 'generic/platform=iOS Simulator' build | tail -3`
Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 7: Commit**

```bash
git add project.yml Packages/EMCore/Sources/EMCore/SupabaseConfig.swift Packages/EMCore/Tests/EMCoreTests/SupabaseConfigTests.swift
git commit -m "fix(core): l'endpoint Supabase e' compilato nel bundle, cosi' TestFlight non punta a localhost"
```

---

### Task 3: Migrazione — allergeni chiusi, esaurito che si ripristina, coperto per sala, override di riga

Quattro cambi di schema che stanno insieme perché sono tutti "il DB permette già la scrittura, l'app non la espone" — e perché condividono un solo harness.

1. **Allergeni**: oggi `text[]` libero. "glutine", "Glutine" e "glutine?" sono tre allergeni diversi. Diventa un insieme chiuso di 14 codici (Reg. UE 1169/2011, Allegato II).
2. **Esaurito**: oggi `sold_out boolean` che resta vero per sempre. Diventa esaurito *di giornata*: si aggiunge `sold_out_at` e una funzione `is_sold_out()` che è la sola regola, usata dai tre consumatori esistenti.
3. **Coperto**: `rooms.cover_charge_cents`, congelato sull'ordine all'apertura.
4. **Override di riga**: due colonne nullable su `order_lines`, lette dal trigger `snapshot_order_line` che resta l'autorità sul prezzo; l'override di prezzo richiede il permesso `prezzo_libero` sullo staff.

**Files:**
- Create: `supabase/migrations/00014_menu_editor.sql`
- Create: `scripts/check_menu_editor_db.sh`
- Modify: `scripts/verify.sh:33` (aggiungere l'harness dopo quello integrations)

**Interfaces:**
- Produces (SQL):
  - `is_sold_out(p_item menu_items) returns boolean`
  - `set_sold_out(p_item_id uuid, p_flag boolean)` — invariata nella firma, ora timbra `sold_out_at`
  - `rooms.cover_charge_cents int not null default 0`
  - `orders.cover_charge_cents int not null default 0`
  - `order_lines.name_override text`, `order_lines.price_override_cents int`
  - `submit_order(uuid, uuid, int, uuid, jsonb)` — firma invariata, accetta in `p_lines` anche `name_override` e `price_override_cents`
- Consumed by: Task 4 (modelli EMCore), Task 5 (editor), Task 6 (override), Task 7 (coperto).

- [ ] **Step 1: Write the failing harness**

```bash
# scripts/check_menu_editor_db.sh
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
assert_sql_fails() {
  local label="$1" sql="$2"
  if db_query "$sql" >/dev/null 2>&1; then echo "FAIL: $label -- doveva fallire" >&2; exit 1; fi
}

# 1. Allergeni: insieme chiuso.
assert_sql_fails "un allergene fuori elenco viene rifiutato" "
begin;
update menu_items set allergens = array['pinolo'] where name = 'Margherita';
rollback;"
assert_sql_succeeds "i 14 allergeni di legge sono accettati" "
begin;
update menu_items set allergens = array['glutine','latte'] where name = 'Margherita';
rollback;"

# 2. Esaurito di giornata.
assert t "un piatto segnato esaurito oggi risulta esaurito" "
begin;
select set_sold_out(id, true) from menu_items where name = 'Margherita';
select is_sold_out(m.*) from menu_items m where m.name = 'Margherita';
rollback;"
assert f "un esaurito di ieri non blocca piu' la vendita di oggi" "
begin;
update menu_items set sold_out = true, sold_out_at = now() - interval '1 day'
  where name = 'Margherita';
select is_sold_out(m.*) from menu_items m where m.name = 'Margherita';
rollback;"

# 3. Coperto per sala, congelato sull'ordine.
assert 250 "l'ordine congela il coperto della sala all'apertura" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"sala\"}}', true);
set local role authenticated;
update rooms set cover_charge_cents = 250;
select cover_charge_cents from orders where id = (
  select open_order(
    (select id from tables limit 1), 2,
    (select id from staff where name = 'Mario')));
rollback;"

# 4. Override di riga.
assert_sql_succeeds "con permesso prezzo_libero l'override passa e vince sul listino" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"sala\"}}', true);
set local role authenticated;
do \$\$
declare v_staff uuid; v_item uuid; v_name text; v_price int;
begin
  select id into v_staff from staff where name = 'Mario';
  update staff set permissions = array['prezzo_libero'] where id = v_staff;
  select id into v_item from menu_items where name = 'Margherita';
  perform submit_order(gen_random_uuid(), (select id from tables limit 1), 2, v_staff,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', v_item, 'quantity', 1,
      'name_override', 'Margherita senza mozzarella',
      'price_override_cents', 500)));
  select item_name, unit_price_cents into v_name, v_price
    from order_lines where menu_item_id = v_item order by created_at desc limit 1;
  if v_name <> 'Margherita senza mozzarella' then raise exception 'nome non sovrascritto'; end if;
  if v_price <> 500 then raise exception 'prezzo non sovrascritto: %', v_price; end if;
end
\$\$;
rollback;"
assert_sql_fails "senza permesso l'override di prezzo viene rifiutato" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"sala\"}}', true);
set local role authenticated;
do \$\$
declare v_staff uuid;
begin
  select id into v_staff from staff where name = 'Mario';
  update staff set permissions = array[]::text[] where id = v_staff;
  perform submit_order(gen_random_uuid(), (select id from tables limit 1), 2, v_staff,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1, 'price_override_cents', 500)));
end
\$\$;
rollback;"
assert_sql_succeeds "il nome si sovrascrive anche senza permesso: non tocca il denaro" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"sala\"}}', true);
set local role authenticated;
do \$\$
declare v_staff uuid;
begin
  select id into v_staff from staff where name = 'Mario';
  update staff set permissions = array[]::text[] where id = v_staff;
  perform submit_order(gen_random_uuid(), (select id from tables limit 1), 2, v_staff,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1, 'name_override', 'Margherita ben cotta')));
end
\$\$;
rollback;"

echo "MENU EDITOR DB OK"
```

- [ ] **Step 2: Run it to verify it fails**

Run: `chmod +x scripts/check_menu_editor_db.sh && ./scripts/check_menu_editor_db.sh`
Expected: FAIL alla prima asserzione — `update … allergens = array['pinolo']` riesce, perché il vincolo non esiste ancora.

- [ ] **Step 3: Write the migration**

```sql
-- supabase/migrations/00014_menu_editor.sql
-- Apre in scrittura ciò che il DB già consentiva ma l'app non esponeva:
-- allergeni normalizzati, esaurito che si ripristina da solo, coperto per sala,
-- override di riga. Il server resta l'autorità sul prezzo.

-- 1. ALLERGENI ------------------------------------------------------------
-- I 14 allergeni dell'Allegato II del Reg. UE 1169/2011. Prima di vincolare
-- si normalizza quel che c'è: minuscolo, senza spazi, e i sinonimi più comuni.
update menu_items set allergens = (
  select coalesce(array_agg(distinct mapped), '{}')
  from unnest(allergens) raw
  cross join lateral (
    select case lower(btrim(raw))
      when 'frutta secca' then 'frutta_a_guscio'
      when 'frutta a guscio' then 'frutta_a_guscio'
      when 'solfiti' then 'solfiti'
      when 'anidride solforosa' then 'solfiti'
      else regexp_replace(lower(btrim(raw)), '\s+', '_', 'g')
    end as mapped
  ) m
  where lower(btrim(raw)) <> ''
);

-- Quello che non rientra nell'elenco si perde: è testo libero scritto a mano,
-- non un dato su cui si possa fare una migrazione fedele. Lo si archivia
-- perché il titolare possa ricontrollare i piatti toccati.
create table menu_allergen_migration_log (
  menu_item_id uuid references menu_items (id) on delete cascade,
  dropped text not null
);
insert into menu_allergen_migration_log (menu_item_id, dropped)
select id, unnest(allergens) from menu_items
where exists (
  select 1 from unnest(allergens) a
  where a not in ('glutine','crostacei','uova','pesce','arachidi','soia','latte',
                  'frutta_a_guscio','sedano','senape','sesamo','solfiti','lupini','molluschi')
);
update menu_items set allergens = array(
  select a from unnest(allergens) a
  where a in ('glutine','crostacei','uova','pesce','arachidi','soia','latte',
              'frutta_a_guscio','sedano','senape','sesamo','solfiti','lupini','molluschi')
);

alter table menu_items add constraint menu_items_allergens_known check (
  allergens <@ array['glutine','crostacei','uova','pesce','arachidi','soia','latte',
                     'frutta_a_guscio','sedano','senape','sesamo','solfiti','lupini','molluschi']
);

-- 2. ESAURITO DI GIORNATA -------------------------------------------------
-- Un piatto finito stasera dev'essere di nuovo in menù domattina, senza che
-- nessuno si ricordi di riattivarlo. Nessun job: si guarda la data del timbro.
alter table menu_items add column sold_out_at timestamptz;
update menu_items set sold_out_at = now() where sold_out;

create or replace function is_sold_out(p_item menu_items)
returns boolean language sql stable
set search_path = public, pg_temp as $$
  select p_item.sold_out
     and (p_item.sold_out_at at time zone 'Europe/Rome')::date
       = (now() at time zone 'Europe/Rome')::date;
$$;
grant execute on function is_sold_out(menu_items) to authenticated, service_role;

create or replace function set_sold_out(p_item_id uuid, p_flag boolean)
returns void language sql security definer
set search_path = public, pg_temp as $$
  update menu_items
     set sold_out = p_flag,
         sold_out_at = case when p_flag then now() else null end
   where id = p_item_id;
$$;
revoke execute on function set_sold_out from anon, public;
grant execute on function set_sold_out to authenticated, service_role;

-- 3. COPERTO PER SALA -----------------------------------------------------
alter table rooms add column cover_charge_cents int not null default 0
  check (cover_charge_cents >= 0);
alter table orders add column cover_charge_cents int not null default 0
  check (cover_charge_cents >= 0);
grant update (cover_charge_cents) on rooms to authenticated;

-- 4. OVERRIDE DI RIGA -----------------------------------------------------
alter table order_lines add column name_override text
  check (name_override is null or btrim(name_override) <> '');
alter table order_lines add column price_override_cents int
  check (price_override_cents is null or price_override_cents >= 0);
```

- [ ] **Step 4: Extend the existing triggers and RPC**

Nella stessa migrazione, in coda. Le tre funzioni si ridefiniscono per intero perché `create or replace` non ammette patch parziali; il corpo è quello di `00003_orders.sql` con le sole righe indicate cambiate.

```sql
-- `snapshot_order_line` resta l'unico posto che decide nome e prezzo di una
-- riga. L'override non lo aggira: lo attraversa.
-- Corpo identico a 00003_orders.sql:150-200, con queste tre righe finali:
--   new.item_name := coalesce(new.name_override, menu_row.name);
--   new.unit_price_cents := coalesce(new.price_override_cents, final_price::int);
--   new.department := menu_row.department;
-- e il controllo esaurito alla riga 154 che diventa:
--   if is_sold_out(menu_row) then

-- `prevent_order_line_snapshot_change` congela anche gli override: una riga
-- inviata non cambia più prezzo, altrimenti l'override diventa una porta per
-- riscrivere il conto dopo che il piatto è uscito.
-- Corpo identico a 00003_orders.sql:207-218, con la condizione estesa:
--   or old.name_override is distinct from new.name_override
--   or old.price_override_cents is distinct from new.price_override_cents

-- `submit_order`: whitelist estesa, permesso richiesto per il solo prezzo.
-- Corpo identico a 00003_orders.sql:225-330, con due modifiche:
-- (a) la whitelist dei campi riga (riga 288) diventa:
--       where key not in ('menu_item_id','quantity','variants','note','course',
--                         'name_override','price_override_cents')
-- (b) subito dopo il ciclo di validazione, prima di `open_order`:
--       if exists (select 1 from jsonb_array_elements(p_lines) l
--                  where l.value ? 'price_override_cents')
--          and not exists (select 1 from staff
--                          where id = p_waiter_id
--                            and 'prezzo_libero' = any(permissions)) then
--         raise exception 'permesso mancante per il prezzo libero' using errcode = '42501';
--       end if;
-- (c) l'insert (riga 311) aggiunge le due colonne:
--       insert into order_lines (submission_id, order_id, menu_item_id, quantity,
--         variants, note, course, name_override, price_override_cents)
--       values (…, input_line->>'name_override',
--               (input_line->>'price_override_cents')::int);

-- `open_order` congela il coperto della sala del tavolo.
-- Corpo identico a 00003_orders.sql, con l'insert su `orders` che valorizza:
--   cover_charge_cents := (select r.cover_charge_cents from tables t
--                          join rooms r on r.id = t.room_id where t.id = p_table_id)
```

> **Nota per chi esegue:** i quattro blocchi sopra sono descritti come diff perché i corpi originali sono lunghi e vivono in `supabase/migrations/00003_orders.sql`. Aprire quel file, copiare la funzione per intero nella nuova migrazione, applicare la modifica indicata. Non lasciare commenti `--` come codice: il file deve contenere le funzioni complete.

Va aggiornato anche il terzo consumatore di `sold_out`, in `00007_payments.sql:22`:
`if menu_row.sold_out then` → `if is_sold_out(menu_row) then`, ridefinendo quella funzione nella nuova migrazione con lo stesso criterio.

- [ ] **Step 5: Apply and run the harness**

Run: `supabase db reset && ./scripts/check_menu_editor_db.sh`
Expected: `MENU EDITOR DB OK`

- [ ] **Step 6: Run the whole DB suite — le migrazioni precedenti non devono rompersi**

Run: `EM_IT=1 ./scripts/verify.sh`
Expected: `VERIFY OK`. In particolare `ORDERS DB OK`, `PAYMENTS DB OK` e `INVENTORY DB OK` devono restare verdi: toccano `submit_order` e il trigger snapshot.

- [ ] **Step 7: Wire into verify.sh**

In `scripts/verify.sh`, dopo la riga `./scripts/check_integrations_db.sh`:

```bash
  echo "== Menu editor DB harness =="
  ./scripts/check_menu_editor_db.sh
```

- [ ] **Step 8: Commit**

```bash
git add supabase/migrations/00014_menu_editor.sql scripts/check_menu_editor_db.sh scripts/verify.sh
git commit -m "feat(db): allergeni chiusi, esaurito di giornata, coperto per sala, override di riga"
```

---

### Task 4: EMCore — allergeni tipizzati, scrittura del menù, coperto

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/Allergen.swift`
- Modify: `Packages/EMCore/Sources/EMCore/Models.swift:75-110` (`MenuItem`)
- Modify: `Packages/EMCore/Sources/EMCore/OrderModels.swift:4` (`Room`)
- Modify: `Packages/EMCore/Sources/EMCore/MenuRepository.swift`
- Create: `Packages/EMCore/Tests/EMCoreTests/Fixtures.swift`
- Test: `Packages/EMCore/Tests/EMCoreTests/AllergenTests.swift` (create), `Packages/EMCore/Tests/EMCoreTests/MenuWriteTests.swift` (create)

**Nota su `MenuItem.Variant`:** i suoi campi sono `let` (`Models.swift:113-123`).
Non si può quindi legare un `TextField` a `$variant.name`: l'editor del Task 5
ricostruisce la variante nel `set` del `Binding`. Non si cambia `Variant` in
`var` solo per comodità della view — è un valore, e il resto del codice conta
sul fatto che non muti sotto i piedi.

**Interfaces:**
- Consumes: le colonne del Task 3.
- Produces:
  - `public enum Allergen: String, CaseIterable, Codable, Sendable` con `label: String`
  - `MenuItem.allergens: [Allergen]`, `MenuItem.soldOutAt: Date?`, `MenuItem.isSoldOut: Bool`
  - `Room.coverChargeCents: Int`
  - `MenuRepository.save(_ item: MenuItemDraft) async throws -> MenuItem`
  - `MenuRepository.delete(itemId: UUID) async throws`
  - `MenuRepository.saveCategory(_:) async throws -> MenuCategory`
  - `MenuRepository.setCoverCharge(roomId: UUID, cents: Int) async throws`

- [ ] **Step 1: Write the fixtures the tests need**

Nessun package ha oggi helper di test condivisi: `.sample` e `signInAdmin` vanno
creati, non riusati.

```swift
// Packages/EMCore/Tests/EMCoreTests/Fixtures.swift
import Foundation
import Supabase
@testable import EMCore

extension MenuItem {
    /// Un piatto di comodo per i test di logica pura.
    static func sample(
        soldOut: Bool = false,
        soldOutAt: Date? = nil,
        priceCents: Int = 1000,
        allergens: [Allergen] = []
    ) -> MenuItem {
        MenuItem(id: UUID(), categoryId: UUID(), name: "Piatto",
                 priceCents: priceCents, vatRate: 0.10, department: "cucina",
                 variants: [], allergens: allergens,
                 soldOut: soldOut, soldOutAt: soldOutAt, sort: 0)
    }
}

extension MenuItemDraft {
    /// Una bozza valida, da sporcare campo per campo nei test.
    static var sample: MenuItemDraft {
        MenuItemDraft(id: nil, categoryId: UUID(), name: "Piatto",
                      priceCents: 1000, vatRate: 0.10, department: "cucina",
                      variants: [], allergens: [], sort: 0)
    }
}

/// Entra come postazione admin sul Supabase locale. Le credenziali sono quelle
/// del seed: i test d'integrazione girano solo con `EM_IT=1` e `supabase start`.
func signInAdmin(_ client: SupabaseClient) async throws {
    try await client.auth.signIn(email: "admin@easymanager.test", password: "easymanager")
}
```

> Verificare le credenziali contro `supabase/seed.sql` prima di eseguire: se il
> seed usa un'altra email, è quella che vale.

- [ ] **Step 2: Write the failing tests**

```swift
// Packages/EMCore/Tests/EMCoreTests/AllergenTests.swift
import Testing
import Foundation
@testable import EMCore

@Suite("Allergen")
struct AllergenTests {
    @Test("Sono esattamente i 14 di legge")
    func fourteen() {
        #expect(Allergen.allCases.count == 14)
    }

    @Test("Il codice sul filo è quello del DB")
    func wireFormat() {
        #expect(Allergen.fruttaAGuscio.rawValue == "frutta_a_guscio")
        #expect(Allergen.solfiti.rawValue == "solfiti")
    }

    @Test("Ogni allergene ha un'etichetta italiana non vuota e diversa dal codice")
    func labels() {
        for a in Allergen.allCases {
            #expect(!a.label.isEmpty)
            #expect(a.label != a.rawValue)
        }
    }

    @Test("Un piatto esaurito ieri è di nuovo disponibile oggi")
    func soldOutExpiresDaily() {
        let ieri = Calendar.current.date(byAdding: .day, value: -1, to: .now)!
        let item = MenuItem.sample(soldOut: true, soldOutAt: ieri)
        #expect(item.isSoldOut == false)
    }

    @Test("Un piatto esaurito poco fa è ancora esaurito")
    func soldOutTodayHolds() {
        let item = MenuItem.sample(soldOut: true, soldOutAt: .now)
        #expect(item.isSoldOut == true)
    }
}
```

```swift
// Packages/EMCore/Tests/EMCoreTests/MenuWriteTests.swift
import Testing
import Foundation
@testable import EMCore

@Suite("MenuRepository — scrittura", .enabled(if: ProcessInfo.processInfo.environment["EM_IT"] == "1"))
struct MenuWriteTests {
    @Test("Crea un piatto, lo rilegge, ne cambia il prezzo, lo cancella")
    func roundTrip() async throws {
        let client = SupabaseConfig.makeClient()
        try await signInAdmin(client)          // helper già usato dagli altri test d'integrazione
        let repo = MenuRepository(client: client)
        let categoria = try await repo.categories().first!

        let creato = try await repo.save(MenuItemDraft(
            id: nil, categoryId: categoria.id, name: "Piatto di prova",
            priceCents: 1234, vatRate: 0.10, department: "cucina",
            variants: [], allergens: [.glutine, .latte], sort: 99))
        #expect(creato.priceCents == 1234)
        #expect(creato.allergens.contains(.glutine))

        let modificato = try await repo.save(MenuItemDraft(from: creato, priceCents: 1500))
        #expect(modificato.id == creato.id)
        #expect(modificato.priceCents == 1500)

        try await repo.delete(itemId: creato.id)
        let rimasti = try await repo.items().filter { $0.id == creato.id }
        #expect(rimasti.isEmpty)
    }
}
```

- [ ] **Step 3: Run to verify they fail**

Run: `cd Packages/EMCore && swift test --filter Allergen`
Expected: FAIL, errore di compilazione — `Allergen` non esiste.

- [ ] **Step 4: Implement `Allergen`**

```swift
// Packages/EMCore/Sources/EMCore/Allergen.swift
import Foundation

/// I 14 allergeni a dichiarazione obbligatoria (Reg. UE 1169/2011, Allegato II).
///
/// È un insieme chiuso di proposito: l'elenco è di legge, non una preferenza
/// del locale, e con il testo libero "glutine" e "Glutine" diventavano due
/// allergeni diversi. Il `rawValue` è il codice scritto su Postgres.
public enum Allergen: String, CaseIterable, Codable, Sendable, Identifiable {
    case glutine, crostacei, uova, pesce, arachidi, soia, latte
    case fruttaAGuscio = "frutta_a_guscio"
    case sedano, senape, sesamo, solfiti, lupini, molluschi

    public var id: Self { self }

    /// L'etichetta da mostrare in sala e in cucina.
    public var label: String {
        switch self {
        case .glutine: String(localized: "Glutine", bundle: .module)
        case .crostacei: String(localized: "Crostacei", bundle: .module)
        case .uova: String(localized: "Uova", bundle: .module)
        case .pesce: String(localized: "Pesce", bundle: .module)
        case .arachidi: String(localized: "Arachidi", bundle: .module)
        case .soia: String(localized: "Soia", bundle: .module)
        case .latte: String(localized: "Latte", bundle: .module)
        case .fruttaAGuscio: String(localized: "Frutta a guscio", bundle: .module)
        case .sedano: String(localized: "Sedano", bundle: .module)
        case .senape: String(localized: "Senape", bundle: .module)
        case .sesamo: String(localized: "Sesamo", bundle: .module)
        case .solfiti: String(localized: "Solfiti", bundle: .module)
        case .lupini: String(localized: "Lupini", bundle: .module)
        case .molluschi: String(localized: "Molluschi", bundle: .module)
        }
    }

    /// Il simbolo SF usato dai badge in comanda e sul ticket di cucina.
    public var symbol: String {
        switch self {
        case .glutine: "laurel.leading"
        case .crostacei, .molluschi, .pesce: "fish"
        case .uova: "oval"
        case .arachidi, .fruttaAGuscio: "circle.hexagongrid"
        case .soia, .lupini, .sedano, .senape, .sesamo: "leaf"
        case .latte: "drop"
        case .solfiti: "flask"
        }
    }
}
```

- [ ] **Step 5: Update `MenuItem` and `Room`**

In `Models.swift`, `MenuItem`: `allergens` diventa `[Allergen]`, si aggiunge `soldOutAt` e la regola di giornata — **la stessa** di `is_sold_out()` lato SQL.

```swift
    /// Gli allergeni dichiarati, dall'elenco di legge.
    public let allergens: [Allergen]
    /// Quando il piatto è stato segnato esaurito; `nil` se disponibile.
    public let soldOutAt: Date?

    /// `true` se il piatto è esaurito **oggi**.
    ///
    /// L'esaurito è di giornata: un piatto finito stasera torna in menù
    /// domattina da solo. Stessa regola di `is_sold_out()` su Postgres — se
    /// cambia una, va cambiata l'altra.
    public var isSoldOut: Bool {
        guard soldOut, let soldOutAt else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
        return calendar.isDateInToday(soldOutAt)
    }
```

In `Room`: `public let coverChargeCents: Int`, con `CodingKeys` su `cover_charge_cents`.

- [ ] **Step 6: Implement the write side of `MenuRepository`**

```swift
/// I dati di un piatto in fase di modifica: `id` nullo significa "nuovo".
public struct MenuItemDraft: Codable, Sendable {
    public var id: UUID?
    public var categoryId: UUID
    public var name: String
    public var priceCents: Int
    public var vatRate: Double
    public var department: String
    public var variants: [MenuItem.Variant]
    public var allergens: [Allergen]
    public var sort: Int

    public init(id: UUID?, categoryId: UUID, name: String, priceCents: Int,
                vatRate: Double, department: String, variants: [MenuItem.Variant],
                allergens: [Allergen], sort: Int) { … }

    /// Copia un piatto esistente cambiando solo ciò che serve.
    public init(from item: MenuItem, priceCents: Int? = nil, name: String? = nil) { … }
}

extension MenuRepository {
    /// Crea o aggiorna un piatto. Scrive direttamente su `menu_items`: la
    /// policy `admin_write_items` c'è già dal 00001, serviva solo chi la usasse.
    /// - Returns: Il piatto come l'ha salvato il server.
    /// - Throws: Un errore di rete, o `42501` se la postazione non è admin.
    public func save(_ draft: MenuItemDraft) async throws -> MenuItem {
        if let id = draft.id {
            return try await client.from("menu_items").update(draft)
                .eq("id", value: id).select().single().execute().value
        }
        return try await client.from("menu_items").insert(draft)
            .select().single().execute().value
    }

    /// Cancella un piatto. Fallisce se ci sono righe d'ordine che lo citano —
    /// ed è giusto così: lo storico non si riscrive. In quel caso si segna
    /// esaurito e si toglie dalla categoria.
    public func delete(itemId: UUID) async throws {
        _ = try await client.from("menu_items").delete().eq("id", value: itemId).execute()
    }

    /// Imposta il coperto di una sala, in centesimi.
    public func setCoverCharge(roomId: UUID, cents: Int) async throws {
        struct P: Encodable { let cover_charge_cents: Int }
        _ = try await client.from("rooms").update(P(cover_charge_cents: cents))
            .eq("id", value: roomId).execute()
    }
}
```

- [ ] **Step 7: Run the tests**

Run: `cd Packages/EMCore && swift test --filter Allergen` → PASS (5 test).
Run: `cd Packages/EMCore && EM_IT=1 swift test --filter MenuWrite` → PASS (1 test).

- [ ] **Step 8: Commit**

```bash
git add Packages/EMCore/Sources/EMCore/Allergen.swift Packages/EMCore/Sources/EMCore/Models.swift Packages/EMCore/Sources/EMCore/MenuRepository.swift Packages/EMCore/Tests/EMCoreTests/AllergenTests.swift Packages/EMCore/Tests/EMCoreTests/MenuWriteTests.swift
git commit -m "feat(core): allergeni tipizzati, esaurito di giornata e scrittura del menu"
```

---

### Task 5: L'editor di menù in admin

`MenuListView` si dichiara in sola lettura nel proprio commento (`App/Sections/MenuListView.swift:5-8`). Oggi cambiare un prezzo si fa in SQL. È la ragione per cui il locale non è autonomo.

**Files:**
- Create: `App/Sections/MenuEditorView.swift`
- Modify: `App/Sections/MenuListView.swift` (aggiungere la navigazione all'editor e il toggle esaurito)
- Modify: `App/Localizable.xcstrings`
- Test: `AppTests/MenuEditorTests.swift` (create)

**Interfaces:**
- Consumes: `MenuItemDraft`, `MenuRepository.save/delete`, `Allergen` (Task 4).
- Produces: `MenuEditorView(client:item:categories:onSaved:)`.

- [ ] **Step 1: Write the failing test — la logica di validazione, non la view**

```swift
// AppTests/MenuEditorTests.swift
import Testing
import Foundation
import EMCore
@testable import EasyManager

@Suite("Editor menù")
struct MenuEditorTests {
    @Test("Un piatto senza nome non è salvabile")
    func rejectsEmptyName() {
        var draft = MenuItemDraft.sample
        draft.name = "   "
        #expect(MenuEditorView.validate(draft) == .nomeMancante)
    }

    @Test("Un prezzo negativo non è salvabile")
    func rejectsNegativePrice() {
        var draft = MenuItemDraft.sample
        draft.priceCents = -1
        #expect(MenuEditorView.validate(draft) == .prezzoNonValido)
    }

    @Test("Una variante che porta il prezzo sotto zero non è salvabile")
    func rejectsVariantBelowZero() {
        var draft = MenuItemDraft.sample
        draft.priceCents = 100
        draft.variants = [.init(name: "Sconto", priceDeltaCents: -200)]
        #expect(MenuEditorView.validate(draft) == .variantePortaSottoZero)
    }

    @Test("Un piatto completo passa")
    func acceptsValid() {
        #expect(MenuEditorView.validate(.sample) == nil)
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `xcodebuild test -project EasyManager.xcodeproj -scheme EasyManager -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:EasyManagerTests/MenuEditorTests`
Expected: FAIL, compilazione — `MenuEditorView` non esiste.

- [ ] **Step 3: Implement the editor**

```swift
// App/Sections/MenuEditorView.swift
import SwiftUI
import EMCore

/// La scheda di un piatto: nome, prezzo, IVA, reparto, varianti, allergeni.
///
/// Scrive su `menu_items` con la policy admin che esiste dal primo giorno.
/// La validazione è una funzione statica pura, così è testabile senza montare
/// la view.
struct MenuEditorView: View {
    /// Perché un piatto non è salvabile.
    enum Problema: Equatable { case nomeMancante, prezzoNonValido, variantePortaSottoZero }

    /// Controlla un piatto prima del salvataggio.
    /// - Returns: Il ``Problema`` trovato, o `nil` se il piatto è valido.
    static func validate(_ draft: MenuItemDraft) -> Problema? {
        if draft.name.trimmingCharacters(in: .whitespaces).isEmpty { return .nomeMancante }
        if draft.priceCents < 0 { return .prezzoNonValido }
        if draft.variants.contains(where: { draft.priceCents + $0.priceDeltaCents < 0 }) {
            return .variantePortaSottoZero
        }
        return nil
    }

    let client: SupabaseClient
    let categories: [MenuCategory]
    let onSaved: () -> Void
    @State private var draft: MenuItemDraft
    @State private var problema: Problema?
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section("Piatto") {
                TextField("Nome", text: $draft.name)
                LabeledContent("Prezzo") {
                    TextField("0,00", value: $draft.priceCents, format: .number)
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                Picker("IVA", selection: $draft.vatRate) {
                    Text("4%").tag(0.04); Text("10%").tag(0.10); Text("22%").tag(0.22)
                }
                Picker("Categoria", selection: $draft.categoryId) {
                    ForEach(categories) { Text($0.name).tag($0.id) }
                }
                TextField("Reparto", text: $draft.department)
            }
            Section("Varianti") {
                // `MenuItem.Variant` ha campi `let` (Models.swift:113-123): il
                // binding ricostruisce il valore invece di mutarlo sul posto.
                ForEach(draft.variants.indices, id: \.self) { i in
                    HStack {
                        TextField("Nome", text: Binding(
                            get: { draft.variants[i].name },
                            set: { draft.variants[i] = .init(
                                name: $0, priceDeltaCents: draft.variants[i].priceDeltaCents) }))
                        TextField("+/- cent", value: Binding(
                            get: { draft.variants[i].priceDeltaCents },
                            set: { draft.variants[i] = .init(
                                name: draft.variants[i].name, priceDeltaCents: $0) }),
                            format: .number)
                            .keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                    }
                }
                .onDelete { draft.variants.remove(atOffsets: $0) }
                Button("Aggiungi variante") {
                    draft.variants.append(.init(name: "", priceDeltaCents: 0))
                }
            }
            Section("Allergeni") {
                ForEach(Allergen.allCases) { allergene in
                    Toggle(allergene.label, isOn: Binding(
                        get: { draft.allergens.contains(allergene) },
                        set: { on in
                            if on { draft.allergens.append(allergene) }
                            else { draft.allergens.removeAll { $0 == allergene } }
                        }))
                }
            }
            if let problema {
                Section {
                    Text(messaggio(problema)).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(draft.id == nil ? "Nuovo piatto" : draft.name)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Salva") { Task { await salva() } }.disabled(saving)
            }
        }
    }

    private func salva() async {
        problema = Self.validate(draft)
        guard problema == nil else { return }
        saving = true
        defer { saving = false }
        do {
            _ = try await MenuRepository(client: client).save(draft)
            onSaved()
            dismiss()
        } catch {
            problema = .prezzoNonValido   // il server ha rifiutato: si resta nella scheda
        }
    }

    private func messaggio(_ p: Problema) -> String {
        switch p {
        case .nomeMancante: "Il piatto deve avere un nome."
        case .prezzoNonValido: "Prezzo non valido."
        case .variantePortaSottoZero: "Una variante porta il prezzo sotto zero."
        }
    }
}
```

- [ ] **Step 4: Wire it into `MenuListView`**

In `App/Sections/MenuListView.swift`: aggiornare il commento di apertura (non è più in sola lettura), avvolgere ogni riga in un `NavigationLink` verso `MenuEditorView`, aggiungere un `+` in toolbar per il nuovo piatto e uno swipe action "Esaurito"/"Disponibile" che chiama `MenuRepository.setSoldOut`. Usare `item.isSoldOut` (Task 4), non `item.soldOut`.

- [ ] **Step 5: Localize**

Aggiungere a `App/Localizable.xcstrings` le stringhe nuove: "Nuovo piatto", "Piatto", "Nome", "Prezzo", "IVA", "Categoria", "Reparto", "Varianti", "Aggiungi variante", "Allergeni", "Salva", "Esaurito", "Disponibile", "Il piatto deve avere un nome.", "Prezzo non valido.", "Una variante porta il prezzo sotto zero." Le 14 etichette allergene stanno nel catalogo di EMCore.

- [ ] **Step 6: Run tests and build**

Run: `xcodebuild test -project EasyManager.xcodeproj -scheme EasyManager -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:EasyManagerTests/MenuEditorTests`
Expected: PASS, 4 test.
Smoke manuale: postazione admin → Menù → tocca un piatto → cambia prezzo → Salva → il prezzo nuovo compare in presa comanda su un'altra postazione.

- [ ] **Step 7: Commit**

```bash
git add App/Sections/MenuEditorView.swift App/Sections/MenuListView.swift App/Localizable.xcstrings AppTests/MenuEditorTests.swift
git commit -m "feat(admin): il menu si modifica dall'app, non piu' in SQL"
```

---

### Task 6: Override di riga e quantità rapida in presa comanda

Il piatto fuori menù, il prezzo concordato, la richiesta strana. Oggi l'unica valvola è la nota libera, che non entra nel conto. E la quantità si alza a tap ripetuti su bottoni da ~22pt.

**Files:**
- Modify: `Packages/EMOrderTaking/Sources/EMOrderTaking/OrderDraft.swift`
- Modify: `Packages/EMOrderTaking/Sources/EMOrderTaking/OrderTakingView.swift`
- Modify: `Packages/EMOrderTaking/Sources/EMOrderTaking/OrderSubmissionService.swift` (serializzare i due campi nuovi)
- Test: `Packages/EMOrderTaking/Tests/EMOrderTakingTests/OverrideTests.swift` (create)

**Interfaces:**
- Consumes: le colonne e la whitelist del Task 3.
- Produces: `OrderDraft.Line.nameOverride: String?`, `OrderDraft.Line.priceOverrideCents: Int?`, `OrderDraft.setQuantity(at:to:)`.

- [ ] **Step 1: Write the failing test**

```swift
// Packages/EMOrderTaking/Tests/EMOrderTakingTests/OverrideTests.swift
import Testing
import Foundation
@testable import EMOrderTaking

@Suite("Override di riga")
struct OverrideTests {
    @Test("Il prezzo sovrascritto entra nel totale al posto del listino")
    func overriddenPriceWins() {
        var draft = OrderDraft.sample          // una riga da 1000 cent, qty 1
        draft.setPriceOverride(at: 0, cents: 500)
        #expect(draft.total?.cents == 500)
    }

    @Test("Tolto l'override si torna al listino")
    func clearingRestoresCatalogPrice() {
        var draft = OrderDraft.sample
        draft.setPriceOverride(at: 0, cents: 500)
        draft.setPriceOverride(at: 0, cents: nil)
        #expect(draft.total?.cents == 1000)
    }

    @Test("La quantità si imposta in un colpo, non a incrementi")
    func setQuantityDirectly() {
        var draft = OrderDraft.sample
        draft.setQuantity(at: 0, to: 12)
        #expect(draft.lines[0].quantity == 12)
        #expect(draft.total?.cents == 12_000)
    }

    @Test("Quantità zero o negativa toglie la riga")
    func zeroQuantityRemovesLine() {
        var draft = OrderDraft.sample
        draft.setQuantity(at: 0, to: 0)
        #expect(draft.lines.isEmpty)
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `cd Packages/EMOrderTaking && swift test --filter Override`
Expected: FAIL, compilazione — `setPriceOverride` e `setQuantity` non esistono.

- [ ] **Step 3: Implement in `OrderDraft`**

Aggiungere a `OrderDraft.Line` i due campi opzionali e far calcolare il totale da `priceOverrideCents ?? unitPriceCents` (oggi `checkedLineTotal` a `OrderDraft.swift:284` usa `unitPriceCents`: passargli il prezzo efficace). Aggiungere i tre metodi:

```swift
    /// Sovrascrive il prezzo unitario di una riga, o lo riporta a listino con `nil`.
    ///
    /// Il server rifiuta l'override se la persona non ha il permesso
    /// `prezzo_libero`: qui non si controlla nulla, si mostra l'errore che
    /// torna dall'invio.
    public mutating func setPriceOverride(at index: Int, cents: Int?) { … }

    /// Sovrascrive il nome di una riga per questa comanda soltanto.
    public mutating func setNameOverride(at index: Int, name: String?) { … }

    /// Imposta la quantità in un colpo. Zero o meno toglie la riga.
    public mutating func setQuantity(at index: Int, to quantity: Int) { … }
```

- [ ] **Step 4: Serialize the new fields**

In `OrderSubmissionService`, il payload di riga aggiunge `name_override` e `price_override_cents` **solo quando valorizzati** — la whitelist del Task 3 accetta le chiavi, ma inviare `null` espliciti è rumore.

- [ ] **Step 5: Wire the UI**

In `OrderTakingView`: un `.contextMenu` (long-press) sulla riga della comanda con tre voci — "Quantità…", "Prezzo…", "Rinomina…" — ognuna apre un piccolo `alert` con `TextField` numerico o testuale. I bottoni `+`/`−` esistenti restano, ma il loro `frame` minimo sale a `EMTheme.tapTargetMinHeight`.

- [ ] **Step 6: Run tests**

Run: `cd Packages/EMOrderTaking && swift test` → PASS, inclusi i test già esistenti sul draft.
Run: `EM_IT=1 ./scripts/verify.sh` → `VERIFY OK`.

- [ ] **Step 7: Commit**

```bash
git add Packages/EMOrderTaking
git commit -m "feat(comande): prezzo, nome e quantita' si correggono sulla riga"
```

---

### Task 7: Il coperto compare sul conto

Lo schema è pronto dal Task 3 (`rooms.cover_charge_cents`, `orders.cover_charge_cents` congelato all'apertura). Manca il conto che lo somma e l'admin che lo imposta.

**Files:**
- Modify: `Packages/EMCheckout/Sources/EMCheckout/Bill.swift`
- Modify: `Packages/EMCheckout/Sources/EMCheckout/CheckoutModel.swift`
- Modify: `Packages/EMFloorPlanManager/Sources/EMFloorPlanManager/FloorPlanView.swift` (campo coperto nell'editor sala)
- Test: `Packages/EMCheckout/Tests/EMCheckoutTests/CoverChargeTests.swift` (create)

**Interfaces:**
- Consumes: `orders.cover_charge_cents` (Task 3), `Room.coverChargeCents` e `MenuRepository.setCoverCharge` (Task 4).
- Produces: `Bill.coverCharge: Money`, incluso in `Bill.total`.

- [ ] **Step 1: Write the failing test**

```swift
// Packages/EMCheckout/Tests/EMCheckoutTests/CoverChargeTests.swift
import Testing
@testable import EMCheckout

@Suite("Coperto")
struct CoverChargeTests {
    @Test("Il coperto è coperti × tariffa e si somma al totale")
    func addsToTotal() {
        let bill = Bill(lines: [.sample(cents: 1000, qty: 2)], covers: 4, coverChargeCents: 250)
        #expect(bill.coverCharge.cents == 1000)
        #expect(bill.total.cents == 3000)
    }

    @Test("Tariffa zero non aggiunge una riga fantasma al conto")
    func zeroIsInvisible() {
        let bill = Bill(lines: [.sample(cents: 1000, qty: 2)], covers: 4, coverChargeCents: 0)
        #expect(bill.coverCharge.cents == 0)
        #expect(bill.total.cents == 2000)
    }

    @Test("Il coperto si divide alla romana come tutto il resto")
    func splitsEvenly() {
        let bill = Bill(lines: [.sample(cents: 1000, qty: 2)], covers: 4, coverChargeCents: 250)
        #expect(bill.splitEvenly(ways: 4).map(\.cents) == [750, 750, 750, 750])
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `cd Packages/EMCheckout && swift test --filter Coperto`
Expected: FAIL, compilazione — `Bill` non ha `coverChargeCents`.

- [ ] **Step 3: Implement**

`Bill` guadagna `covers: Int` e `coverChargeCents: Int`; `coverCharge: Money` è `covers * coverChargeCents`; `total` lo somma. Lo split per importo e alla romana partono dal totale, quindi lo includono già; lo **split per consumazione** no — il coperto lì si divide per il numero di parti, perché non appartiene a nessuna riga. `CheckoutModel` legge i due valori dall'ordine.

- [ ] **Step 4: Run tests**

Run: `cd Packages/EMCheckout && swift test` → PASS, inclusi i test di split già esistenti.

- [ ] **Step 5: Add the admin field**

Nell'editor di sala, accanto al nome della sala, un campo "Coperto" in euro che chiama `MenuRepository.setCoverCharge(roomId:cents:)`.

- [ ] **Step 6: Full verify**

Run: `EM_IT=1 ./scripts/verify.sh`
Expected: `VERIFY OK`, incluso `MENU EDITOR DB OK`.
Smoke manuale: admin imposta coperto 2,50 € sul dehors → si apre un tavolo del dehors da 4 → il conto mostra 10,00 € di coperto; un tavolo della sala interna a coperto 0 non lo mostra affatto.

- [ ] **Step 7: Commit**

```bash
git add Packages/EMCheckout Packages/EMFloorPlanManager
git commit -m "feat(cassa): il coperto della sala entra nel conto"
```

---

## Completion checklist

- [ ] `EM_IT=1 ./scripts/verify.sh` → `VERIFY OK`
- [ ] Su dispositivo reale in LAN: una stampa di prova dal pannello hardware esce davvero (Task 1)
- [ ] Una build con `EM_SUPABASE_URL` impostato punta al backend giusto; senza, resta sul locale (Task 2)
- [ ] Un piatto segnato esaurito la sera è di nuovo in menù la mattina, senza intervento
- [ ] Il titolare crea un piatto, ne cambia il prezzo e lo vede in comanda su un'altra postazione, senza SQL
- [ ] Un cameriere senza permesso `prezzo_libero` non riesce a cambiare un prezzo; con il permesso sì, e resta firmato
- [ ] `menu_allergen_migration_log` è stata letta e svuotata dopo il controllo del titolare

## Out of scope (dichiarato, non è debito nascosto)

- **Listini multipli** (pranzo/cena/delivery) → Piano 10. Finché non c'è, il delivery vende ai prezzi di sala.
- **Conto sospeso** e **registro documenti fiscali** → Piano 10.
- **Foto dei piatti**: iPratico le usa nel self-ordering, che noi non abbiamo. Nessuno le ha chieste.
- **Menù composto** (§1.3 della ricerca funzionale): serve solo se il locale fa formule o pranzo di lavoro. Da chiedere prima di pianificarlo.
- **Riordino dei piatti per drag**: `sort` è già una colonna, si edita a mano nel campo. Il drag si aggiunge quando le categorie superano la ventina di piatti.
- **Sessione firmata dal server per il PIN**: il permesso `prezzo_libero` oggi è dichiarato dal client come tutto il resto. Chiuderlo davvero è un lavoro a sé (analisi §G), non si infila qui.
