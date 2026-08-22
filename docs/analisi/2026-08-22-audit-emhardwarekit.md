# Audit avversariale — EMHardwareKit

**Data:** 22 agosto 2026 · **Ramo:** `refactor-pacchetti` (da `e0f871e`)
**Perimetro:** `EMHardwareKit`, i suoi consumatori e il driver `EMEpsonEPOS`.
**Metodo:** lettura completa dei 16 file sorgente e dei 10 di test, con
l'istruzione di *attaccare* il pacchetto su sei assi — dispatch e contratti,
concorrenza, correttezza sul denaro, confini di pacchetto, onestà delle
affermazioni che il codice fa su se stesso, qualità dei test.

Ogni accusa è stata portata davanti a una prova eseguibile prima di entrare qui:
sette test scritti contro il codice di allora, sette fallimenti. Le ipotesi che
sono morte sotto la prova stanno in **§E**, perché un audit che pubblica solo le
accuse che ha vinto racconta metà del lavoro — e una di quelle era mia, detta ad
alta voce al primo giro. I sospetti che non si sono lasciati dimostrare stanno in
**§F**, separati e dichiarati tali. Cosa cambia davvero in produzione, compreso
il traffico di rete che prima non c'era, sta in **§G**.

---

## Stato degli interventi

| # | Rilievo | Stato |
|---|---|---|
| A1 | I controlli di salute non toccavano l'hardware | **Corretto.** `status()` è un requisito senza default; il driver che non lo dichiara non compila |
| A2 | Il totale di riga fiscale terminava il processo | **Corretto.** L'inizializzatore rifiuta ciò che una RT non rappresenta; `multiplied(by:)` e `sum(_:)` riportano l'overflow |
| A3 | Due stampanti, un identificativo solo | **Corretto.** `id` è un requisito; la registrazione rifiuta i duplicati |
| A4 | La diagnostica non sapeva dire l'indirizzo | **Corretto.** I driver Epson espongono `HardwareEndpoint` |
| A5 | Il flusso dello scanner uccideva il primo lettore | **Corretto.** `codes` da proprietà a `scan()` |
| A6 | Niente serializzava due comandi allo stesso dispositivo | **Corretto.** Corsia per `HardwareDeviceID`, più le sessioni multi-comando |
| B1 | `Money` in un kit hardware | **Corretto.** Pacchetto `EMMoney`, senza dipendenze |
| B2 | La normativa italiana dentro un enum generico | **Corretto.** Pacchetto `EMFiscalIT`; ruoli e capability estendibili |
| B3 | Tre trait che non gatavano niente | **Corretto.** Prodotti `EMHardwareKitTesting` e `EMFiscalITTesting` |
| B4 | Due file-lapide, e un test che li teneva in piedi | **Corretto.** Cancellati; il test ora pretende il contrario |
| B5 | Un ruolo senza contratto | **Corretto.** `CustomerDisplayDevice` esiste |
| B6 | Un sottosistema senza consumatori | **Aperto.** La readiness continua a non avere chiamanti |
| C1 | Due vocabolari per la stessa domanda | **Corretto.** `DeviceHealth` e `checkHealth()` non esistono più |
| D1 | Un commento che descrive male la propria costante | **Corretto.** Riscritto onesto; il tetto è ora un parametro |
| D2 | Una landing DocC che nomina quattro tipi inesistenti | **Corretto** |
| D3 | Una suite cieca sul buco che contava | **Corretto.** I doppi hanno ora la forma del driver vero |
| D4 | Nessuno guardava la documentazione di `EMEpsonEPOS` | **Corretto.** Un test verifica che ogni simbolo linkato esista |

**Cosa non è stato verificato:** niente di tutto questo ha parlato con un
dispositivo Epson vero. Non ce n'è uno raggiungibile da questa macchina. Le prove
sono di compilazione, di dispatch e di concorrenza; il comportamento sul filo con
una RT accesa resta da guardare — e §G dice perché stavolta conta più del solito.

---

## 0. Verdetto in tre righe

Il **modello dei dati era la parte buona**: `Money` in centesimi interi, il
documento commerciale che distingue il non riscosso dal ticket, la trasmissione
telematica che dice «sconosciuto» invece di inventare un «ok». Quel pezzo era
scritto da qualcuno che sapeva cosa stava modellando.

