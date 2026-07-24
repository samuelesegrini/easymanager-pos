# WWDC25 + WWDC26 — cosa incorporare in EasyManager

> Catalogo curato delle tecnologie sviluppatore annunciate a **WWDC25 (giugno 2025 → iOS 26 / Xcode 26 / Swift 6.2)** e **WWDC26 (giugno 2026 → iOS 27 / Xcode 27 / Swift 6.4)**, filtrate per un'app POS ristorante SwiftUI iPhone/iPad con backend Supabase e stampanti Epson.
>
> I dettagli WWDC26 provengono da ricerca web live (oltre il knowledge cutoff del modello): verificare contro le sessioni ufficiali Apple prima di farci affidamento in produzione. Link sessione in fondo.

## La decisione che condiziona tutto: deployment target

Oggi il target è **iOS 17.0** (`project.yml` + tutti i `Package.swift`). Quasi tutto qui sotto richiede iOS 26 o 27. Due strade:

- **A — resti su iOS 17**, adotti in modo progressivo con `if #available(iOS 26/27, *)` (Swift 6.4 dà lo shorthand `@available(anyAppleOS 27, *)`). Il restyling **Liquid Glass arriva comunque gratis** ai device iOS 26+ semplicemente ricompilando con l'SDK di Xcode 26, perché è un re-style runtime dei componenti standard (opt-out temporaneo con `UIDesignRequiresCompatibility` in Info.plist). Le *API nuove* (Foundation Models, `glassEffect` su viste custom, reorderable, ecc.) restano dietro `#available`.
- **B — alzi il minimo a iOS 26** (o 27): adotti senza guardie, codice più pulito. Costo: perdi gli utenti su device più vecchi. Per un singolo ristorante con parco device controllato è spesso accettabile.

Raccomandazione: **A per ora** (guardie + Liquid Glass gratuito), valutando B quando l'hardware di sala è tutto iOS 26+.

---

## Se fai solo 5 cose

1. **Foundation Models** — AI on-device gratis e offline. Ricerca menu in linguaggio naturale, descrizioni/traduzioni piatti, riassunti di fine turno, note libere → modificatori d'ordine strutturati. (iOS 26)
2. **App Intents + Siri/Spotlight** — "Nuovo ordine tavolo 5", "Incasso di oggi", "Ristampa ultimo scontrino"; widget incassi/coperti. Un solo modello di dominio serve Siri, Spotlight, Shortcuts e Widget insieme. (iOS 26, esteso iOS 27)
3. **Liquid Glass su EMDesignSystem** — audit del design system per il nuovo materiale (toolbar, tab, sheet, bottoni). (iOS 26)
4. **Tap to Pay on iPhone + Wallet** — incassa contactless senza terminale extra; pass fedeltà ristorante, Create-a-Pass, bill splitting Apple Cash. Core per un POS. (Tap to Pay: iOS 16.4+; Wallet novità: iOS 27)
5. **Approachable Concurrency (Swift 6.2)** — sei già su Swift 6: la modalità "main-actor by default" toglie gran parte dell'attrito `Sendable`/isolamento. Meno codice, non di più.

---

## Catalogo per area

Legenda priorità: 🔴 alta · 🟡 media · ⚪️ situazionale. `[26]` = richiede iOS 26 (WWDC25), `[27]` = iOS 27 (WWDC26).

### Design — modulo `EMDesignSystem`, `App`

| Tech | Cosa / perché per EasyManager | Req |
|---|---|---|
| 🔴 **Liquid Glass** | Nuovo materiale adattivo per toolbar, tab bar, sheet, bottoni. Arriva gratis ricompilando; l'audit serve per le viste custom del design system e per contrasto/accessibilità. Usa `GlassEffectContainer` + `.glassEffect()` per i controlli custom, non ridipingere a mano. | `[26]` |
| 🟡 **Icon Composer** | Nuovo tool icone stratificate (light/dark/clear/tinted) per il look iOS 26. Una passata una tantum. | `[26]` |
| ⚪️ **Raffinamenti Liquid Glass** | WWDC26: contrasto migliore, translucenza personalizzabile, più controlli accessibilità. Segui quando adotti il glass. | `[27]` |

### AI on-device — nuovo, il maggior salto di valore

