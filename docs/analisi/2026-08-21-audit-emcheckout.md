# Audit avversariale — EMCheckout

**Data:** 21 agosto 2026 · **Ramo:** `refactor-pacchetti` (`e0f871e`)
**Perimetro:** il solo pacchetto `EMCheckout`, sorgenti e test.
**Metodo:** lettura completa dei 50 file sorgente e dei 14 file di test, con
l'istruzione di *attaccare* il pacchetto su sei assi — complessità in eccesso,
correttezza sul denaro e sul fisco, concorrenza, onestà delle affermazioni che il
codice fa su se stesso, qualità dei test, localizzazione.

Ogni accusa su denaro e concorrenza è stata portata davanti a una prova prima di
entrare qui: o si riproduce, o non è un rilievo. Le ipotesi che sono morte sotto
la prova sono elencate in **§E**, perché un audit che pubblica solo le accuse che
ha vinto racconta metà del lavoro. I sospetti che non si sono lasciati dimostrare
stanno in **§F**, separati e dichiarati tali.

---

## Stato degli interventi — aggiornato il 21 agosto 2026

| # | Rilievo | Stato |
|---|---|---|
| A1 | Riscatto punti non atomico | **Corretto.** RPC `redeem_points_as_payment` (00031), protocollo e modello aggiornati, due regressioni che falliscono se l'atomicità si rompe |
| A2 | Errori grezzi mostrati al cassiere | **Corretto.** `displayMessage` localizzato, dettaglio tecnico spostato in `diagnosticDetail`, regressione a pinnarlo |
| A3 | Timbro fiscale su una riga sola | **Corretto** nella migrazione 00032, con harness sul conto in split. *Non verificato su database vivo: Docker non era in esecuzione* |
| D1 | Test DocC cieco sull'API comportamentale | **Corretto.** Il test vede i membri di `public extension`; i 32 simboli scoperti sono stati curati e DocC compila senza avvisi |
| C1 | La misura che non c'è | **Corretto.** Il commento distingue ora ciò che è verificabile da ciò che non è stato misurato |
| C2 | Commento smentito dal commit successivo | **Già risolto**: se n'è andato col file cancellato in `e0f871e` |
| B2 | «Codice morto» | **Rilievo sbagliato**, corretto sotto: mancia e sconto erano *pianificati*, non morti. **Ora implementati** — migrazione 00033, ripartizione IVA pro-quota, sezione di cassa, 15 test |
| B1 | Undici vocabolari per uno stato | **Deciso e in parte applicato.** Il glossario (`Packages/EMCheckout/CONTEXT.md`) stabilisce che capability, prontezza, azione consigliata e riparazione sono *viste* su un unico insieme di blocchi. `CheckoutCapabilityReason` + `CheckoutReadinessIssue` → `CheckoutBlocker`: **da 19 casi a 13**, e ogni blocco ha ora un suggerimento di recupero (prima 8 su 19). Restano da valutare `CheckoutActionRecommendation` e `CheckoutRepairSuggestion` come viste derivate |
| B3 | Scenario a tre casi che non ramifica | **Corretto.** `CheckoutScenario` da `enum` chiuso a **dato**: due booleani e un nome, con i tre scenari storici come preset. Un locale che tiene i sospesi ma non il coperto ora è esprimibile senza ricompilare. `CheckoutOrchestrationPolicy.standard(for:)` — lo `switch` a tre rami identici — è diventato una costante |
| B4 | Quindici sezioni in una schermata di cassa | **Corretto.** Lock, note operative, coda offline e log eventi sono ora dietro `CheckoutConfiguration.showsOperatorDiagnostics`, **spento per default**. I dati restano leggibili dal modello: cambia chi se li trova davanti durante un servizio |
| B5 | Superficie pubblica | **Aperto, e volutamente non tagliato.** 46 tipi pubblici, quasi tutti con una ragione difendibile: configurazione, protocolli di persistenza, doppi dietro trait. Il rilievo dell'audit resta vero — nessun integratore l'ha mai esercitata — ma è un problema che si risolve con un secondo consumatore, non accorciando l'API a indovinare |

Le tre migrazioni (00031, 00032, 00033) sono scritte e coperte da harness in
`check_loyalty_db.sh`, `check_fiscal_db.sh` e `check_mancia_sconto_db.sh`, ma
**nessuna delle tre è stata eseguita**: serve `EM_IT=1 ./scripts/verify.sh` con
Docker attivo.