Quello che non teneva era **il contratto fra il kit e i driver**. Tre membri del
protocollo avevano un default, e tutti e tre rispondevano al posto del
dispositivo: l'identificativo dal nome del tipo, l'endpoint `nil`, e lo stato
`.ready`. Il terzo è arrivato in produzione: **il pannello dispositivi ha
riportato «Pronto» per ogni stampante del locale, sempre, senza mandare un
pacchetto.**

Una frase riassume tutto: **il pacchetto aveva un default per ogni domanda a cui
solo il dispositivo poteva rispondere.**

---

## 1. La mappa

| | prima (`e0f871e`) | ora |
|---|---|---|
| Pacchetti | 1 | **3** (`EMMoney`, `EMHardwareKit`, `EMFiscalIT`) |
| File sorgente | 16 | 19 |
| Righe sorgente | 1.477 | 2.048 |
| Righe di test | 590 | **1.113** |
| Dichiarazioni `public` | 183 | 233 |

Chi importava `EMHardwareKit`, e cosa ne usava davvero:

| Consumatore | Simboli toccati |
|---|---|
| `EMInventoryManager` | `ScanDevice` — **e nient'altro** |
| `EMLoyalty` | `Money`, `ScanDevice` |
| `EMOrderTaking` | `Money`, `PrintDocument`, `HardwareHub`, `HardwareIssue` |
| `EMCheckout` | quasi tutto |
| `EMEpsonEPOS` | i protocolli device |
| `EMDesignSystem` | **niente**, di proposito — e con un commento che spiegava perché |

Un modulo di magazzino e uno di fidelizzazione si tiravano dentro il modello del
registratore telematico italiano per avere un protocollo scanner e un wrapper su
`Int`. Il design system, per non farlo, prendeva `cents: Int` e lasciava che ogni
chiamante spacchettasse a mano il tipo del dominio: la purezza si pagava in
sicurezza di tipo, a ogni call site.

---

## A. I rilievi che toccano il lavoro in sala

### A1 — I controlli di salute non toccavano l'hardware

`checkHealth()` era dichiarato **solo** in una `extension` di `HardwareDevice`,
non nel corpo del protocollo. I membri di estensione non dichiarati come
requisito si dispatchano **staticamente**. `HardwareHub.allHealth()` teneva i
driver come `any PrintDevice`, quindi chiamava il default dell'estensione — che
chiamava `status()`, che `EpsonPrintDevice` non implementava, e il cui default
era `.ready`.

L'override vero — quello che fa il POST alla stampante — **non è mai stato
eseguito**. Ridotto all'osso e compilato da solo:

```
tipo concreto     : EPSON: POST sulla rete, stato vero
any HardwareDevice: estensione -> status() = ready (default ottimistico)
```

`HardwareAdminView.swift:110` chiamava `allHealth()`. Il pannello che lo staff
guarda per sapere se la stampante della cucina risponde diceva «Pronto» a
prescindere, senza traffico.

**Correzione.** `status()` è un requisito del protocollo, senza default:
dispatch dinamico, e un driver che non lo implementa **non compila**. La prova
originale non è potuta restare un test — non si scrive un test per il codice che
non si può più scrivere — ed è l'esito migliore possibile.

### A2 — Il totale di riga fiscale terminava il processo

`FiscalReceipt.Line.total` era `unitPrice.cents * quantity`, senza controlli, e
`FiscalReceipt.total` sommava con `+` altrettanto nudo. Un exit test lo ha
mostrato: `expected exit status ".success", but ".signal(SIGTRAP)" was reported`.

Il segnale che la guardia stava nel posto sbagliato c'era già:
`EMOrderTaking` si era scritto un `checkedLineTotal` privato per non arrivarci
mai. La difesa viveva nel chiamante invece che nel tipo che possiede
l'invariante — e bastava un chiamante che non la conoscesse.

**Correzione.** L'inizializzatore della riga è `throws` e rifiuta quantità
negative e totali fuori scala. Il tetto non è inventato: il campo importo di una
RT italiana arriva a 9.999.999,99 €, e sopra quella cifra non c'è un totale
grande, c'è un documento che il dispositivo rifiuta comunque. `Money` ha
`multiplied(by:)` e `sum(_:)` che riportano l'overflow; `+` e `-` restano totali
e trappano, di proposito.

