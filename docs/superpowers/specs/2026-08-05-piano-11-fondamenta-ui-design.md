# Piano 11 — Fondamenta UI

**Stato:** approvato il 5 agosto 2026.

## Obiettivo

Lo stesso stato deve avere lo stesso aspetto in ogni schermata, e ogni schermata
deve essere usabile al buio della cucina, sotto il sole del dehors, con le dita
bagnate e con VoiceOver acceso. Oggi non è così, e non per trascuratezza: manca
il posto dove la regola possa stare scritta una volta sola.

Origine: `docs/analisi/2026-07-30-ipratico-vs-easymanager.md` §E (E1-E7), per
intero. Il piano costruisce i componenti **e** converte tutte le schermate: un
design system che i pacchetti dichiarano e non importano è il difetto che stiamo
correggendo, non un esito accettabile.

## Cosa c'è oggi

Verificato sul codice il 2026-08-05, dopo i Piani 9 e 10:

| | Stato di fatto |
|---|---|
| E1 | `FloorPlanView.swift:73-75` dà `.orange` a occupato e `.blue` a prenotato; la capsula «al passe» alla riga 97 è **anche lei** `.blue`. Un tavolo occupato con piatti pronti mostra arancione e blu insieme, e non si capisce quale sia quale. |
| E2 | **0** occorrenze di `colorScheme` e **0** asset catalog nel repo. I riempimenti stanno a `opacity(0.18)`/`0.25` sopra un colore di sistema. |
| E3 | `EMTheme.tapTargetMinHeight = 56` è usato **solo** da `EMButton`. La riga del KDS — il controllo più toccato del locale — è `.padding(6)` senza altezza minima. Il tastierino PIN è fisso 72×72 e non scala col Dynamic Type. |
| E4 | **0** `sensoryFeedback`. Un solo `AudioServicesPlaySystemSound(1007)`, senza controllo utente e senza annuncio accessibile. |
| E5 | **13** modificatori di accessibilità in 34 view. Il pallino d'attesa del KDS è un `Circle` muto: il lettore lo salta. |
| E6 | **34** punti colorano a mano un testo di stato o d'errore con `.foregroundStyle(.red)`/`.orange`, più sei file con banner di vetro tinto o `alert`. Nessuno di questi si somiglia. |
| E7 | **17** punti antepongono `"€ "` a mano a un `Money.formatted()` che il simbolo non ce l'ha. |

`EMDesignSystem` è 153 righe: `Theme` (12), `EMButton` (52), `PinPadView` (89).
Lo dichiarano **8** pacchetti, lo importano **6 file**.

## Decisioni

### I domini scelgono un ruolo, non un colore

La causa di E1 non è che qualcuno ha sbagliato colore: è che ogni view può
sceglierne uno. Finché la scelta è libera, la si corregge oggi e ricompare al
piano successivo.

`EMDesignSystem` pubblica una tavolozza **chiusa** di sette ruoli semantici. Un
pacchetto di dominio non nomina mai un colore: nomina il significato.

| Ruolo | Significa | Tonalità |
|---|---|---|
| `quiete` | a posto, niente da fare | verde |
| `attesa` | sta accumulando, non ancora un problema | ambra |
| `urgenza` | serve un intervento, o qualcosa è andato storto | rosso |
| `corso` | qualcuno ci sta lavorando adesso | blu |
| `programmato` | è previsto per dopo, non per ora | viola |
| `richiamo` | **chiede un'azione a chi sta guardando, adesso** | magenta |
| `neutro` | concluso, archiviato, nessuna azione | grigio |

`richiamo` è magenta e non arancione di proposito: è l'unico segnale che non
deve mai essere confuso con l'escalation d'attesa (ambra → rosso), quindi sta
lontano da quelle tonalità invece che accanto.

Il tipo pubblico è una struct, non un enum:

```swift
public struct EMStatus: Sendable, Equatable {
    public let role: EMStatusRole      // il colore e la forma vengono da qui
    public let symbol: String          // SF Symbol: lo sceglie il dominio
    public let label: String            // già localizzata da chi la costruisce
    public let priority: Int           // quale vince quando ne valgono due
}
```