| Tech | Cosa / perché per EasyManager | Req |
|---|---|---|
| 🔴 **Foundation Models** | LLM Apple on-device via Swift (`@Generable`, guided generation, tool calling, streaming). Offline, privato, gratis. Usi concreti: ricerca menu naturale ("primi senza glutine sotto 12€"), descrizioni/traduzioni piatti multilingua, riassunto incassi/turno in prosa, parsing note libere → modificatori strutturati, suggerimenti upselling. **Caveat**: richiede device Apple Intelligence (iPhone 15 Pro+/iPad M-series); serve fallback quando non disponibile. | `[26]` |
| 🔴 **Foundation Models — novità WWDC26** | Input immagine (fotografi una bolla fornitore / ordine cartaceo → estrai voci); modelli server-side che chiamano **Claude/Gemini con la stessa API Swift** quando l'on-device non basta; **tier gratuito Private Cloud Compute** per dev con <2M download (un singolo ristorante rientra); Dynamic Profiles per workflow multi-agente; framework open source dall'estate 2026. | `[27]` |
| ⚪️ **Core AI** | Framework per girare modelli custom (PyTorch → Apple silicon, compilazione AOT, Instruments dedicati). Serve solo se hai modelli tuoi — probabilmente no. Nota e rimanda. | `[27]` |

### App Intents / Siri / Spotlight / Widget — `EMCore` + `App`

| Tech | Cosa / perché per EasyManager | Req |
|---|---|---|
| 🔴 **App Intents (base WWDC25)** | Esponi azioni e entità del dominio (Ordine, Tavolo, Piatto). Sblocca Siri, Shortcuts, Spotlight e Widget con un solo modello. "Crea ordine tavolo 5", "Incasso di oggi". | `[26]` |
| 🟡 **Entity/Intent schemas → Spotlight semantico** | WWDC26: le entità alimentano l'indice semantico di Spotlight, Siri le mostra con attribuzione all'app; azioni via linguaggio naturale senza frasi predefinite. | `[27]` |
| 🟡 **Widget via App Intents + ExecutionTargets** | WWDC26: widget configurabili con App Intents e dynamic styling; `ExecutionTargets` sceglie il processo (app, estensione, WidgetKit). Widget "coperti/incasso di oggi" in home/lock screen. | `[27]` |
| ⚪️ **View Annotations API** | WWDC26: Siri agisce sul contenuto a schermo in modo conversazionale. | `[27]` |

### iPad & finestre — l'app è `TARGETED_DEVICE_FAMILY 1,2`

| Tech | Cosa / perché per EasyManager | Req |
|---|---|---|
| 🟡 **Nuovo windowing iPadOS 26** | Multi-finestra vero + menu bar. Piantina sala in una finestra, presa comande in un'altra; scorciatoie da menu bar per cassa/stampa. | `[26]` |
| 🟡 **App iPhone ridimensionabili + resize ovunque** | WWDC26: su iOS 27 le app iPhone diventano ridimensionabili; Xcode 27 mette maniglie di resize nelle Live Preview. **Devi testare il resize** — usa size class, non `UIDevice.idiom`. | `[27]` |

### Pagamenti — core POS (oggi deleghi all'hardware)