### A3 — Due stampanti, un identificativo solo

Il default di `id` era `HardwareDeviceID(String(describing: Self.self))`.
Cucina e bar rispondevano entrambe `"EpsonPrintDevice"`. Finché l'identificativo
serviva solo a scrivere righe di diagnostica era una bruttura; con la corsia
seriale di A6 sarebbe diventato uno **stallo fra la cucina e il bar**.

**Correzione.** `id` è un requisito senza default, i driver Epson lo derivano
dall'host, e la registrazione rifiuta due dispositivi che dichiarano lo stesso.

### A4 — La diagnostica non sapeva dire l'indirizzo

`EpsonPrintDevice` aveva un `var endpoint: URL?` interno che **non** soddisfaceva
il requisito `endpoint: HardwareEndpoint?`. Vinceva il default `nil`. Il pannello
dispositivi non poteva mostrare a quale indirizzo aveva parlato — che è la prima
cosa che si guarda quando una stampante non risponde.

### A5 — Il flusso dello scanner uccideva il primo lettore

`ScanDevice.codes` era una **proprietà calcolata**, e leggerla accendeva la
fotocamera. `CameraScanDevice` tiene una sola continuation: il secondo accesso la
sovrascriveva e il primo lettore moriva in silenzio.

**Correzione.** `scan()` è un metodo. Una riga che accende una fotocamera deve
somigliare a una chiamata.

### A6 — Niente serializzava due comandi allo stesso dispositivo

L'hub restituiva il driver e si faceva da parte. Due comande spedite insieme alla
stessa TM-88 si intrecciano nel buffer; due scontrini aperti insieme sulla stessa
RT sono peggio. E il chiamante non può rimediare da sé, perché non sa chi altro
tiene lo stesso driver.

**Correzione.** Una corsia per `HardwareDeviceID`. Due test la misurano, e il
secondo esiste per dimostrare che il primo misura qualcosa: senza sessione, gli
stessi sei comandi si mescolano davvero.

Nessuna ripetizione automatica, e non è una dimenticanza: un `notReachable` dopo
un POST **non dice** se la RT ha battuto il documento. Riprovare è il modo in cui
si emette due volte lo stesso scontrino.

---

## B. Confini di pacchetto

**B1 — `Money` in un kit hardware.** Vive ora in `EMMoney`: una struct sopra
Foundation, nessuna dipendenza, pavimento `iOS 17` invece di `iOS 27` — l'unico
pacchetto del repository in cui il pavimento è basso, perché è l'unico in cui
nessuna riga di codice ne giustifica uno alto.

**B2 — La normativa italiana dentro un enum generico.** `HardwareRole` aveva un
caso `fiscal` e `HardwareCapability` quattro casi fiscali. Un `enum` non si
estende da fuori: finché stavano lì, nessun pacchetto driver poteva aggiungere
una categoria di dispositivi — né una bilancia, né un cassetto, né un lettore di
badge. Ora sono struct `RawRepresentable`, e `EMFiscalIT` dichiara le proprie in
casa sua.

**B3 — Tre trait che non gatavano niente.** `HardwareDiagnostics`,
`MockHardware`, `PreviewSupport` erano dichiarati in `Package.swift`, e nei
sorgenti non c'era **un solo `#if`**. Nessun consumatore li abilitava. I mock
finivano compilati in ogni build di release spedita a un locale. Un trait è un
meccanismo di configurazione di build usato per un problema di confine di
prodotto; ora sono prodotti separati, che si vedono nel grafo delle dipendenze e
non si linkano per sbaglio.

**B4 — Due file-lapide.** `Devices.swift` e `HardwareRegistry.swift` contenevano
solo un commento su dove il codice si era spostato. Stavano in piedi perché
`DocCCoverageTests` ne **pretendeva l'esistenza**: è così che una lapide resta al
suo posto, qualcuno ci si appoggia. Il test ora pretende il contrario.

**B5 — Un ruolo senza contratto.** Esistevano `HardwareRole.customerDisplay`, la
capability corrispondente e il requisito di readiness — e nessun protocollo per
pilotare un display. Una casella che la readiness poteva solo dichiarare
mancante. Ora `CustomerDisplayDevice` esiste, col suo mock e le sue sessioni.