Il ruolo possiede **colore e forma**; il simbolo appartiene al singolo stato.
Così `chiuso` e `annullato` condividono il grigio — sono entrambi conclusi, ed è
giusto che si somiglino — ma restano riconoscibili per icona. Ed è questo che
rende vera la regola «il colore non è mai l'unico canale»: chi non distingue i
colori legge la forma e il simbolo, sempre presenti.

Le conversioni (`EMStatus(table:)`, `EMStatus(line:)`, …) stanno nei pacchetti
di dominio. `EMDesignSystem` non dipende da `EMCore` e continua a non dipendere
da niente.

Gli undici vocabolari di stato oggi sparsi in sei pacchetti si mappano così:

| Vocabolario | Casi → ruolo |
|---|---|
| `TableStatus` (derivato) | libero → `quiete`, prenotato → `programmato`, occupato → `corso`, **daServire → `richiamo`** |
| `OrderLineStatus` | inviata → `attesa`, inPreparazione → `corso`, pronta → `richiamo`, servita → `neutro` |
| `WaitLevel` | calmo → `quiete`, attesa → `attesa`, ritardo → `urgenza` |
| `ExpiryLevel` | ok → `quiete`, vicina → `attesa`, scaduta → `urgenza` |
| `ReservationStatus` | attesa → `attesa`, confermata → `programmato`, arrivata → `corso`, noShow → `neutro` |
| `TransmissionStatus` | ok → `quiete`, errore → `urgenza`, sconosciuto → `neutro` |
| `ExternalOrderState` | accepted → `corso`, rejected → `urgenza`, ready → `richiamo` |
| `DeviceHealth` | ok → `quiete`, failing → `urgenza` |
| `OrderStatus` | aperto → `corso`, chiuso → `neutro`, annullato → `neutro` |
| Coda offline | in coda → `attesa` |
| Conto sospeso | sospeso → `attesa` |

Si nota leggendo la tabella che «occupato» smette di essere arancione. Un tavolo
con gente che mangia è servizio normale, non un allarme: è `corso`, blu. Il
segnale caldo resta a chi chiede qualcosa adesso, e a nessun altro.

### Il tavolo con piatti al passe è uno stato, non un badge sopra un altro

Oggi la piastrella disegna «occupato» e poi ci appiccica sopra una capsula
«al passe». Sono due segnali che competono, ed è per questo che il conflitto
cromatico si vedeva.

`daServire` diventa uno **stato a sé, con la priorità più alta**: un tavolo che
ha piatti pronti si legge come `richiamo` e basta, con il conteggio dentro la
piastrella. È la scelta di iPratico (§E1) ed è la lettura giusta — al cameriere
che attraversa la sala serve sapere dove andare, non ripassare la tassonomia.

La precedenza smette di essere una catena di `if` dentro una view:

```swift
// EMFloorPlanManager, testabile senza disegnare niente
daServire (3) > occupato (2) > prenotato (1) > libero (0)
```

### I token sono dato, e il contrasto è un test

`EMColorToken` è una struct con quattro terne sRGB — chiaro, scuro, chiaro ad
alto contrasto, scuro ad alto contrasto — più una conformanza `ShapeStyle` che
risolve dall'ambiente quando c'è da disegnare.

Il motivo di fondo non è l'eleganza: è che `colorSchemeContrast` non è
scrivibile in `EnvironmentValues`, quindi un colore che esce da un asset catalog
**non è verificabile**. Con i valori come dato, il rapporto di contrasto diventa
aritmetica su numeri memorizzati, e gira in `swift test` su macOS come ogni
altro test del repo.

Valori calcolati e verificati (accento su superficie / riempimento con testo
sopra), tutti dentro le bande WCAG:

| Ruolo | chiaro | scuro | chiaro AC | scuro AC |
|---|---|---|---|---|
| `quiete` | `#00A846` | `#009940` | `#008537` | `#00A846` |
| `attesa` | `#C78500` | `#B27700` | `#9E6900` | `#C78500` |
| `urgenza` | `#FF1A00` | `#FF1A00` | `#EB1700` | `#FF1A00` |
| `corso` | `#0077FF` | `#0077FF` | `#0070F0` | `#0077FF` |
| `programmato` | `#9A42FF` | `#8A24FF` | `#7700FF` | `#9A42FF` |
| `richiamo` | `#FF0080` | `#FF0080` | `#E60073` | `#FF0080` |
| `neutro` | `#949494` | `#828282` | `#757575` | `#949494` |