### Un effetto collaterale da sapere: il venduto giornaliero cambia

La 00033 ridefinisce `daily_sales`, e non solo per sottrarre gli sconti. Il corpo
della 00030 sommava le righe di tutti gli ordini del giorno e ci aggiungeva
`max(covers * cover_charge_cents)` — il coperto **più alto di un singolo ordine**,
non la somma dei coperti della giornata. Con dieci tavoli da 2 coperti a 2,50 € il
venduto contava 5,00 € invece di 50,00 €.

Non era correggibile separatamente: l'ordine compare una volta per riga in quella
join, quindi anche `sum(discount_cents)` avrebbe contato lo sconto tante volte
quante sono le righe. L'unico modo di aggiungere lo sconto senza sbagliarlo è
aggregare per ordine e poi sommare fra ordini — che corregge il coperto come
effetto collaterale. **Il venduto storico si alzerà**: prima era sotto del coperto
non conteggiato. L'incassato non cambia.

---

## 0. Verdetto in tre righe

Il **motore fiscale è la parte buona**: l'ordine dei passi in `settle()` e
`suspend()` è ragionato, il lock che impedisce due incassi sullo stesso residuo
funziona e i test lo dimostrano davvero, e il confine `public`/`internal` è
disegnato con precisione. Quello che è cresciuto troppo è **il contorno**: undici
vocabolari per descrivere un solo stato, quindici sezioni in un'unica schermata
di cassa, e un intero strato di «raccomandazioni» costruito per un integratore
che non esiste.

E in mezzo a una macchina fiscale attenta ci sono **due buchi che toccano il
denaro**: i punti fedeltà si possono scalare senza che lo sconto arrivi mai sul
conto, e l'errore che il cassiere legge a schermo può essere il nome di un tipo
Swift.

Una frase riassume tutto: **il pacchetto sa incassare, ma si è scritto intorno
una libreria per un cliente che non ha.**

---

## 1. La mappa: cos'è cresciuto e chi lo usa

| | `main` | `refactor-pacchetti` (`e0f871e`) |
|---|---|---|
| File sorgente | 6 | **50** |
| Righe sorgente | 672 | **6.075** |
| Righe di test | ~500 | **2.429** |
| Dichiarazioni `public` | — | **339** |

Nove volte il codice, e nulla di questo è ancora entrato in `main`.

Chi consuma il pacchetto, oggi, in tutto il repository:

| Consumatore | Simboli che tocca |
|---|---|
| `App/Sections/ContiView.swift` | `CheckoutView` |
| `App/Sections/ResoView.swift` | `CheckoutView`, `CheckoutRepository` |
| `App/Sections/SospesiDiClienteView.swift` | `CheckoutView`, `CheckoutRepository` |
| `App/Sections/VenditaBancoView.swift` | `CheckoutView`, `CheckoutRepository` |
| `AppTests/MenuEditorTests.swift` | `CheckoutRepository` |

**Due simboli.** L'app usa `CheckoutView` e `CheckoutRepository`, e nient'altro.
Ogni altra cosa che il pacchetto espone — `CheckoutCapabilities`,
`CheckoutReadiness`, `CheckoutActionRecommendation`, `CheckoutOperationalSnapshot`,
`CheckoutRepairSuggestion`, `CheckoutTenderSuggestion`, `CheckoutOrchestrationPolicy`,
`CheckoutScenario` — ha zero riferimenti fuori da `Packages/EMCheckout`.

Questo non li rende inutili: quasi tutti servono al **livello View del pacchetto
stesso**, che è un consumatore vero. Li rende però `public` senza che nessuno,
mai, abbia esercitato quella superficie da fuori. È la distinzione su cui si
regge tutto il §B.

---

## 2. §A — Il denaro

### A1 — I punti si scalano, lo sconto non arriva, e il retry brucia il resto. *(bloccante)*