**B6 — Un sottosistema senza consumatori. _(aperto)_** `HardwareReadiness`,
`HardwareReadinessEntry`, `HardwareReadinessRequirement` e i due metodi
`readiness(for:)` sono **ventuno dichiarazioni pubbliche, 147 righe, che nessuno
chiama**:
`EMCheckout` ha una `CheckoutReadiness` tutta sua che non consulta l'hub.
Non l'ho cancellato perché la readiness è il posto giusto per la domanda che
pone, e ora che `status()` dice la verità comincia a valere qualcosa. Ma finché
resta senza chiamanti è API che si mantiene senza sapere se serve.

---

## C. Concorrenza e vocabolari

**C1 — Due vocabolari per la stessa domanda.** `DeviceHealth` (ok / guasto) e
`HardwareStatus` (pronto / degradato / non disponibile) rispondevano entrambi a
«come sta questo dispositivo», per strade diverse — e le due strade davano
risposte diverse: `allHealth()` interrogava (o almeno credeva di farlo),
`diagnosticSnapshot()` leggeva lo stato. Ne è rimasto uno, e ha tre casi perché
**degradato è uno stato vero**: una stampante col coperchio aperto ha risposto, e
scrivere «non risponde» manda a controllare la rete invece del coperchio.

Lo stato ora si **osserva**, e osservarlo costa: c'è una cache con finestra
configurabile, perché una RT risponde in secondi e la readiness si ricalcolerebbe
a ogni tocco. Un comando invalida la cache — dopo una stampa il rotolo può essere
finito, e un «pronto» di due secondi fa mentirebbe.

---

## D. Onestà delle affermazioni

**D1 — Un commento che descrive male la propria costante.** `maxTypedCents`
dichiarava di difendere `order_lines.price_override_cents`, «un `int4`». Ma un
`int4` arriva a 2.147.483.647 centesimi e la costante si fermava a 100.000:
ventunmila volte meno. Il tetto era ergonomico — mille euro digitati a mano sono
quasi sempre uno zero di troppo — e la giustificazione tecnica era una
ricostruzione a posteriori. Ora si chiama `handTypedCeiling`, il commento dice la
verità, ed è un **parametro**: chi ha un limite suo lo passa.

**D2 — Una landing DocC che nomina quattro tipi inesistenti.** La pagina
principale di `EMEpsonEPOS` documentava `EpsonReceiptPrinter`,
`EpsonFiscalRegister`, `ReceiptPrinter` e `HardwareError`. Nessuno dei quattro
esiste: i tipi si chiamano `EpsonPrintDevice`, `EpsonFiscalDevice`, `PrintDevice`
e `HardwareIssue`. La documentazione era rimasta a due rinomine fa.

**D4 — Nessuno guardava la documentazione di `EMEpsonEPOS`.** D2 è durato due
rinomine perché quel pacchetto era l'unico senza un test di copertura DocC. Ora
ce l'ha, e verifica la cosa che serviva: che ogni simbolo linkato da un articolo
esista davvero nei sorgenti del modulo.

**D3 — Una suite cieca sul buco che contava.** Quarantuno test passavano, e
passavano onestamente. Il motivo per cui non vedevano A1 è che **ogni doppio
della suite implementava `status()`**: `SpyPrintDevice`, `MockPrintDevice`,
`MockFiscalDevice`, tutti. Nessuno aveva la forma del driver vero — override di
`checkHealth()`, `status()` assente — e quella forma era esattamente l'unica in
cui il bug si manifestava. Ora un doppio modellato su Epson c'è, e i test che ne
derivano sono in `AuditProofTests.swift`.

---

## E. Ipotesi morte sotto la prova

**E1 — «La readiness fa da cancello al checkout».** L'ho detto io, al primo giro
di domande, e non regge: `grep` per `readiness(for:` e `diagnosticSnapshot()`
fuori dal kit restituisce **zero righe**. La readiness mentiva, ma nessuno le
stava chiedendo niente. Il danno vero di A1 è passato tutto da `allHealth()` e
dal pannello dispositivi. La conseguenza non è che il rilievo si ridimensiona —
il default ottimistico era comunque una bomba innescata — ma che la sua portata
in produzione era **un pannello, non un flusso di cassa**. Da qui è nato B6.