Le soglie che i test impongono, e che sono **bande** e non minimi — un accento a
13:1 su bianco è quasi nero, e in mappa non si legge più come «verde» ma come
«scuro»:

- accento vs superficie: ≥ 3:1 normale, ≥ 4,5:1 in alto contrasto;
- testo dentro il riempimento tinto: ≥ 4,5:1 normale, ≥ 7:1 in alto contrasto;
- **due ruoli qualsiasi distano ≥ 25 ΔE in CIELAB**, in tutte e quattro le varianti.

Quest'ultima è l'invariante che rende E1 impossibile invece che corretto. Va
misurata in CIELAB e non in contrasto WCAG: il contrasto è luminanza, e
direbbe che rosso e magenta sono «identici» solo perché hanno la stessa
luminosità. La coppia oggi più vicina è `corso`/`programmato` a ΔE 46.

I riempimenti a `opacity()` spariscono: sono token propri, perché un'opacità
sopra un colore di sistema dà un risultato diverso a seconda di cosa c'è sotto,
ed è per questo che al buio diventano invisibili.

### Il tocco ha una scala, e la scala segue il testo

Tre misure, non una:

| Scala | Base | Dove |
|---|---|---|
| `compatto` | 44 pt | liste admin, controlli secondari |
| `riga` | 56 pt | righe operative: KDS, comanda, piastrelle |
| `primario` | 72 pt | azioni grosse e irreversibili |

Il modifier `.emTapTarget(.riga)` applica l'altezza **e** `contentShape`. Senza
la seconda, l'area cresce ma la zona sensibile no — è un errore silenzioso e
frequente. La misura passa da `@ScaledMetric`, così cresce col Dynamic Type
invece di tagliare il testo: è il difetto che le preview «Dynamic Type massimo»
di `EMButton` e `PinPadView` già mostrano oggi, senza che nessuno lo corregga.

### Il feedback è un'occasione, non un suono

`EMFeedback` non nomina dispositivi, nomina momenti: `.confermato`,
`.avanzato`, `.irreversibile`, `.errore`, `.richiamo`. Il modifier decide poi
come renderli, e questo conta perché **l'iPad non ha il Taptic Engine**: in
cucina l'aptica non arriva e basta.

Ogni occasione produce, secondo il dispositivo e le impostazioni:

- aptica dove il motore c'è (l'iPhone in sala);
- suono dove non c'è (l'iPad in cucina), a volume proprio;
- una pulsazione visiva, perché in cucina c'è rumore;
- **sempre** un annuncio VoiceOver, che oggi non esiste affatto.

Le impostazioni stanno su `stations` — `sound_enabled`, `haptics_enabled`,
`sound_volume` — così il KDS può suonare e l'iPhone di sala no. È l'unico modo
perché il locale non zittisca il suono abbassando il volume di sistema
dell'iPad, che spegnerebbe anche tutto il resto.

Il volume proprio impone `AVAudioPlayer` con un suono nel bundle al posto di
`AudioServicesPlaySystemSound`, che a volume non si comanda.

`EMDesignSystem` legge le impostazioni da `@Environment(\.emFeedbackSettings)`;
è l'app a comporle dalla riga della postazione. Il pacchetto resta senza
dipendenze.

### Un avviso solo, e il vetro in un posto solo

`EMNotice` con quattro tipi — `errore`, `avviso`, `conferma`, `informazione` —
in due presentazioni: inline dentro una `Form`, o a comparsa in fondo alla
schermata. `conferma` sparisce da sola, `errore` resta finché non lo si toglie.
Ogni avviso annuncia sé stesso a VoiceOver, e può portare un'azione di riparo
(la «Ristampa» di `SalaHomeView` è già questa cosa).

Il Liquid Glass resta **solo** in `PinPadView`. Nel repo ci sono esattamente due
`.glassEffect`, e il secondo — il banner bianco-su-vetro-rosso di
`SalaHomeView.swift:191` — va via: il vetro prende il colore di ciò che ha
sotto, quindi un contrasto garantito sopra non lo si può promettere — che è poi
il motivo per cui abbiamo appena reso il contrasto un test.

### I soldi si scrivono in un posto solo