`CheckoutModel.redeem(points:)` esegue due scritture remote in fila
([CheckoutModelPayments.swift:8](../../Packages/EMCheckout/Sources/EMCheckout/CheckoutModelPayments.swift#L8)):

1. `loyalty.redeem(customerId:points:)` — **il server scala i punti**;
2. `recordLocked(method: .altro, …)` — registra lo sconto come pagamento.

Se la seconda fallisce, la prima **non viene compensata**. Non c'è ri-accredito,
non c'è un errore che dica cos'è successo, e non c'è nulla che impedisca al
cassiere di riprovare.

Riprodotto con uno store in cui il riscatto riesce e la registrazione del
pagamento cade (rete giù fra i due passi):

```
punti prima: 100, punti dopo: 50
residuo prima: 8,00, dopo: 8,00
ERRORE MOSTRATO AL CASSIERE: ReteCaduta()
dopo il RETRY -> punti sul server: 0, chiamate redeem: 2
```

Il cliente arriva con 100 punti — 5,00 € di valore a `pointValueCents = 5` — e se
ne va con **zero punti e zero sconto**. Il conto non è cambiato di un centesimo.

Tre cose lo rendono peggiore della somma delle sue parti:

- **L'errore invita a riprovare.** Quello che il cassiere legge è un guasto di
  rete generico. La reazione corretta davanti a un guasto di rete è ritentare, e
  il ritentativo scala altri punti.
- **Nessuno se ne accorge.** Il residuo non si muove, quindi la cassa non segnala
  nulla di anomalo: il conto si chiuderà regolarmente col cliente che paga tutto.
- **Il danno è del cliente, non del locale.** È il tipo di ammanco che non emerge
  da nessuna quadratura di cassa, perché di cassa non è: emerge quando il cliente
  reclama, giorni dopo, e nessuno ha un registro da controllare.

Il commento sopra il lock dice che *«il lock tiene insieme i due passi»*. Il lock
tiene insieme i due passi **rispetto a operazioni concorrenti** — e per quello
funziona. Non li rende atomici rispetto al fallimento, che è la proprietà che
serve qui. Sono due garanzie diverse e il commento le fa sembrare una.

**Costo:** un ammanco silenzioso a carico del cliente, senza traccia, ogni volta
che la rete cade nella finestra fra le due chiamate.

### A2 — Al cassiere arriva il nome di un tipo Swift

In [CheckoutFailure.swift:51](../../Packages/EMCheckout/Sources/EMCheckout/CheckoutFailure.swift#L51):

```swift
case .repository(let message), .loyalty(let message), .hardware(let message):
    message
```

Tre casi su diciassette passano una stringa arbitraria dritta alla UI, e quella
stringa nasce da `String(describing: error)`. È così che nella riproduzione di A1
sullo schermo di cassa è comparso `ReteCaduta()`.

Le altre quattordici voci di `displayMessage` sono scritte con cura, localizzate,
con gli importi formattati: *«Mancano ancora 8,00 €»*, *«Il conto ha già il
documento scontrino: per rettificare serve un reso»*. Poi tre casi — che sono
esattamente quelli che scattano quando qualcosa va storto sul serio, cioè
repository, loyalty e hardware — bypassano tutto il lavoro.

Vale la pena notare cosa significa in produzione: `.repository` incapsula gli
errori di PostgREST. Il cassiere vedrà codici `23514`, `42501`, e frammenti di
JSON di risposta.

**Costo:** l'unico momento in cui il messaggio d'errore conta davvero è quello in
cui è illeggibile.

### A3 — Il timbro fiscale tocca una riga di pagamento sola *(confine con EMCore)*

`CheckoutModel` documenta il saldo come *«batte UN documento fiscale,
timbrandone il numero»* sull'incasso. L'RPC che esegue il timbro
([00007_payments.sql:144](../../supabase/migrations/00007_payments.sql#L144)):

```sql
update payments set fiscal_document = p_document
 where id = (select id from payments where order_id = p_order_id
             order by created_at desc limit 1);
```

`limit 1`. Su un conto pagato in split — contanti 5,00 € più carta 3,00 € — il
numero di documento finisce **su una riga di pagamento sola**, l'ultima. L'altra
resta con `fiscal_document = null`.

Lo segnalo qui benché la correzione viva in una migrazione, perché EMCheckout è
il chiamante ed è la sua documentazione a promettere il timbro sull'incasso al
singolare quando l'incasso può essere plurale. Qualunque riconciliazione futura
che colleghi i pagamenti ai documenti fiscali conterà meno di quanto è stato
incassato — e lo split è la norma in un ristorante, non l'eccezione.

**Costo:** un dato di riconciliazione già sbagliato oggi, che si nota solo quando
qualcuno proverà a quadrare incassi e documenti.

---

## 3. §B — La complessità in eccesso

### B1 — Undici vocabolari per una domanda sola

Tutti derivati dallo stesso `CheckoutSession`, tutti descrivono sfaccettature di
«cosa si può fare adesso su questo conto, e se non si può, perché»:

| Vocabolario | Casi / flag |
|---|---|
| `CheckoutPhase` | 10 |
| `CheckoutCapabilities` (flag booleani) | 11 |
| `CheckoutCapabilityReason` | 11 |
| `CheckoutReadinessIssue` | 8 |
| `CheckoutActionRecommendation` | 8 |
| `CheckoutRepairSuggestion` | 12 |
| `CheckoutRecoveryAction` | 8 |
| `CheckoutFailure` | 17 |
| `CheckoutError` | 7 |
| `CheckoutEvent` | 15 |
| `CheckoutOperation` | 12 |
| **Totale** | **119** |

Centodiciannove casi per una macchina a stati la cui verità sta in cinque campi:
righe, pagamenti, cliente, sospeso, documenti già emessi.

Le sovrapposizioni non sono sottili. *«Serve un cliente agganciato»* esiste come
`CheckoutCapabilityReason.missingCustomer`, come
`CheckoutRepairSuggestion.attachCustomer`, come
`CheckoutActionRecommendation.attachCustomerForSuspension`, come
`CheckoutCapabilities.requiresCustomerForSuspension`, e come
`CheckoutError.noCustomer`. Cinque nomi, cinque punti di manutenzione, cinque
stringhe da tradurre, per una condizione che in codice è `customer == nil`.

Il costo non è la memoria né il tempo di build: è che **una regola che cambia va
inseguita in cinque posti**, e il compilatore non aiuta, perché ogni vocabolario
è esaustivo per conto suo. Il giorno in cui i sospesi richiederanno anche una
tessera oltre al cliente, quel giorno si toccano cinque `enum` e si spera di non
averne dimenticato uno.

Questa è anche la ragione per cui il repository dovrebbe avere un `CONTEXT.md`
che non ha: «readiness», «capability», «phase», «recommendation» e «repair
suggestion» sono cinque parole che nel dominio della cassa non hanno cinque
significati distinti, e finché non ne hanno uno scritto continueranno a
moltiplicarsi.

### B2 — ~~Codice morto che si presenta come API~~ — **SBAGLIATO, corretto il 2026-08-21**

Il rilievo diceva «zero riferimenti in tutto il repository, test compresi».
È falso, e l'errore è mio: avevo cercato i nomi dei **tipi**, scartando come
«file di definizione» proprio il file in cui vivono anche le funzioni che li
costruiscono. Quelle funzioni sono usate.

`CheckoutTipQuote` è il tipo di ritorno di `checkoutTipQuote(baseTotal:percentage:)`,
esercitata da tre asserzioni in
[CheckoutRegressionTests.swift:93-96](../../Packages/EMCheckout/Tests/EMCheckoutTests/CheckoutRegressionTests.swift#L93)
e da [CheckoutModelDependencyTests.swift:555](../../Packages/EMCheckout/Tests/EMCheckoutTests/CheckoutModelDependencyTests.swift#L555).
Stessa storia per `CheckoutManualDiscountQuote` con `checkoutDiscountQuote(baseTotal:percentage:)`.
I test coprono la saturazione della mancia e il clamp dello sconto, cioè proprio
le invarianti che avevo citato come «non proteggono nulla».

**Il rilievo corretto è più debole e diverso.** I quattro simboli sono
`internal`, e nessun percorso di produzione li chiama: né l'app, né il livello
View del pacchetto. Sono cioè un caso del **livello 2** della scala di §1 —
inutilizzati ma fissati dai test — dove l'unico consumatore è la suite. Un
lettore che apre quel file conclude ancora che la cassa gestisce mance e sconti
manuali, e in cassa non c'è modo di applicarne uno: quella parte
dell'osservazione regge.

Ma non è codice da cancellare a colpo sicuro, ed è per questo che **non è stato
cancellato**: prima serve sapere se mancia e sconto manuale sono previsti. Se lo
sono, questo è codice in attesa con i test già scritti; se non lo sono, sono
quattro simboli e due suite da togliere insieme.

**Costo:** basso e informativo, non strutturale. Va deciso, non rimosso di corsa.

### B3 — Uno scenario a tre casi con un solo ramo che ramifica davvero

`CheckoutScenario` ha `.restaurant`, `.quickService`, `.retail`. La configurazione
di default è `.restaurant` e nessun chiamante nel repository ne passa un altro.

`CheckoutOrchestrationPolicy.standard(for:)`
([riga 22](../../Packages/EMCheckout/Sources/EMCheckout/CheckoutOrchestrationPolicy.swift#L22)):

```swift
switch scenario {
case .restaurant, .quickService, .retail:
    CheckoutOrchestrationPolicy(
        completionPreference: .settleImmediately,
        automaticallyAttemptsSafeRepairs: true
    )
}
```

Uno `switch` su tre casi che restituisce lo stesso valore per tutti e tre. Non è
un ramo: è la forma di un ramo.

Qui però va detta la cosa giusta, perché la nota *«l'applicativo non è per un
locale solo»* è un principio corretto e `CheckoutScenario` è un tentativo
onesto di applicarlo. La critica non è che lo scenario esista — è che sia stato
modellato come **enumerazione chiusa di tre locali immaginari** invece che come
dato configurabile. `supportsSuspendedBills` e `supportsCoverCharge` sono due
booleani: come campi di `CheckoutConfiguration` servirebbero qualunque locale,
compresi i tre e tutti quelli che non sono stati previsti. Come casi di `enum`
servono esattamente tre, e per aggiungerne un quarto si ricompila il pacchetto.

`CheckoutConfiguration` e `CheckoutPaymentPolicy`, per contro, fanno la cosa
giusta: sono dati, con default sensati, e chiunque può comporne di nuovi.

### B4 — Quindici sezioni in una schermata di cassa

`CheckoutView.body` monta quindici sezioni in una `List`. Dopo i pulsanti di
incasso, scorrendo, il cassiere trova:

- `CheckoutOperatorToolsSection` — stato di lock, note operative, coda di comandi offline;
- `CheckoutRepairSection` — suggerimenti di riparazione;
- `CheckoutReadinessSection` — checklist di saldo e di sospensione;
- `CheckoutEventLogSection` — il log degli eventi di dominio.

Un registratore di cassa che mostra all'operatore la propria coda di
sincronizzazione e il proprio audit trail. Ognuna di queste sezioni è la punta
visibile di uno dei vocabolari di B1: esistono perché il vocabolario esisteva e
andava mostrato da qualche parte.

Vale la pena chiedersi quale di queste un cassiere abbia mai scorso fino in
fondo durante un servizio, e cosa farebbe se ci arrivasse.

### B5 — Una superficie pubblica dimensionata per un integratore assente

339 dichiarazioni `public`: 61 tipi e funzioni di primo livello, più 33 membri
esposti attraverso `public extension CheckoutModel`.

Per due simboli usati.

Il §1 lo mostra e la §E1 va detta subito: **il confine è disegnato bene**. Gli
helper che non devono uscire — `recordLocked`, `emitFiscalReceipt`,
`beginFiscalEmission`, `readSessionState` — sono `internal`, e l'ho verificato
compilando un consumatore esterno vero. Non è sciatteria.

È però una superficie che nessun integratore ha mai esercitato, e la forma di
un'API si scopre sbagliata solo quando qualcuno prova a usarla per qualcosa che
non avevi in mente. `CheckoutOperationalSnapshot` raggruppa nove campi perché si
è previsto che un host li volesse insieme; nessun host l'ha mai chiesto. Il
giorno in cui arriva il secondo consumatore, la probabilità che quei nove campi
siano i nove giusti, raggruppati nel modo giusto, è bassa — e a quel punto sarà
una superficie pubblica da versionare, non una da cambiare.

**Costo:** ogni simbolo pubblico è una promessa. 339 promesse fatte a nessuno,
che diventano vincoli il giorno in cui qualcuno le raccoglie.

---

## 4. §C — Affermazioni che il codice non sostiene

Questo asse esiste perché EMCheckout **si racconta molto**. I commenti non
spiegano solo cosa fa il codice: spiegano perché è stato scritto così, citano
misure, citano normativa. È una qualità rara e il pacchetto ne guadagna. Proprio
per questo le affermazioni portano peso, e due non reggono.

### C1 — La misura che non c'è

[CheckoutScreenState.swift:6](../../Packages/EMCheckout/Sources/EMCheckout/CheckoutScreenState.swift#L6):

> Il motivo è **misurabile**: leggendo `model.capabilities` in cinque punti
> diversi, un solo passaggio di `body` rivalutava `checkoutCapabilities()` **dieci
> volte**, e ogni valutazione ricostruisce la sessione, riscorre i pagamenti e
> alloca l'elenco dei motivi di blocco.

Verificato contro il commit immediatamente precedente a `fc8021b`, quello che
questa struttura dovrebbe aver migliorato: **nessun file di vista leggeva
`model.capabilities`.** Né la `CheckoutView`, né una sola delle sezioni. Le
uniche occorrenze del simbolo stavano in `CheckoutActionRecommendation`,
`CheckoutOperationalSnapshot`, `CheckoutRepairSuggestion` e
`CheckoutModelProjections` — nessuna in un `body`.

I «cinque punti diversi» e le «dieci valutazioni» descrivono uno stato del codice
che nel repository non è mai esistito. `fc8021b` è etichettato `perf(checkout)!`
e ha **introdotto** le sezioni che leggono le proiezioni, insieme allo stato che
le raggruppa: ha risolto un problema che ha portato con sé.

È possibilissimo che le dieci valutazioni siano state osservate in una copia di
lavoro intermedia mai committata, e non ho modo di escluderlo. Ma il commento non
dice «lo abbiamo visto succedere mentre costruivamo questo»: dice *«è
misurabile»*, al presente, a un lettore futuro che non ha modo di verificarlo e
che concluderà che togliere `CheckoutScreenState` fa tornare le dieci
valutazioni.

Da notare: **la struttura in sé è difendibile**. Passare valori invece del
modello `@Observable` rende le sezioni renderizzabili da uno snapshot — preview
senza Supabase, customer display su scena separata, test di sola vista — e quel
motivo è scritto due paragrafi sotto, è vero, ed è verificabile. Il rilievo è
solo che la giustificazione forte è quella, e sopra ce n'è una più forte che non
regge.

### C2 — Il commento che il commit successivo ha smentito

`CheckoutDesignPrimitives.swift`, cancellato in `e0f871e`, spiegava la propria
esistenza così:

> EMCheckout keeps this internal so package consumers do not inherit an extra
> design-system dependency for the core checkout UI.

Lo stesso commit che cancella il file aggiunge `EMDesignSystem` alle dipendenze
del target **e** del target di test. La ragione dichiarata per l'esistenza del
file e la decisione che lo elimina sono in contraddizione diretta: una delle due
era sbagliata, e quella scritta nel codice è quella di cui un lettore si sarebbe
fidato.

Non è un rilievo sulla decisione — adottare il design system è probabilmente
giusto. È un rilievo sul fatto che il commento non è stato trattato come codice:
è rimasto vero fino al giorno in cui non lo era più, senza che nulla protestasse.

---

## 5. §D — I test

101 test in 15 suite, verdi in 0,072 s. `scripts/verify.sh` esegue
`--enable-all-traits`, e il commento che spiega perché è uno dei punti migliori
del repository: senza quel flag le suite dietro trait non fallivano, *sparivano*.

I test sulle corse sono seri. `SuspendingCheckoutStore` sospende davvero su ogni
scrittura, con una motivazione esatta — *«i doppi istantanei nascondono le
corse»* — e i test che ne derivano («Due incassi concorrenti non sfondano il
conto», «Un incasso non passa mentre il POS sta ancora leggendo la carta»)
provano proprietà vere su codice concorrente. Questa è la parte del pacchetto che
mi ha resistito di più.

### D1 — «Cura ogni simbolo pubblico» non vede 32 simboli su 33

`DocCCoverageTests.landingPageCoversPublicCheckoutAPI()` si chiama *«La pagina
principale cura ogni simbolo pubblico»* e cerca le dichiarazioni con:

```swift
/^public (?:struct|enum|final class|actor|protocol|func) ([A-Za-z_][A-Za-z0-9_]*)/
```

Ancorato a inizio riga, con `public` esplicito. I 33 membri dichiarati dentro
blocchi `public extension CheckoutModel` non hanno la parola `public` sulla
propria riga — la ereditano dal blocco — e sono rientrati di quattro spazi.
**Nessuno di loro viene visto.**

Sono questi:

`settle` · `suspend` · `load` · `takeCash` · `takeElectronic` ·
`takeRemainingCash` · `takeRemainingElectronic` · `takeVoucher` · `redeem` ·
`voidLastPayment` · `attachCard` · `attachCustomer` · `addOperatorNote` ·
`enqueueOfflineCommand` · `removeOfflineCommands` · `updateSessionLockStatus` ·
`previewSettlementReceipt` · `previewSuspensionReceipt` · `session` ·
`outstanding` · `capabilities` · `registerSummary` · `settlementReadiness` ·
`suspensionReadiness` · `recoveryActions` · `redeemablePoints` ·
`canVoidLastPayment` · `allowsLocalCheckoutActions` · `emittedFiscalKinds` ·
`courtesyBill` · `sessions` · `capabilityChanges` · `events`

Della pagina principale DocC, un solo simbolo di questi 33 risulta curato:
`CheckoutModel/load()`. Gli altri **32 no**, e il test passa.

Il test è cioè rigoroso esattamente sui tipi di dato — che sono la parte inerte
della superficie — e cieco su **tutto ciò che il pacchetto fa**: battere uno
scontrino, incassare, annullare un pagamento, riscattare punti.

C'è un secondo effetto, più insidioso. Il test rende obbligatorio curare in DocC
ogni nuovo tipo pubblico di primo livello. Aggiungere un tipo comporta
documentarlo; documentarlo lo fa sembrare deliberato. Il risultato è che il
catalogo DocC cresce insieme alla superficie e ne certifica l'intenzionalità, e
il §B non trova nulla che gli si opponga. **Non è un controllo sulla superficie
pubblica: è un cricchetto che gira in una direzione sola.**

### D2 — Ciò che i test non coprono è esattamente A1

101 test, e la sequenza «riscatto riuscito + registrazione fallita» non ne ha
uno. `CheckoutModelDependencyTests.swift` è lungo 743 righe e copre con cura i
fallimenti dell'emissione fiscale — registro che non risponde, RT che emette e
persistenza che cade, riconciliazione. Il fallimento a metà del riscatto punti,
che ha la stessa forma, non c'è.

Non è una lacuna casuale: è la stessa asimmetria del §B. Ciò che è stato
modellato con vocabolari ricchi — il fisco, il recovery — è anche ciò che è stato
testato a fondo. Il riscatto punti non ha un vocabolario, e non ha un test.

---

## 6. §E — Le accuse cadute sotto la prova

### E1 — Il confine `public`/`internal` è corretto

Avevo ipotizzato che i blocchi `public extension CheckoutModel` avessero esposto
per sbaglio gli helper interni, e che `recordLocked` — documentato come
*«assumendo che il lock sia già stato preso»* — fosse chiamabile da fuori,
scavalcando la protezione introdotta da `6fbde08`.

Costruito un pacchetto consumatore esterno vero, con `import EMCheckout` semplice
e nessun `@testable`. Il compilatore ha risposto:

```
'emitFiscalReceipt' is inaccessible due to 'internal' protection level
'recordLocked' is inaccessible due to 'internal' protection level
'readSessionState' is inaccessible due to 'internal' protection level
'originalDocumentForSettlement' is inaccessible due to 'internal' protection level
'beginFiscalEmission' is inaccessible due to 'internal' protection level
'canRecordPayment' is inaccessible due to 'internal' protection level
'record' is inaccessible due to 'internal' protection level
```

Sette su sette. Gli helper stanno in blocchi `extension CheckoutModel` separati e
non pubblici, deliberatamente divisi dai blocchi `public extension`. Il commit
`a4b03f3` — *«superficie pubblica ridotta al contratto deliberato»* — ha fatto
quello che il titolo dice.

### E2 — Il lock del denaro fa quello che promette

`beginExclusiveOperation` viene preso **prima** di quotare l'importo e tenuto per
tutta l'attesa di rete o di terminale. È l'ordine giusto: quotare fuori dal lock
lascerebbe aperta esattamente la finestra che il lock esiste per chiudere. I test
di concorrenza lo verificano con doppi che sospendono davvero.

### E3 — Il formato degli importi non era rotto

Avevo previsto che `Text("Incassa ancora \(amount.formatted()) €")` stampasse i
centesimi grezzi — «4250 €» per un conto da 42,50 €. Sbagliato:
`Money.formatted()` restituisce `"12,50"`
([Money.swift:113](../../Packages/EMHardwareKit/Sources/EMHardwareKit/Money.swift#L113)).
Il passaggio a `EMMoney.testo(cents:)` in `e0f871e` è una correzione di
localizzazione — il simbolo di valuta segue la lingua invece di essere cablato —
non la chiusura di un bug.

---

## 7. §F — Sospetti non dimostrati

Vanno qui perché non ho saputo farli fallire, e un sospetto presentato come
rilievo è esattamente il difetto che questo documento vuole evitare.

### F1 — `voidLastPayment` sembra protetto per coincidenza

La guardia è `lastFiscalEmission == nil, payment.fiscalDocument == nil`. Su un
modello ricostruito da zero su un ordine già fiscalizzato, `lastFiscalEmission` è
`nil` — il modello non ricorda. La protezione resta in piedi solo perché
`stamp_fiscal_document` timbra l'**ultima** riga di pagamento (§A3) e
`payments.last` è la stessa riga.

Due dettagli non correlati che si allineano. Non ho trovato una sequenza che li
disallinei — registrare un pagamento dopo il saldo è già bloccato da
`quotePayment`, che rifiuta quando il residuo è a zero — quindi **oggi non è un
buco**. Ma la guardia non consulta `session.isSettlementFiscalized`, che è il
fatto che vorrebbe davvero conoscere, e il giorno in cui l'ordinamento dei
pagamenti o il timbro cambiano, smette di proteggere in silenzio.

### F2 — I comandi da cassiere ignorano il lock di sessione

`addOperatorNote`, `updateSessionLockStatus` ed `enqueueOfflineCommand` non
chiamano `localCheckoutBlockedFailure()`, che ogni operazione sul denaro invece
consulta. Si possono quindi aggiungere note e accodare comandi su un conto
bloccato da un'altra postazione. Non muove denaro e non ho una sequenza in cui
faccia danno; lo segnalo perché è un'asimmetria non dichiarata in un modello che
altrove è scrupoloso.

---

## 8. Priorità — l'ordine in cui li affronterei

| # | Intervento | Perché prima di altri | Sforzo |
|---|---|---|---|
| 1 | **A1 — riscatto punti** | È l'unico rilievo che sottrae valore a un cliente senza lasciare traccia, e il retry lo moltiplica | S |
| 2 | **A2 — errori grezzi in UI** | Tre righe; rende leggibile l'unico messaggio che conta, e A1 diventa diagnosticabile | XS |
| 3 | **A3 — timbro su una riga sola** | Il dato sbagliato si accumula da adesso: ogni conto in split incassato oggi è già irriconciliabile | S |
| 4 | **D1 — il test DocC che non vede l'API** | Finché passa, certifica una copertura che non c'è, e il cricchetto continua a girare | S |
| 5 | **C1, C2 — le due affermazioni** | Costano una riga ciascuna e riguardano la fiducia in *tutti* gli altri commenti, che è il patrimonio del pacchetto | XS |
| 6 | ~~**B2 — codice morto**~~ | Rilievo sbagliato: i tipi sono esercitati dai test. Resta una decisione da prendere (mancia e sconto manuale sono previsti?), non una cancellazione | — |
| 7 | **B1 — i vocabolari** | Il rilievo più grosso e il meno urgente: non rompe nulla oggi, si paga a ogni regola che cambia. Da affrontare scrivendo prima un `CONTEXT.md` che dica quali di quelle cinque parole sono davvero cinque cose | L |
| 8 | **B3, B4, B5 — scenario, sezioni, superficie** | Dipendono dalla risposta a B1: quanti vocabolari sopravvivono decide quante sezioni e quanti simboli pubblici restano | M |

Le prime tre voci sono le uniche che toccano denaro o dati. Le altre cinque sono
il costo di manutenzione, e il costo di manutenzione si paga solo se il pacchetto
vive a lungo — cosa che, a giudicare dalla cura con cui è scritto il motore
fiscale, è l'intenzione.
