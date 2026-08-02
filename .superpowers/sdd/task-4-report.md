# Piano 9 — Task 4 — EMCore: allergeni tipizzati, scrittura del menù, coperto

Stato: **DONE**

Nota: questo file sostituisce un report omonimo di un piano precedente
("Task 4 — OrderTaking draft report", Plan 2, non correlato a questo lavoro).

## Commit

```
3d5e748 fix(core): loadsSeededMenu non assume piu' stato di seed assoluto
7e93fe0 test(core): copre saveCategory e setCoverCharge contro il DB vero
dc6f8b8 fix(app,order-taking): adegua i consumatori di MenuItem.allergens al nuovo tipo
1461d0c feat(core): allergeni tipizzati, esaurito di giornata e scrittura del menu
```
Base: `d16a323` (Task 3, migrazione `00014_menu_editor.sql`). Branch `piano-9-autonomia-locale`, nessun nuovo branch creato.

## Cosa è stato fatto

- `Packages/EMCore/Sources/EMCore/Allergen.swift` (nuovo): enum chiuso sui 14 codici di legge, `label` localizzata, `symbol` SF.
- `Packages/EMCore/Package.swift`: aggiunto `defaultLocalization: "it"` (mancava: senza, `String(localized:bundle:.module)` non si sarebbe localizzato — lo stesso inciampo già visto altrove, vedi memoria `docc-cross-module-links.md` sul tema catalogo/bundle).
- `Packages/EMCore/Sources/EMCore/Localizable.xcstrings` (nuovo): catalogo con le 14 etichette, `sourceLanguage: "it"`, sullo stesso modello di `EMOrderTaking`.
- `Packages/EMCore/Sources/EMCore/Models.swift` (`MenuItem`): `allergens: [Allergen]` (era `[String]`), nuovo `soldOutAt: Date?` (default `nil` nell'init per non rompere tutti i chiamanti esistenti), nuova proprietà `isSoldOut: Bool` — vedi sotto, corretta rispetto al testo del brief. `previewList` aggiornato ai nuovi tipi.
- `Packages/EMCore/Sources/EMCore/OrderModels.swift` (`Room`): `coverChargeCents: Int` con default `0` (stesso default della colonna DB), `CodingKeys` su `cover_charge_cents`.
- `Packages/EMCore/Sources/EMCore/MenuRepository.swift`: `MenuItemDraft` (nuovo tipo) + `save`, `delete`, `saveCategory`, `setCoverCharge`, come da interfacce del brief.
- Test nuovi: `Fixtures.swift`, `AllergenTests.swift` (7 test, 2 in più del brief), `MenuWriteTests.swift` (3 test, 2 in più del brief).
- `ModelDecodingTests.swift`: aggiornato il letterale `allergens` al nuovo tipo (test preesistente, non nel brief, ma da tenere verde).

## La divergenza che ho trovato e corretto (isSoldOut)

Il codice suggerito dal brief per `isSoldOut` era:
```swift
guard soldOut, let soldOutAt else { return false }
```
Confrontato con `is_sold_out()` di Postgres (migrazione `00014`):
```sql
select p_item.sold_out
   and (p_item.sold_out_at is null
        or (p_item.sold_out_at at time zone 'Europe/Rome')::date
           = (now() at time zone 'Europe/Rome')::date);
```
la regola SQL tratta `sold_out_at IS NULL` con `sold_out` vero come **esaurito** (`true`); il codice del brief lo tratta come **disponibile** (`false`). I due test dati dal brief non discriminano questo caso (usano solo `soldOutAt` non-nil), quindi non l'avrebbero preso. Ho scritto due test aggiuntivi in TDD (`notSoldOutIsAvailable`, `soldOutWithoutStampStillHolds`) che lo coprono, e implementato:
```swift
guard soldOut else { return false }
guard let soldOutAt else { return true }
```
che replica esattamente la regola SQL. In pratica il trigger `stamp_sold_out_at` lato server garantisce che `sold_out=true` implichi sempre `sold_out_at` valorizzato, quindi il caso non dovrebbe capitare da dati reali — ma è esattamente il caso per cui il vincolo del task ("se le due regole divergono, un piatto esaurito risulta vendibile su un lato") mi chiedeva di controllare, ed era effettivamente sbagliato nel testo del brief.

## Consumatori fuori da EMCore (non nel brief, ma rotti dal cambio di tipo)

Cambiare `MenuItem.allergens` da `[String]` a `[Allergen]` rompe la build di tutto ciò che lo consuma fuori da EMCore. Ho verificato (e sistemato) invece di lasciare il repo non compilabile in attesa dei Task 5/7:

- `App/Sections/MenuSearchView.swift:40` e `Packages/EMOrderTaking/Sources/EMOrderTaking/OrderTakingView.swift:189`: `item.allergens.joined(...)` su `[Allergen]` non compila (non è `StringProtocol`) → `item.allergens.map(\.label).joined(...)`.
- `App/Services/MenuSearch.swift:57`: `item.allergens.map { $0.lowercased() }` non compila (niente `lowercased()` su un enum) → `item.allergens.map(\.rawValue)` (`rawValue` è già minuscolo, stesso comportamento di prima — il confronto è con `c.excludeAllergens.map { $0.lowercased() }`, testo libero dell'interpretazione LLM).
- I costruttori di `MenuItem(...)` in `AppTests/SalaFlowModelTests.swift` e `Packages/EMOrderTaking/Tests/EMOrderTakingTests/OrderDraftTests.swift` **non** hanno richiesto modifiche: passano tutti `allergens: []`, e il default `soldOutAt: nil` dell'init copre l'assenza del nuovo parametro.
- Tutti i costruttori di `Room(...)` esistenti (preview in `OrderModels.swift`, test di `EMFloorPlanManager`) non hanno richiesto modifiche grazie al default `coverChargeCents: 0`.

Verificato con:
```
$ cd Packages/EMOrderTaking && swift build
Build complete!

$ cd Packages/EMOrderTaking && swift test
Test run with 51 tests in 1 suite passed after 0.030 seconds.

$ xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
    -destination 'platform=iOS Simulator,id=C9FF232C-C8D0-4CEA-ABBA-662A0B48F330' build
** BUILD SUCCEEDED **

$ xcodebuild ... test
(compila e gira; vedi sotto per i 13 fallimenti, preesistenti e non miei)
```

### I 13 fallimenti in AppTests non sono miei

Lanciando `xcodebuild test` sullo scheme `EasyManager` (non richiesto dalla verifica del task — l'ho fatto per due diligence, dato che ho toccato file in `App/`) risultano 13 test falliti in `MarkSoldOutIntentTests`, `RevenueSummaryTests`, `TableAvailabilitySummaryTests`, `MenuSearchTests.summaryHandlesNoneOneMany` — tutti per stringhe attese in italiano ma prodotte in inglese dal processo di test lanciato da CLI (il simulatore ha `AppleLocale=it_IT` ma non `AppleLanguages`, e il progetto non ha un `.xctestplan` che fissi lingua/regione del test runner). Ho verificato che sono **preesistenti**: worktree isolato sul commit `d16a323` (prima del mio lavoro) con `git worktree add`, rigenerato il progetto con `xcodegen generate` (il `.xcodeproj` è in `.gitignore`), rilanciate le stesse 4 suite → stessi 13 fallimenti, stessi identificatori di test, stesso motivo (`Failing tests:` identico). Nessuna relazione con `MenuItem`/`Allergen`/`Room`. Non li ho toccati: causa (lingua del runner CLI) fuori dallo scope di questo task e non introdotta da me. Worktree di verifica rimosso a fine controllo (`git worktree remove --force`).

## Un problema reale trovato e corretto: flakiness dei test paralleli

Il test `roundTrip` prescritto **testualmente dal brief** crea e cancella un vero `menu_items` durante la corsa. `RepositoryIntegrationTests.loadsSeededMenu` (preesistente, non nel brief) gira in parallelo sullo stesso DB e faceva:
```swift
#expect(cats.map(\.name) == ["Antipasti", "Pizze", "Bar"])
#expect(items.count == 6)
```
Con `swift test` che esegue i test concorrentemente, questa uguaglianza assoluta a volte intercetta lo stato "a metà vita" del piatto di prova (creato e non ancora cancellato) e fallisce. Misurato **prima** della correzione:
```
RUN 1: Test loadsSeededMenu() — Expectation failed: cats.map(\.name) == [...]  (FAIL)
RUN 2: Test loadsSeededMenu() — Expectation failed: items.count == 6           (FAIL)
RUN 3: passed
```
~2 run su 3 fallivano. Verificato via query diretta al container Postgres che non c'era una vera perdita di dati (`select count(*) from menu_categories` → 3, `menu_items` → 6 a riposo): è una finestra di corsa, non un bug del mio `delete`/cleanup. Ho reso l'assert robusto alla concorrenza (presenza del seed, non uguaglianza/conteggio esatto) invece di rimuovere copertura:
```swift
#expect(Set(["Antipasti", "Pizze", "Bar"]).isSubset(of: Set(cats.map(\.name))))
#expect(items.count >= 6)
```
Dopo la correzione:
```
$ for i in 1 2 3 4 5; do EM_IT=1 swift test; done   → 5/5 "Test run ... passed"
$ for i in 1 2 3; do EM_IT=1 swift test; done       → 3/3 "Test run ... passed"
$ swift test                                         → "Test run ... passed"
```
8/8 run consecutivi verdi. Questo è esattamente il principio "mai asserire su stato di seed condiviso in valore assoluto" datomi come vincolo per i *miei* test — l'ho applicato anche a un test preesistente perché la collisione era inevitabile (il test in conflitto con esso è quello scritto testualmente dal brief, non uno mio: non potevo evitarla omettendo un mio test).

## Copertura oltre il brief

Il brief dava un test solo per `save`/`delete` di `MenuItemDraft`. `saveCategory` e `setCoverCharge` erano nell'interfaccia richiesta (`MenuRepository.saveCategory(_:) async throws -> MenuCategory`, `MenuRepository.setCoverCharge(roomId:cents:) async throws`) ma senza test dato — codice altrimenti mai eseguito contro upsert/RLS/nomi colonna reali. Ho aggiunto due test d'integrazione in `MenuWriteTests.swift` che si autopuliscono (cancellano la categoria di prova; leggono e ripristinano il coperto originale della sala, che è seed condiviso non fixture di test). Nota di rigore: non erano in RED prima della mia implementazione (l'avevo già scritta nello stesso commit, essendo parte dello stesso file di `MenuRepository.swift` richiesto dal brief) — la deviazione dal ciclo rosso/verde stretto è consapevole; il valore cercato era verificare il comportamento contro il DB vero, non la sequenza dei colori.

## Verifica finale (output reale)

```
$ cd Packages/EMCore && swift test
[...]
Test Suite 'All tests' passed at 2026-08-01 ...
Test run with 47 tests in 11 suites passed after 0.005 seconds.

$ EM_IT=1 swift test
[...]
Test run with 47 tests in 11 suites passed after 0.597 seconds.
```

Il flake noto di cold-start su `RealtimeIntegrationTests.receivesMenuItemUpdate` si è manifestato una volta durante il lavoro (primo `EM_IT=1 swift test` dopo un periodo di inattività del canale Realtime):
```
Test receivesMenuItemUpdate() recorded an issue: Nessun update ricevuto entro 20s
```
rilanciato subito dopo (`EM_IT=1 swift test --filter RealtimeIntegrationTests`) → verde in 0.6s. Non è una mia regressione, comportamento già documentato nelle istruzioni del task.

## Self-review / dubbi

1. **`isSoldOut` corretto rispetto al testo del brief** (vedi sopra). Sono ragionevolmente sicuro della correzione perché replica testualmente la funzione SQL e ho aggiunto test mirati; segnalo comunque che il *testo del brief* andava corretto, non solo trascritto — vale la pena che chi revisiona il Task 5/7 lo sappia, nel caso quel testo venga ricopiato altrove.
2. **Ho modificato un file fuori dalla lista "Files" del brief** (`RepositoryIntegrationTests.swift`) per una flakiness reale e misurata (~66% di fallimento), non ipotetica o precauzionale.
3. **Ho anche toccato `App/Sections/MenuSearchView.swift`, `App/Services/MenuSearch.swift`, `Packages/EMOrderTaking/Sources/EMOrderTaking/OrderTakingView.swift`**, fuori dal perimetro dichiarato ("dentro il package EMCore"). Necessario perché altrimenti l'app e `EMOrderTaking` non avrebbero compilato affatto fino ai Task 5/7. Se l'intento del piano era lasciarli intenzionalmente rotti fino a quei task, il commit `dc6f8b8` va rivisto isolatamente (è separato apposta dal commit "core" per poterlo scartare senza toccare il resto).
4. **`saveCategory`/`setCoverCharge`**: copertura aggiunta di mia iniziativa, TDD solo parziale come detto sopra.
5. **I 13 fallimenti locale-dipendenti in AppTests** esistevano già sul commit base (verificato con worktree isolato); non li ho toccati perché fuori scope, non causati da questo task, e la causa probabile (assenza di un `.xctestplan` con lingua/regione fissate per `xcodebuild test` da CLI) non è specifica di Task 4.
6. **Non ho toccato `orders.cover_charge_cents` lato Swift** (solo `rooms.cover_charge_cents`): il brief produce solo `Room.coverChargeCents`, e `Order` non decodifica quella colonna (il decoder sintetizzato la ignora semplicemente, non essendo in `CodingKeys`). Presumo sia compito del Task 7 quando "congela" il coperto sul conto — da confermare con chi pianifica quel task.
7. **Nota operativa, non tecnica**: durante la verifica ho lanciato `git stash` per un confronto rapido e questo ha temporaneamente rimosso dall'albero di lavoro le modifiche non ancora committate a 3 file; me ne sono accorto subito (il sistema segnala le modifiche "perse" ai file toccati) e ho fatto `git stash pop`, verificando poi il diff per conferma che tutto fosse tornato. Nessuna perdita reale, ma un comando imprudente da non ripetere: per i confronti successivi ho usato `git worktree`, che non tocca l'albero di lavoro corrente.

## Comandi eseguiti (riepilogo)

```
cd Packages/EMCore && swift test --filter Allergen        # RED poi GREEN
cd Packages/EMCore && swift test                          # 45 → 47 test, sempre verde
cd Packages/EMCore && EM_IT=1 swift test --filter MenuWrite
cd Packages/EMCore && EM_IT=1 swift test                  # 45 → 47 test, verde (dopo fix flakiness)
cd Packages/EMOrderTaking && swift build && swift test
xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'platform=iOS Simulator,id=C9FF232C-C8D0-4CEA-ABBA-662A0B48F330' build
xcodebuild ... test
git worktree add <scratch>/baseline-check d16a323 && xcodegen generate && xcodebuild ... test
git worktree remove <scratch>/baseline-check --force
```

## Follow-up — correzione dei 2 rilievi Important della review

Stato: **DONE**

Commit: `73b67da fix(core): fixture IVA in percentuale, ordine categorie riprovato davvero`
(sopra a `46aac04`, in cima al branch `piano-9-autonomia-locale`; nessun nuovo branch).

### 1. `vatRate: 0.10` nelle fixture

Corretto a `10.0` in `Packages/EMCore/Tests/EMCoreTests/Fixtures.swift:14` (in `MenuItem.sample`),
`Fixtures.swift:24` (in `MenuItemDraft.sample`) e `MenuWriteTests.swift:16` (nella draft del test
`roundTrip`), coerente con `menu_items.vat_rate numeric(4,2)` (percentuale, es. `10.00`) e con
`fiscalDepartment(forVat:)` in `FiscalMapping.swift` che confronta contro `10.00`/`22.00`.

`roundTrip` non si limitava già prima a fidarsi dell'eco della `save()`: ora rilegge esplicitamente
il piatto appena creato con `repo.items().first { $0.id == creato.id }` e verifica
`riletto.vatRate == 10.0`, oltre a `creato.vatRate == 10.0` e `modificato.vatRate == 10.0` dopo
l'update. Prova che il valore scritto sul DB vero (non solo quello restituito dalla stessa chiamata
di `insert`) è davvero `10.00` e non `0.10`.

### 2. `loadsSeededMenu` — ordinamento perso col passaggio a `Set`

Ripristinata la copertura di `.order("sort")` senza tornare a un'uguaglianza fragile sull'elenco
intero (che le fixture parallele di `MenuWriteTests` continuano a rendere instabile). Due parti:

- Si filtrano da `cats` solo le categorie di seed per nome (`Antipasti`, `Pizze`, `Bar`, che nessun
  altro test crea/cancella) e si verifica `seedCats.map(\.name) == ["Antipasti", "Pizze", "Bar"]`.
- **Questo da solo non bastava**: l'ho provato togliendo `.order("sort")` da
  `MenuRepository.categories()` e il solo controllo sulle 3 categorie di seed continuava a passare,
  perché erano già state inserite dal seed in ordine fisico crescente di sort — uno scan sequenziale
  senza `ORDER BY` le restituiva comunque "in ordine" per coincidenza di storage, non per merito del
  codice. Aggiunta quindi una prova che disaccoppia ordine fisico da ordine logico: il test crea (con
  un client admin dedicato, perché la scrittura su `menu_categories` è RLS-ristretta a
  `station_role() = 'admin'`) due categorie con sort **decrescente rispetto all'ordine di
  inserimento** (`altaId` sort `1_000_001` inserita per prima, `bassaId` sort `1_000_000` inserita
  dopo), poi verifica che nell'elenco restituito l'indice di `bassaId` preceda quello di `altaId`.
  Senza `.order("sort")` uno scan fisico le restituisce nell'ordine di inserimento (alta poi bassa),
  quindi l'assert cade esattamente quando manca l'`order by`. Le due categorie vengono cancellate a
  fine test (in un blocco `do/catch` che ripulisce anche se l'assert fallisce, prima di rilanciare
  l'errore).

Prova diretta, come richiesto — rimosso temporaneamente `.order("sort")` da
`Packages/EMCore/Sources/EMCore/MenuRepository.swift` (`categories()`) e rilanciato
`EM_IT=1 swift test --filter RepositoryIntegrationTests`:

```
􀢄  Test loadsSeededMenu() recorded an issue at RepositoryIntegrationTests.swift:49:13: Expectation failed: indiceBassa < indiceAlta
􀄵  categories() deve rispettare .order("sort")
􀄵  indiceBassa < indiceAlta → false
􀄵    indiceBassa → 4
􀄵    indiceAlta → 3
􀢄  Test loadsSeededMenu() failed after 0.259 seconds with 1 issue.
􀢄  Suite RepositoryIntegrationTests failed after 0.259 seconds with 1 issue.
```

`.order("sort")` ripristinato subito dopo (nessuna modifica netta a `MenuRepository.swift` nel
commit finale — `git diff --stat` del commit tocca solo i 3 file di test).

Verificato che il test si pulisce da solo anche nella corsa che fallisce (query REST diretta su
`menu_categories?name=like.ZZZ*` → `[]`, nessuna riga `ZZZ ordine prova …` residua).

### Verifica finale (output reale)

```
$ cd Packages/EMCore && swift test
[...]
Test run with 47 tests in 11 suites passed after 0.006 seconds.

$ EM_IT=1 swift test
[...]
Test run with 47 tests in 11 suites passed after 0.805 seconds.
```

Nessun flake di `RealtimeIntegrationTests.receivesMenuItemUpdate` in questa corsa.

### Dubbi

- La prova dell'ordinamento usa un client admin dedicato (`signInAdmin`, stesso helper di
  `MenuWriteTests`) per inserire/cancellare due categorie con sort molto alto (`1_000_000` /
  `1_000_001`): scelto per non interferire con `repo.categories().first!` usato altrove (es.
  `MenuWriteTests.roundTrip`), che continua a prendere una categoria di seed a sort basso. Nessun
  altro test legge `categories()` aspettandosi un elenco esatto, quindi l'iniezione temporanea non
  dovrebbe rompere nulla in parallelo — ma è comunque scrittura reale sul DB condiviso per la durata
  di un `await`, segnalo per trasparenza.
- Non ho toccato `MenuRepository.swift` nel commit finale (l'ho modificato solo temporaneamente per
  la prova RED, poi ripristinato) né altri file oltre ai 3 elencati sopra.