| Tech | Cosa / perché per EasyManager | Req |
|---|---|---|
| 🔴 **Tap to Pay on iPhone** | Incassi contactless (carta/Apple Pay) **senza terminale aggiuntivo**, solo iPhone. Enorme per un POS. Richiede entitlement, acquirer supportato e regione abilitata (verifica per l'Italia). | iOS 16.4+ |
| 🟡 **Wallet / PassKit — novità iOS 27** | WWDC26 (sessione 209): **Create a Pass**, **Tap to Share** (fedeltà nel gesto tap-to-pay), bill splitting Apple Cash. Tessera fedeltà ristorante nel Wallet, condivisibile col tap. | `[27]` |

### SwiftUI — tutti i moduli UI

| Tech | Cosa / perché per EasyManager | Req |
|---|---|---|
| 🔴 **Container riordinabili (drag-to-reorder)** | WWDC26: reorder nativo in List/Grid/Section. Perfetto per righe ordine, sequenza portate, gestione menu. | `[27]` |
| 🟡 **Swift Charts — Chart3D + grafici** | WWDC25: dashboard incassi/venduto. Cruscotto owner. | `[26]` |
| 🟡 **`TextEditor` rich text (AttributedString)** | WWDC25: note ordine/descrizioni formattate. | `[26]` |
| 🟡 **Toolbar: `ToolbarSpacer`, tab roles (25) + overflow/`visibilityPriority`/`toolbarMinimizeBehavior` (26)** | Toolbar cassa più pulite; azioni critiche (stampa, invio cucina) pinnate, il resto in overflow; barra che si minimizza allo scroll. | `[26]`/`[27]` |
| 🟡 **`AsyncImage` con caching HTTP** | WWDC26: rispetta gli header di cache del server (immagini piatti da Supabase Storage) senza codice extra. | `[27]` |
| 🟡 **Lazy state init per `@Observable`** | WWDC26: stato inizializzato pigramente → viste liste più leggere. Sei già su `@Observable`. | `[27]` |
| ⚪️ **`WebView`/`WebPage`** | WWDC25: web view SwiftUI nativa, se mai incorpori pagine (es. policy, aiuto). | `[26]` |
| ⚪️ **Document API** | WWDC26: `Document` con accesso URL nativo e diffing a snapshot. Utile solo se esporti/gestisci file (es. export report). | `[27]` |

### Linguaggio Swift & concorrenza — tutti i moduli (sei su Swift 6.0)

| Tech | Cosa / perché per EasyManager | Req |
|---|---|---|
| 🔴 **Approachable Concurrency (Swift 6.2)** | "Main-actor by default", `nonisolated`, `@concurrent`: riduce l'attrito `Sendable`/isolamento della migrazione Swift 6 che hai già fatto. Abilita i flag di modulo e semplifica. | Swift 6.2 |
| ⚪️ **`InlineArray` / `Span`** | WWDC25: buffer a costo zero — utile nei path performance-critici (buffer stampa Epson in `EMEpsonEPOS`). Solo se profili un collo di bottiglia. | Swift 6.2 |
| 🟡 **Swift 6.4 quality-of-life** | WWDC26: `anyAppleOS` (shorthand availability, ottimo per l'adozione guardata qui sopra), `await` in `defer`, warning sopprimibili, diagnostica type-checker migliore. | Swift 6.4 |

### Tooling & osservabilità — hai già OSLog/signposts/OpenTelemetry

| Tech | Cosa / perché per EasyManager | Req |
|---|---|---|
| 🟡 **Xcode 27 agentic coding** | WWDC26: agenti che girano test, sistemano crash, localizzano, guidano il simulatore; **provider Anthropic/Claude** oltre a OpenAI/Gemini + Agent Client Protocol. Xcode Cloud fino a 2×. Xcode 27 è Apple-silicon-only, −30% footprint, sync impostazioni iCloud, **Device Hub** al posto del Simulator. | Xcode 27 |
| 🟡 **`#Playground` macro** | WWDC25: playground inline in Xcode per prototipare viste/logica dei pacchetti. | Xcode 26 |
| ⚪️ **SwiftUI Performance Instrument** | WWDC25: strumento dedicato per capire ricomposizioni costose nelle liste ordine/menu. | Xcode 26 |
| ⚪️ **Novità Swift Testing** | Usi già `swift-testing`: attachments ed exit test aggiungono copertura senza XCTest. | — |

### Dati

| Tech | Cosa / perché per EasyManager | Req |
|---|---|---|
| ⚪️ **SwiftData (inheritance, indici, store custom)** | WWDC25. Usi Supabase/PostgREST, non SwiftData. Rilevante solo se vuoi una cache locale offline-first modellata con SwiftData. Altrimenti salta. | `[26]` |

---

## Best practices trasversali

- **Adozione guardata pulita**: incapsula le feature nuove dietro `#available`/`anyAppleOS` in un punto solo per feature, con fallback esplicito. Non spargere guardie ovunque.
- **Liquid Glass**: preferisci componenti e modificatori standard così il glass arriva gratis; per i controlli custom usa `GlassEffectContainer`; **verifica contrasto e accessibilità** (in sala, luce forte). L'opt-out `UIDesignRequiresCompatibility` è temporaneo — non farci affidamento a lungo.
- **Foundation Models**: controlla sempre disponibilità (device Apple Intelligence + OS); usa **guided generation** (`@Generable`) invece di parsare testo libero; streamma per non bloccare la UI; degrada con grazia quando non disponibile. La **privacy on-device è un argomento di vendita** trattando dati clienti.
- **App Intents**: modella il dominio come entità **presto** — un investimento che paga su Siri, Spotlight, Widget e Shortcuts insieme.
- **Concorrenza**: attiva "main actor by default" (Swift 6.2) e isola ai confini (rete, hardware). Meno annotazioni, stessa sicurezza.
- **Resizable**: ragiona in **size class**, mai `UIDevice.current.userInterfaceIdiom`; testa il resize nelle Live Preview (Xcode 27).
- **Accessibilità**: pubblica le **Accessibility Nutrition Labels** sull'App Store (WWDC25) e verifica il design system col nuovo materiale.
- **Pagamenti**: Tap to Pay richiede entitlement + acquirer + regione — **verifica la disponibilità Italia** prima di progettarci sopra.

---

## Sessioni da guardare (fonti)

WWDC26 (verificare — oltre il cutoff del modello):
- Platforms State of the Union — sessione 102
- What's new in SwiftUI — sessione 269
- Discover new capabilities in the App Intents framework — sessione 345
- What's new in Wallet — sessione 209
- Guide: SwiftUI · iPadOS · App Store — developer.apple.com/wwdc26/guides/

WWDC25:
- Build a SwiftUI app with the new design — sessione 323
- Meet the Foundation Models framework
- What's new in Swift (6.2, approachable concurrency)

Link completi e recap nel messaggio della chat.