**E2 — «`FiscalDevice.issue(_:)` ha lo stesso problema di `checkHealth()`».**
Anche `issue(_:)` vive solo in un'estensione e si dispatcha staticamente. Ma non
ha comportamento da sovrascrivere: smista verso `receipt(_:)` e `refund(_:)`, che
sono requisiti veri e quindi dinamici. Il dispatch statico su un puro smistatore
è innocuo. Resta dov'è, con un commento che dice perché.

**E3 — «`MockScanDevice` fa due flussi indipendenti».** Vero, e irrilevante: su
un mock che rilegge un array in memoria non c'è niente da rompere. Il difetto di
design era reale, ma il danno stava tutto in `CameraScanDevice`, che di
continuation ne tiene una sola. L'accusa era giusta, il capo d'imputazione no.

**E4 — «Il task group di `diagnosticSnapshot()` ha una corsa».** Non ce l'aveva.
Raccoglieva in un array locale dentro il `for await`, e ordinava dopo: corretto
com'era scritto. È sopravvissuto alla riscrittura senza modifiche sostanziali.

---

## F. Sospetti che non si sono lasciati dimostrare

**F1 — Il tetto di 9.999.999,99 €** viene dalla specifica del protocollo Fiscal
ePOS-Print, non da un dispositivo interrogato. Se una RT accettasse importi più
grandi, il tetto sarebbe più stretto del necessario — un rifiuto in cassa dove il
dispositivo avrebbe detto di sì. Non è mai successo e non succederà mai in questo
locale, ma è una costante che vale la pena riverificare prima di pubblicare il
pacchetto.

**F2 — La finestra di cache di due secondi** è un numero scelto, non misurato.
Nessuno ha cronometrato quanto ci mette una FP-81 II a rispondere a un
`displayText`. Se ci mettesse più di due secondi, ogni snapshot diagnostico
pagherebbe il giro pieno.

**F3 — La cancellazione della corsia.** Chi aspetta smette di aspettare, chi sta
scrivendo finisce di scrivere. È la scelta giusta sulla carta — abbandonare un
documento a metà scrittura lascia la RT in uno stato illeggibile — ma non è mai
stata esercitata contro un dispositivo lento vero.

**F4 — Il probe fiscale.** `status()` sul registratore manda un `displayText`
vuoto, ereditato tale e quale dal vecchio `checkHealth()`. Era codice che **non
girava mai**: che sia innocuo su ogni modello di RT è un'assunzione che nessuno
ha verificato, e adesso gira. Vedi G1.

---

## G. Cosa cambia in produzione

**G1 — Traffico di rete che prima non c'era.** È la conseguenza più importante di
tutto l'intervento, e va detta chiara. `status()` adesso **si esegue davvero**:
ogni snapshot diagnostico manda una richiesta a ogni dispositivo registrato —
un documento vuoto senza taglio alla stampante, un `displayText` vuoto alla RT.
Prima erano zero richieste, perché il dispatch statico non ci arrivava mai. La
cache riduce la frequenza; non cambia il fatto che il primo giro dopo
l'aggiornamento è la prima volta che quel codice tocca il filo. **Da guardare con
un dispositivo acceso prima di mandarlo in un locale.**

**G2 — La registrazione può fallire.** Due righe di `devices` che puntano allo
stesso host generano lo stesso `HardwareDeviceID` e la seconda viene rifiutata.
`HardwareComposer` non si ferma: registra il resto e riporta i rifiutati, perché
lasciare un locale senza stampanti per colpa di una riga sbagliata sarebbe peggio
del problema.

**G3 — Costruire una riga fiscale può fallire.** Nove call site sono passati a
`try`. In `ResoView` l'errore arriva a schermo: la quantità la digita l'operatore,
e una quantità fuori scala è una cosa da dire, non da ignorare.

---

## Le prove

`Packages/EMHardwareKit/Tests/EMHardwareKitTests/AuditProofTests.swift` e i suoi
gemelli in `EMFiscalIT`. Sono nate come sette accuse che fallivano; ora sono
regressioni. Se qualcuna torna a fallire, uno dei rilievi di questo documento è
tornato.

Test totali dei tre pacchetti: **65** (32 `EMHardwareKit`, 15 `EMMoney`,
18 `EMFiscalIT`), più 47 in `EMEpsonEPOS` e 131 in `EMCheckout`. Prima
dell'intervento `EMHardwareKit` ne aveva 41, e passavano tutti.