`EMMoneyText(cents:)` prende centesimi interi, non `Money`: `Money` vive in
`EMHardwareKit`, e farlo entrare qui trascinerebbe l'hardware dentro il design
system. Formatta con `.currency(code: "EUR")`, quindi il simbolo arriva dal
sistema insieme ai separatori giusti, `monospacedDigit` per incolonnare, e
VoiceOver legge «dodici euro e cinquanta» invece di «dodici virgola cinquanta».
I resi portano il segno con il token `urgenza`.

### Il design system diventa obbligatorio, e uno script lo verifica

Un `scripts/check_ui.sh` agganciato a `verify.sh` fallisce la build se ricompare
ciò che questo piano toglie: un colore di sistema nominato in una view fuori da
`EMDesignSystem`, un `"€ "` scritto a mano, un `.glassEffect` fuori dal
tastierino, un `opacity()` su un colore di stato.

È grep, non analisi statica, e ha una lista di eccezioni dichiarate. Non è
elegante ed è esattamente ciò che serve: senza, fra due piani siamo daccapo. Sta
fuori da `EM_IT=1` perché non gli serve il database.

## Il seam con i pacchetti di dominio

`EMDesignSystem` continua a non dipendere da nulla. Le informazioni entrano
dall'ambiente (impostazioni di feedback) o dai parametri (`EMStatus` costruita
dal dominio). I pacchetti di dominio non si importano fra loro, come sempre:
`EMFloorPlanManager` costruisce `EMStatus(table:)`, `EMKitchenDisplay` costruisce
`EMStatus(line:)`, e nessuno dei due sa dell'altro.

`WaitLevel+Color.swift` e `ExpiryLevel+Color.swift` spariscono: diventano
`WaitLevel+Status.swift` e `ExpiryLevel+Status.swift`, che restituiscono un
ruolo invece di un `Color`.

## Sicurezza

Il piano non tocca dati né permessi, con una sola eccezione: le tre colonne
nuove su `stations`. Sono preferenze di presentazione, leggibili da ogni
postazione e scrivibili solo da admin, come tutto il resto di `stations`. Nessun
dato personale, nessun importo, nessuna nuova superficie di scrittura.

## Verifica

Quattro livelli, tutti automatici:

1. **Tavolozza** (`swift test`, EMDesignSystem): contrasti dentro le bande su 4
   varianti × 7 ruoli, e ΔE ≥ 25 fra ogni coppia di ruoli. È la stessa
   aritmetica con cui i valori qui sopra sono stati scelti.
2. **Vocabolari** (`swift test`, per pacchetto di dominio): ogni caso mappa a un
   ruolo, i simboli dentro un vocabolario sono distinti, e la precedenza dei
   tavoli è provata sui casi che oggi collidono — occupato **e** al passe.
3. **Lint** (`scripts/check_ui.sh`): nessuna regressione ai colori nudi, agli
   euro a mano, al vetro sparso.
4. **Preview** per ogni componente in quattro contesti — chiaro, scuro, alto
   contrasto, Dynamic Type massimo. Non sono un test, ma sono il posto dove si
   vede se una cosa sta nello schermo.

Il migration harness `scripts/check_feedback_db.sh` verifica che le colonne nuove
abbiano i default giusti, che il vincolo sul volume morda, e che
`set_my_station_feedback` tocchi soltanto la riga di chi chiama — l'unica parte
di quella migrazione dove si può sbagliare qualcosa di serio.

## Non obiettivi

- **Nessuna nuova funzione di dominio.** Non si aggiungono schermate, non si
  cambia cosa fa l'app. Se una conversione scopre un difetto funzionale, si
  annota e si lascia al piano che lo riguarda.
- **La tavolozza non è configurabile per locale.** Le regole di dominio in
  questo progetto si progettano come dato, ma un contrasto garantito su colori
  che l'utente sceglie non si può garantire: sarebbe una promessa falsa. Se un
  giorno servirà un colore d'insegna, andrà dove non porta significato.
- **Niente libreria di snapshot testing.** Aggiungerebbe la prima dipendenza
  esterna del repo per verificare pixel che cambiano a ogni versione di iOS. I
  test sui dati provano ciò che conta davvero, cioè i rapporti.
- **Il rapporto Z e i driver non-Epson restano al Piano 12**, la reportistica
  del titolare (§F2) al piano che la riguarda.
