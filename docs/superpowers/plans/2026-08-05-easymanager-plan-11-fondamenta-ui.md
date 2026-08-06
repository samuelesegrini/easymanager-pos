# Fondamenta UI (Piano 11) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Lo stesso stato ha lo stesso aspetto in ogni schermata, e ogni schermata resta usabile al buio della cucina, sotto il sole del dehors, con le dita bagnate e con VoiceOver acceso.

**Architecture:** `EMDesignSystem` pubblica una tavolozza **chiusa** di sette ruoli semantici; i pacchetti di dominio non nominano mai un colore, nominano un significato. I token sono dato — quattro terne sRGB per variante — non un asset catalog, perché `colorSchemeContrast` non è scrivibile in `EnvironmentValues` e un colore che esce da un catalogo non si può verificare: come dato, il contrasto diventa aritmetica che `swift test` esegue su macOS. Il pacchetto resta senza dipendenze: le conversioni (`EMStatus(table:)`) vivono nei domini, le impostazioni arrivano dall'ambiente. Uno script di lint tiene la conversione fatta invece di lasciarla marcire.

**Tech Stack:** SwiftUI, Swift 6 strict concurrency, Swift Testing, Supabase (Postgres + RLS + RPC), XcodeGen, harness DB in bash+psql via container Docker.

Spec: `docs/superpowers/specs/2026-08-05-piano-11-fondamenta-ui-design.md`.

## Global Constraints

- Swift 6, `SWIFT_APPROACHABLE_CONCURRENCY: YES`, strict concurrency: ogni tipo condiviso è `Sendable`.
- **`EMDesignSystem` non acquisisce dipendenze.** Non importa `EMCore`, non importa `EMHardwareKit`, non ha risorse. Ciò che serve entra da parametri o dall'ambiente. Se una task sembra chiedere il contrario, la task è sbagliata.
- I feature package **non si importano tra loro**: comunicano solo attraverso i dati di `EMCore`. L'app è l'unico compositore (spec §4).
- I test dei pacchetti girano con `swift test` **su macOS**: niente `UIKit`, niente `UIColor`, niente API solo-iOS nel codice non racchiuso in `#if canImport(UIKit)`.
- Testi UI in italiano nei cataloghi `.xcstrings` del pacchetto (`bundle: .module` fuori dal target app).
- Denaro sempre in **centesimi interi** (`Int`), mai `Double`.
- Migrazioni numerate progressive in `supabase/migrations/`, **mai** modificare una migrazione già applicata.
- Ogni migrazione con logica ha un harness `scripts/check_*_db.sh` agganciato a `scripts/verify.sh` sotto `EM_IT=1`.
- Commit frequenti, messaggio in italiano, formato `tipo(ambito): descrizione`.
- **Nessuna funzione di dominio nuova.** Se una conversione scopre un difetto funzionale, si annota nel messaggio di commit e si lascia al piano che lo riguarda.

## Ordine di esecuzione

- **Parte A (Task 1-8) — il pacchetto.** Nessuna schermata cambia aspetto. Alla fine `EMDesignSystem` ha tutto, e il lint della Task 8 dichiara in una allowlist ogni file non ancora convertito.
- **Parte B (Task 9-11) — i vocabolari.** Gli undici enum di stato imparano il proprio ruolo. Ancora nessuna view toccata.
- **Parte C (Task 12-20) — la conversione**, area per area. **Ogni task di questa parte cancella le proprie righe dall'allowlist del lint.** Quando l'allowlist è vuota, la conversione è finita — e non è un'opinione, è `verify.sh` che passa.
- **Task 21 — la chiusura.**

Le Parti A e B non hanno dipendenze reciproche oltre l'ordine dei tipi. La Parte C dipende da entrambe. Dentro la Parte C le task sono indipendenti fra loro: se serve spezzare la consegna, si spedisce a qualunque punto, con l'allowlist che dice esattamente cosa manca.

---

# Parte A — il pacchetto

### Task 1: `EMColorToken` e la tavolozza, con il contrasto come test

Il cuore del piano. Un token è **dato**: quattro terne sRGB, una per variante. La conformanza `ShapeStyle` serve solo al momento di disegnare; tutto il resto — e in particolare la verifica — lavora sui numeri.

I valori qui sotto non sono scelti a occhio: sono il risultato di una ricerca vincolata, e i test di questa task sono la stessa aritmetica che li ha prodotti.

**Files:**
- Create: `Packages/EMDesignSystem/Sources/EMDesignSystem/EMColorToken.swift`
- Create: `Packages/EMDesignSystem/Sources/EMDesignSystem/EMPalette.swift`
- Create: `Packages/EMDesignSystem/Tests/EMDesignSystemTests/PaletteTests.swift`

**Interfaces:**
- Produces:
  - `struct EMColorToken.RGB { let red, green, blue: Double }` con `relativeLuminance: Double`, `func contrastRatio(to:) -> Double`, `var lab: (l: Double, a: Double, b: Double)`, `func deltaE(to:) -> Double`, `var chroma: Double`
  - `struct EMColorToken: Sendable, Equatable, ShapeStyle` con `chiaro/scuro/chiaroAltoContrasto/scuroAltoContrasto: RGB`, `func rgb(scheme:contrast:) -> RGB`, `func color(scheme:contrast:) -> Color`
  - `enum EMPalette` con `superficie`, `suFondo` e, per ogni ruolo, `accento(_:)` e `fondo(_:)`

- [ ] **Step 1: Scrivi il test della matematica del colore**

Prima i mattoni: senza questi, i test della tavolozza misurerebbero sé stessi. I valori attesi sono quelli canonici WCAG — bianco su nero è esattamente 21:1, e la luminanza relativa del bianco è 1.

```swift
// Packages/EMDesignSystem/Tests/EMDesignSystemTests/PaletteTests.swift
import Testing
import SwiftUI
@testable import EMDesignSystem

/// La matematica su cui poggia ogni garanzia di questo pacchetto.
///
/// Se sbaglia qui, i test della tavolozza passano misurando la cosa sbagliata:
/// per questo i valori attesi sono le costanti note della specifica WCAG e non
/// numeri ricavati dal nostro stesso codice.
struct ColorMathTests {
    @Test func whiteOnBlackIsTheCanonicalMaximum() {
        let bianco = EMColorToken.RGB(red: 1, green: 1, blue: 1)
        let nero = EMColorToken.RGB(red: 0, green: 0, blue: 0)
        #expect(abs(bianco.relativeLuminance - 1.0) < 0.0001)
        #expect(abs(nero.relativeLuminance - 0.0) < 0.0001)
        #expect(abs(bianco.contrastRatio(to: nero) - 21.0) < 0.01)
    }

    @Test func contrastIsSymmetric() {
        let a = EMColorToken.RGB(red: 0.2, green: 0.6, blue: 0.9)
        let b = EMColorToken.RGB(red: 0.95, green: 0.95, blue: 0.9)
        #expect(abs(a.contrastRatio(to: b) - b.contrastRatio(to: a)) < 0.0001)
    }

    @Test func aColorHasNoDistanceFromItself() {
        let c = EMColorToken.RGB(red: 0.4, green: 0.1, blue: 0.7)
        #expect(c.deltaE(to: c) < 0.0001)
    }

    // Il grigio non ha tinta: e' l'unico controllo che distingue una cromaticita'
    // vera da un numero qualsiasi, ed e' la ragione per cui `neutro` e' esente
    // dal pavimento di cromaticita' della tavolozza.
    @Test func greyHasNoChroma() {
        #expect(EMColorToken.RGB(red: 0.5, green: 0.5, blue: 0.5).chroma < 1.0)
        #expect(EMColorToken.RGB(red: 1, green: 0, blue: 0).chroma > 50.0)
    }
}
```

- [ ] **Step 2: Esegui il test e verifica che fallisca**

Run: `cd Packages/EMDesignSystem && swift test`
Expected: FAIL con `cannot find 'EMColorToken' in scope`.

- [ ] **Step 3: Scrivi `EMColorToken`**

```swift
// Packages/EMDesignSystem/Sources/EMDesignSystem/EMColorToken.swift
import SwiftUI

/// Un colore del design system, come **dato**: un valore per ciascuna delle
/// quattro combinazioni di tema e contrasto che il sistema può presentare.
///
/// Non è un asset catalog per una ragione precisa: `colorSchemeContrast` non è
/// scrivibile in `EnvironmentValues`, quindi un colore che esce da un catalogo
/// non si può interrogare in un test, e la variante ad alto contrasto resterebbe
/// una dichiarazione senza prova. Qui i valori sono numeri, e il rapporto di
/// contrasto è aritmetica che gira in `swift test`.
///
/// Conforma a `ShapeStyle`: si usa direttamente come `.foregroundStyle(token)` o
/// `.fill(token)`, e la risoluzione dall'ambiente avviene al momento di disegnare.
public struct EMColorToken: Sendable, Equatable {
    /// Una terna sRGB in scala 0-1, senza opacità.
    public struct RGB: Sendable, Equatable {
        public let red: Double
        public let green: Double
        public let blue: Double

        public init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        /// Il canale linearizzato, come lo definisce la specifica WCAG.
        private static func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }

        /// La luminanza relativa WCAG: 0 per il nero, 1 per il bianco.
        public var relativeLuminance: Double {
            0.2126 * Self.linear(red) + 0.7152 * Self.linear(green) + 0.0722 * Self.linear(blue)
        }

        /// Il rapporto di contrasto WCAG fra due colori, da 1:1 a 21:1.
        ///
        /// Misura **luminanza**, non tinta: due colori di tinta diversa e uguale
        /// chiarezza — rosso e magenta, per dire — danno 1:1. Per sapere se due
        /// colori si distinguono serve ``deltaE(to:)``.
        public func contrastRatio(to other: RGB) -> Double {
            let a = relativeLuminance, b = other.relativeLuminance
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }

        /// Le coordinate CIELAB (bianco di riferimento D65).
        public var lab: (l: Double, a: Double, b: Double) {
            let rl = Self.linear(red), gl = Self.linear(green), bl = Self.linear(blue)
            let x = rl * 0.4124 + gl * 0.3576 + bl * 0.1805
            let y = rl * 0.2126 + gl * 0.7152 + bl * 0.0722
            let z = rl * 0.0193 + gl * 0.1192 + bl * 0.9505
            func f(_ t: Double) -> Double {
                t > 0.008856 ? pow(t, 1.0 / 3.0) : (7.787 * t) + (16.0 / 116.0)
            }
            let fx = f(x / 0.95047), fy = f(y / 1.0), fz = f(z / 1.08883)
            return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
        }

        /// Quanto il colore è *colorato*: 0 per ogni grigio.
        public var chroma: Double {
            let l = lab
            return (l.a * l.a + l.b * l.b).squareRoot()
        }

        /// La distanza percettiva fra due colori (ΔE76 in CIELAB).
        ///
        /// È la misura giusta per «questi due si distinguono?», mentre
        /// ``contrastRatio(to:)`` risponde a «questo si legge sopra quello?».
        public func deltaE(to other: RGB) -> Double {
            let a = lab, b = other.lab
            let dl = a.l - b.l, da = a.a - b.a, db = a.b - b.b
            return (dl * dl + da * da + db * db).squareRoot()
        }

        /// Il colore SwiftUI corrispondente.
        public var color: Color {
            Color(.sRGB, red: red, green: green, blue: blue, opacity: 1)
        }
    }

    public let chiaro: RGB
    public let scuro: RGB
    public let chiaroAltoContrasto: RGB
    public let scuroAltoContrasto: RGB

    public init(chiaro: RGB, scuro: RGB, chiaroAltoContrasto: RGB, scuroAltoContrasto: RGB) {
        self.chiaro = chiaro
        self.scuro = scuro
        self.chiaroAltoContrasto = chiaroAltoContrasto
        self.scuroAltoContrasto = scuroAltoContrasto
    }

    /// Tutte e quattro le varianti, nell'ordine chiaro, scuro, chiaro AC, scuro AC.
    /// Comoda ai test, che devono attraversarle tutte senza dimenticarne una.
    public var tutteLeVarianti: [RGB] {
        [chiaro, scuro, chiaroAltoContrasto, scuroAltoContrasto]
    }

    /// La terna da usare per una data combinazione di tema e contrasto.
    public func rgb(scheme: ColorScheme, contrast: ColorSchemeContrast) -> RGB {
        switch (scheme, contrast) {
        case (.dark, .increased): scuroAltoContrasto
        case (.dark, _): scuro
        case (_, .increased): chiaroAltoContrasto
        default: chiaro
        }
    }

    /// Il colore SwiftUI per una data combinazione di tema e contrasto.
    public func color(scheme: ColorScheme, contrast: ColorSchemeContrast) -> Color {
        rgb(scheme: scheme, contrast: contrast).color
    }
}

extension EMColorToken: ShapeStyle {
    public func resolve(in environment: EnvironmentValues) -> Color {
        color(scheme: environment.colorScheme, contrast: environment.colorSchemeContrast)
    }
}
```

- [ ] **Step 4: Esegui i test della matematica**

Run: `cd Packages/EMDesignSystem && swift test --filter ColorMathTests`
Expected: PASS, 4 test.

- [ ] **Step 5: Scrivi il test della tavolozza**

Questi sono i vincoli veri: sono ciò che rende E1 impossibile invece che corretto una volta.

```swift
// Packages/EMDesignSystem/Tests/EMDesignSystemTests/PaletteTests.swift  (in coda)

/// Le garanzie della tavolozza, provate sui valori memorizzati.
///
/// Un pavimento di contrasto è una regola di accessibilità; un pavimento di
/// cromaticità è ciò che impedisce di «risolvere» un contrasto scarso spingendo
/// il colore verso il nero, dove smette di leggersi come una tinta e diventa
/// soltanto scuro.
struct PaletteTests {
    /// Le quattro varianti nell'ordine di ``EMColorToken/tutteLeVarianti``.
    private let nomi = ["chiaro", "scuro", "chiaro AC", "scuro AC"]
    /// Accento sopra la superficie: 3:1 (elemento non testuale), 4,5:1 in alto contrasto.
    private let pavimentoAccento = [3.0, 3.0, 4.5, 4.5]
    /// Testo dentro il riempimento tinto: 4,5:1, 7:1 in alto contrasto.
    private let pavimentoFondo = [4.5, 4.5, 7.0, 7.0]

    @Test func everyAccentReadsAgainstItsSurface() {
        for ruolo in EMStatusRole.allCases {
            let accento = EMPalette.accento(ruolo).tutteLeVarianti
            let superficie = EMPalette.superficie.tutteLeVarianti
            for i in 0..<4 {
                let r = accento[i].contrastRatio(to: superficie[i])
                #expect(r >= pavimentoAccento[i],
                        "\(ruolo) \(nomi[i]): \(r) sotto \(pavimentoAccento[i])")
            }
        }
    }

    @Test func textStaysReadableInsideEveryTintedFill() {
        for ruolo in EMStatusRole.allCases {
            let fondo = EMPalette.fondo(ruolo).tutteLeVarianti
            let testo = EMPalette.suFondo.tutteLeVarianti
            for i in 0..<4 {
                let r = fondo[i].contrastRatio(to: testo[i])
                #expect(r >= pavimentoFondo[i],
                        "\(ruolo) \(nomi[i]): \(r) sotto \(pavimentoFondo[i])")
            }
        }
    }

    /// L'invariante che chiude E1 per sempre: due ruoli non si somigliano mai.
    ///
    /// Va misurata in CIELAB e non in contrasto WCAG. Il contrasto è luminanza, e
    /// direbbe che `urgenza` e `richiamo` sono identici solo perché rosso e
    /// magenta hanno la stessa chiarezza — che è esattamente il tipo di errore
    /// che questo test esiste per impedire.
    @Test func noTwoRolesLookAlike() {
        let ruoli = EMStatusRole.allCases
        for i in 0..<4 {
            for a in 0..<ruoli.count {
                for b in (a + 1)..<ruoli.count {
                    let d = EMPalette.accento(ruoli[a]).tutteLeVarianti[i]
                        .deltaE(to: EMPalette.accento(ruoli[b]).tutteLeVarianti[i])
                    #expect(d >= 25.0,
                            "\(ruoli[a])/\(ruoli[b]) \(nomi[i]): ΔE \(d) sotto 25")
                }
            }
        }
    }

    @Test func chromaticRolesActuallyLookLikeAColour() {
        for ruolo in EMStatusRole.allCases where ruolo != .neutro {
            for (i, rgb) in EMPalette.accento(ruolo).tutteLeVarianti.enumerated() {
                #expect(rgb.chroma >= 45.0, "\(ruolo) \(nomi[i]): cromaticità \(rgb.chroma)")
            }
        }
    }

    @Test func greyIsTheOnlyGrey() {
        for rgb in EMPalette.accento(.neutro).tutteLeVarianti {
            #expect(rgb.chroma < 1.0)
        }
    }
}
```

- [ ] **Step 6: Esegui e verifica che fallisca**

Run: `cd Packages/EMDesignSystem && swift test --filter PaletteTests`
Expected: FAIL con `cannot find 'EMPalette' in scope` e `cannot find 'EMStatusRole' in scope`.

- [ ] **Step 7: Scrivi `EMStatusRole` e `EMPalette`**

`EMStatusRole` nasce qui perché la tavolozza è indicizzata sui ruoli; il resto del tipo di stato arriva nella Task 2.

```swift
// Packages/EMDesignSystem/Sources/EMDesignSystem/EMPalette.swift
import SwiftUI

/// I sette significati che il design system sa esprimere.
///
/// Un pacchetto di dominio non nomina mai un colore: nomina uno di questi. È
/// l'insieme **chiuso** che rende impossibile il difetto per cui due cose
/// diverse finivano dello stesso colore nella stessa schermata.
public enum EMStatusRole: String, Sendable, CaseIterable, Codable {
    /// A posto, niente da fare: tavolo libero, in tempo, invio riuscito.
    case quiete
    /// Sta accumulando, non ancora un problema: attesa che cresce, scadenza vicina.
    case attesa
    /// Serve un intervento, o qualcosa è andato storto.
    case urgenza
    /// Qualcuno ci sta lavorando adesso.
    case corso
    /// È previsto per dopo, non per ora.
    case programmato
    /// **Chiede un'azione a chi sta guardando, adesso.**
    ///
    /// È magenta e non arancione di proposito: deve stare lontano
    /// dall'escalation d'attesa (ambra → rosso), non accanto.
    case richiamo
    /// Concluso, archiviato, nessuna azione possibile.
    case neutro
}

/// I valori della tavolozza.
///
/// Non sono scelti a occhio: escono da una ricerca vincolata a stare dentro le
/// bande WCAG su tutte e quattro le varianti, restando abbastanza cromatici da
/// leggersi come tinte. `PaletteTests` è la stessa aritmetica che li ha prodotti,
/// quindi cambiare un valore a mano senza rifare i conti rompe la build.
public enum EMPalette {
    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> EMColorToken.RGB {
        EMColorToken.RGB(red: r, green: g, blue: b)
    }

    /// Lo sfondo di pagina su cui gli accenti devono staccare.
    public static let superficie = EMColorToken(
        chiaro: rgb(1.000, 1.000, 1.000),
        scuro: rgb(0.110, 0.110, 0.118),
        chiaroAltoContrasto: rgb(1.000, 1.000, 1.000),
        scuroAltoContrasto: rgb(0.000, 0.000, 0.000))

    /// Il testo disegnato dentro un riempimento tinto.
    public static let suFondo = EMColorToken(
        chiaro: rgb(0.110, 0.110, 0.118),
        scuro: rgb(1.000, 1.000, 1.000),
        chiaroAltoContrasto: rgb(0.000, 0.000, 0.000),
        scuroAltoContrasto: rgb(1.000, 1.000, 1.000))

    /// Il colore del segno: bordo, simbolo, pallino.
    public static func accento(_ role: EMStatusRole) -> EMColorToken {
        switch role {
        case .quiete: EMColorToken(
            chiaro: rgb(0.000, 0.659, 0.275), scuro: rgb(0.000, 0.600, 0.251),
            chiaroAltoContrasto: rgb(0.000, 0.522, 0.216),
            scuroAltoContrasto: rgb(0.000, 0.659, 0.275))
        case .attesa: EMColorToken(
            chiaro: rgb(0.780, 0.522, 0.000), scuro: rgb(0.698, 0.467, 0.000),
            chiaroAltoContrasto: rgb(0.620, 0.412, 0.000),
            scuroAltoContrasto: rgb(0.780, 0.522, 0.000))
        case .urgenza: EMColorToken(
            chiaro: rgb(1.000, 0.102, 0.000), scuro: rgb(1.000, 0.102, 0.000),
            chiaroAltoContrasto: rgb(0.922, 0.090, 0.000),
            scuroAltoContrasto: rgb(1.000, 0.102, 0.000))
        case .corso: EMColorToken(
            chiaro: rgb(0.000, 0.467, 1.000), scuro: rgb(0.000, 0.467, 1.000),
            chiaroAltoContrasto: rgb(0.000, 0.439, 0.941),
            scuroAltoContrasto: rgb(0.000, 0.467, 1.000))
        case .programmato: EMColorToken(
            chiaro: rgb(0.604, 0.259, 1.000), scuro: rgb(0.541, 0.141, 1.000),
            chiaroAltoContrasto: rgb(0.467, 0.000, 1.000),
            scuroAltoContrasto: rgb(0.604, 0.259, 1.000))
        case .richiamo: EMColorToken(
            chiaro: rgb(1.000, 0.000, 0.502), scuro: rgb(1.000, 0.000, 0.502),
            chiaroAltoContrasto: rgb(0.902, 0.000, 0.451),
            scuroAltoContrasto: rgb(1.000, 0.000, 0.502))
        case .neutro: EMColorToken(
            chiaro: rgb(0.580, 0.580, 0.580), scuro: rgb(0.510, 0.510, 0.510),
            chiaroAltoContrasto: rgb(0.459, 0.459, 0.459),
            scuroAltoContrasto: rgb(0.580, 0.580, 0.580))
        }
    }

    /// Il riempimento tinto dietro il testo.
    ///
    /// È un token proprio e non un `opacity()` sull'accento: un'opacità dà un
    /// risultato diverso a seconda di cosa ha sotto, ed è per questo che al buio
    /// i riempimenti a `opacity(0.18)` diventavano invisibili. Le varianti ad
    /// alto contrasto ripetono il valore base perché è il **testo** a cambiare,
    /// non il fondo.
    public static func fondo(_ role: EMStatusRole) -> EMColorToken {
        func coppia(_ c: EMColorToken.RGB, _ s: EMColorToken.RGB) -> EMColorToken {
            EMColorToken(chiaro: c, scuro: s, chiaroAltoContrasto: c, scuroAltoContrasto: s)
        }
        // `return` esplicito, e serve: il ritorno implicito di uno switch-espressione
        // vale solo se lo switch è l'**unica** istruzione del corpo (SE-0380), e qui
        // sopra c'è `coppia`. In `accento(_:)` lo switch è da solo e il return non serve.
        return switch role {
        case .quiete: coppia(rgb(0.933, 0.988, 0.957), rgb(0.020, 0.102, 0.055))
        case .attesa: coppia(rgb(0.988, 0.969, 0.933), rgb(0.102, 0.075, 0.020))
        case .urgenza: coppia(rgb(0.988, 0.937, 0.933), rgb(0.102, 0.027, 0.020))
        case .corso: coppia(rgb(0.933, 0.957, 0.988), rgb(0.020, 0.059, 0.102))
        case .programmato: coppia(rgb(0.957, 0.933, 0.988), rgb(0.059, 0.020, 0.102))
        case .richiamo: coppia(rgb(0.988, 0.933, 0.961), rgb(0.102, 0.020, 0.059))
        case .neutro: coppia(rgb(0.961, 0.961, 0.961), rgb(0.059, 0.059, 0.059))
        }
    }
}
```

- [ ] **Step 8: Esegui tutti i test del pacchetto**

Run: `cd Packages/EMDesignSystem && swift test`
Expected: PASS. `PaletteTests` esegue 4 varianti × 7 ruoli sui contrasti e 4 × 21 coppie sul ΔE.

- [ ] **Step 9: Commit**

```bash
git add Packages/EMDesignSystem/Sources/EMDesignSystem/EMColorToken.swift \
        Packages/EMDesignSystem/Sources/EMDesignSystem/EMPalette.swift \
        Packages/EMDesignSystem/Tests/EMDesignSystemTests/PaletteTests.swift
git commit -m "feat(design): i colori sono dato, e il contrasto e' un test che gira"
```

---

### Task 2: `EMStatus` e `EMStatusBadge`

Il ruolo possiede colore e forma; il **simbolo appartiene allo stato**. È questa divisione che permette a `chiuso` e `annullato` di condividere il grigio — sono entrambi conclusi, ed è giusto che si somiglino — restando distinguibili per icona. Ed è ciò che rende vera la regola per cui il colore non è mai l'unico canale.

**Files:**
- Create: `Packages/EMDesignSystem/Sources/EMDesignSystem/EMStatus.swift`
- Create: `Packages/EMDesignSystem/Sources/EMDesignSystem/EMStatusBadge.swift`
- Create: `Packages/EMDesignSystem/Tests/EMDesignSystemTests/StatusTests.swift`
- Modify: `Packages/EMDesignSystem/Sources/EMDesignSystem/EMPalette.swift` (aggiunta di `forma(_:)`)

**Interfaces:**
- Consumes: `EMStatusRole`, `EMPalette`, `EMColorToken` (Task 1)
- Produces:
  - `struct EMStatus: Sendable, Equatable, Identifiable` con `role: EMStatusRole`, `symbol: String`, `label: String` (già localizzata da chi costruisce), `priority: Int`, e `init(role:symbol:label:priority:)`
  - `static func EMStatus.piuUrgente(_ statuses: [EMStatus]) -> EMStatus?`
  - `enum EMStatusShape: Sendable, CaseIterable` e `EMPalette.forma(_:) -> EMStatusShape`
  - `struct EMStatusBadge: View` con `init(_ status: EMStatus, size: Size = .riga)`

- [ ] **Step 1: Scrivi il test**

```swift
// Packages/EMDesignSystem/Tests/EMDesignSystemTests/StatusTests.swift
import Testing
import SwiftUI
@testable import EMDesignSystem

struct StatusTests {
    /// Il colore non è mai l'unico canale: chi non lo distingue legge la forma.
    /// Perché funzioni, forme uguali non devono capitare a ruoli diversi.
    @Test func everyRoleHasItsOwnShape() {
        let forme = EMStatusRole.allCases.map(EMPalette.forma)
        #expect(Set(forme).count == EMStatusRole.allCases.count)
    }

    /// Casi dell'enum distinti non bastano: due casi diversi possono **disegnare
    /// la stessa cosa**, e allora il secondo canale non esiste.
    ///
    /// È già successo due volte scrivendo questo piano: `Capsule()` dentro il
    /// frame quadrato del badge è un cerchio esatto (sovrapposizione 1.000), e
    /// un ottagono regolare sta a 0.902 dal cerchio. Nessun test sui casi
    /// dell'enum poteva accorgersene. Qui si confrontano le **aree**: si
    /// campiona una griglia, si guarda quali punti cadono dentro ciascuna forma,
    /// e si misura l'intersezione sull'unione.
    @Test func noTwoShapesDrawTheSameThing() {
        let lato = 100
        let rect = CGRect(x: 0, y: 0, width: Double(lato), height: Double(lato))

        func areaCampionata(_ forma: EMStatusShape) -> Set<Int> {
            let path = forma.shape(cornerRadius: rect.width * 0.22).path(in: rect)
            var dentro: Set<Int> = []
            for i in 0..<lato {
                for j in 0..<lato {
                    let p = CGPoint(x: Double(i) + 0.5, y: Double(j) + 0.5)
                    if path.contains(p) { dentro.insert(i * lato + j) }
                }
            }
            return dentro
        }

        let aree = Dictionary(uniqueKeysWithValues:
            EMStatusShape.allCases.map { ($0, areaCampionata($0)) })

        // Nessuna forma può essere vuota: un path che non contiene niente
        // passerebbe ogni confronto di sovrapposizione senza disegnare nulla.
        for forma in EMStatusShape.allCases {
            #expect(aree[forma]!.count > lato * lato / 10, "\(forma) è quasi vuota")
        }

        let tutte = EMStatusShape.allCases
        for a in 0..<tutte.count {
            for b in (a + 1)..<tutte.count {
                let x = aree[tutte[a]]!, y = aree[tutte[b]]!
                let iou = Double(x.intersection(y).count) / Double(x.union(y).count)
                // 0.85 e non 0.88: un ettagono regolare sta a 0.869 dal cerchio,
                // cioè quasi quanto l'ottagono che questo test è nato per
                // bocciare. Con la soglia più alta, «un lato in più» avrebbe
                // rimesso dentro un cerchio travestito senza che niente
                // protestasse. La coppia peggiore fra le sette forme è 0.823.
                #expect(iou < 0.85, "\(tutte[a])/\(tutte[b]) si sovrappongono per \(iou)")
            }
        }
    }

    @Test func theHighestPriorityStatusWins() {
        let occupato = EMStatus(role: .corso, symbol: "person.2.fill",
                                label: "Occupato", priority: 2)
        let alPasse = EMStatus(role: .richiamo, symbol: "bell.badge.fill",
                               label: "Da servire", priority: 3)
        let prenotato = EMStatus(role: .programmato, symbol: "calendar",
                                 label: "Prenotato", priority: 1)
        #expect(EMStatus.piuUrgente([occupato, alPasse, prenotato]) == alPasse)
        #expect(EMStatus.piuUrgente([occupato, prenotato]) == occupato)
        #expect(EMStatus.piuUrgente([]) == nil)
    }

    // A parita' di priorita' l'esito deve essere lo stesso a ogni chiamata:
    // un badge che cambia a ogni ridisegno e' peggio di uno sbagliato.
    @Test func tiesResolveTheSameWayEveryTime() {
        let a = EMStatus(role: .corso, symbol: "a", label: "A", priority: 1)
        let b = EMStatus(role: .attesa, symbol: "b", label: "B", priority: 1)
        #expect(EMStatus.piuUrgente([a, b]) == EMStatus.piuUrgente([a, b]))
        #expect(EMStatus.piuUrgente([a, b]) == a)
    }
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

Run: `cd Packages/EMDesignSystem && swift test --filter StatusTests`
Expected: FAIL con `cannot find 'EMStatus' in scope`.

- [ ] **Step 3: Aggiungi `EMStatusShape` e `EMPalette.forma(_:)`**

In coda a `EMPalette.swift`, dentro `enum EMPalette`, aggiungi il metodo; il tipo va fuori, in cima al file dopo `EMStatusRole`:

```swift
/// La forma che accompagna il ruolo. È il secondo canale, quello che resta
/// leggibile a chi non distingue i colori e su uno schermo sbiadito dal sole.
///
/// Le sette silhouette sono scelte misurando quanto si sovrappongono davvero
/// (IoU sull'area), non a occhio: la coppia più simile sta a 0.823, e il test
/// `noTwoShapesDrawTheSameThing` boccia qualunque coppia sopra 0.85.
///
/// Due trappole già scattate, da non ripetere: `Capsule()` dentro un frame
/// **quadrato** ha raggio pari a metà del lato minore, cioè è *esattamente* un
/// cerchio (IoU 1.000); e un ottagono regolare sta a 0.902 dal cerchio, cioè
/// indistinguibile a 16 pt. Più lati ha un poligono, più è un cerchio.
public enum EMStatusShape: String, Sendable, CaseIterable {
    case cerchio, quadrato, rombo, triangoloSu, triangoloGiu, esagono, barra
}

extension EMStatusShape {
    /// La forma disegnabile.
    ///
    /// Interna e non privata di proposito: è ciò che il test di
    /// distinguibilità deve poter interrogare per confrontare le aree.
    /// `AnyShape` perché i rami restituiscono tipi concreti diversi.
    func shape(cornerRadius: CGFloat) -> AnyShape {
        switch self {
        case .cerchio: AnyShape(Circle())
        case .quadrato: AnyShape(RoundedRectangle(cornerRadius: cornerRadius))
        case .rombo: AnyShape(EMRegularPolygon(sides: 4, rotation: .zero))
        case .triangoloSu: AnyShape(EMRegularPolygon(sides: 3, rotation: .zero))
        case .triangoloGiu: AnyShape(EMRegularPolygon(sides: 3, rotation: .degrees(180)))
        case .esagono: AnyShape(EMRegularPolygon(sides: 6, rotation: .degrees(30)))
        case .barra: AnyShape(EMHorizontalBar())
        }
    }
}

/// Una barra orizzontale arrotondata, alta poco meno di metà del lato.
///
/// Non è `Capsule()`: dentro il frame quadrato del badge una capsula degenera
/// in un cerchio. Qui l'altezza è imposta, quindi la silhouette resta piatta e
/// inconfondibile — che è tutto il punto di avere una forma per ruolo.
struct EMHorizontalBar: Shape {
    var altezzaRelativa: CGFloat = 0.46

    func path(in rect: CGRect) -> Path {
        let h = min(rect.width, rect.height) * altezzaRelativa
        let riquadro = CGRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h)
        return Path(roundedRect: riquadro, cornerRadius: h / 2)
    }
}
```

```swift
    /// La forma del ruolo. Una per ruolo, mai condivisa: è ciò che rende il
    /// colore ridondante invece che necessario.
    ///
    /// L'assegnazione è calcolata, non scelta: fra tutte le 5040 possibili si
    /// prende quella che tiene più lontane le coppie che un operatore deve
    /// distinguere **guardando la stessa schermata** — la mappa (libero,
    /// prenotato, occupato, da servire), il KDS (inviata, in preparazione,
    /// pronta, servita) e il semaforo dell'attesa.
    ///
    /// Su quelle quattordici coppie la sovrapposizione peggiore è **0.674**.
    /// Una versione precedente, assegnata a occhio, ne aveva una a 0.819 — ed
    /// era `quiete`/`corso`, cioè libero contro occupato in mappa: la
    /// distinzione più importante dell'app aveva quasi la coppia peggiore.
    ///
    /// Un solo vincolo imposto a mano: il triangolo con la punta in su resta
    /// su `urgenza`. È il cartello di pericolo, la convenzione più radicata che
    /// esista, e spostarla altrove costa più di quanto qualunque numero renda.
    ///
    /// Che `richiamo` prenda una barra e `neutro` un cerchio stona a leggerlo,
    /// ma è coerente con la divisione che regge tutto il tipo: **il simbolo
    /// porta il significato, la forma porta la distinzione**. A dire «vieni a
    /// prendere» è `bell.badge.fill`; alla forma si chiede solo di non
    /// somigliare alle altre.
    public static func forma(_ role: EMStatusRole) -> EMStatusShape {
        switch role {
        case .quiete: .quadrato
        case .attesa: .rombo
        case .urgenza: .triangoloSu
        case .corso: .triangoloGiu
        case .programmato: .esagono
        case .richiamo: .barra
        case .neutro: .cerchio
        }
    }
```

- [ ] **Step 4: Scrivi `EMStatus`**

```swift
// Packages/EMDesignSystem/Sources/EMDesignSystem/EMStatus.swift
import SwiftUI

/// Uno stato da mostrare, nel vocabolario unico dell'app.
///
/// Il **ruolo** porta colore e forma e viene da un insieme chiuso; il **simbolo**
/// e l'**etichetta** appartengono al singolo stato e li sceglie il dominio. Così
/// due stati conclusi condividono il grigio senza confondersi, e nessun dominio
/// può inventarsi una tinta.
///
/// Le conversioni dai tipi di dominio (`EMStatus(table:)`, `EMStatus(line:)`)
/// vivono nei pacchetti di dominio: `EMDesignSystem` non conosce `EMCore`.
///
/// ```swift
/// EMStatus(role: .richiamo, symbol: "bell.badge.fill",
///          label: "Da servire", priority: 3)
/// ```
public struct EMStatus: Sendable, Equatable, Identifiable {
    /// Il significato, da cui derivano colore e forma.
    public let role: EMStatusRole
    /// L'SF Symbol dello stato specifico.
    public let symbol: String
    /// L'etichetta **già localizzata**, che è anche ciò che VoiceOver pronuncia.
    ///
    /// È una `String` e non una `LocalizedStringResource` di proposito: una
    /// risorsa costruita dentro un pacchetto cerca le traduzioni nel bundle
    /// principale, non nel proprio, e si porterebbe dietro il testo italiano
    /// sbagliato senza dire niente. Chi costruisce lo stato risolve la stringa
    /// nel proprio bundle — `String(localized: "…", bundle: .module)` — che è
    /// come il resto del progetto già lavora.
    public let label: String
    /// Quale stato vince quando su uno stesso oggetto ne valgono due.
    /// Numeri più alti vincono; la scala è di dominio, non globale.
    public let priority: Int

    public init(role: EMStatusRole, symbol: String,
                label: String, priority: Int = 0) {
        self.role = role
        self.symbol = symbol
        self.label = label
        self.priority = priority
    }

    public var id: String { "\(role.rawValue)-\(symbol)" }

    /// Lo stato che prevale in un insieme, o `nil` se l'insieme è vuoto.
    ///
    /// A parità di priorità vince il primo dell'elenco: l'ordine è quello che il
    /// dominio dichiara, quindi l'esito è ripetibile invece che casuale.
    public static func piuUrgente(_ statuses: [EMStatus]) -> EMStatus? {
        statuses.max { $0.priority < $1.priority }
            .flatMap { vincitore in
                statuses.first { $0.priority == vincitore.priority }
            }
    }
}
```

- [ ] **Step 5: Esegui i test**

Run: `cd Packages/EMDesignSystem && swift test --filter StatusTests`
Expected: PASS, 3 test.

- [ ] **Step 6: Scrivi `EMStatusBadge`**

```swift
// Packages/EMDesignSystem/Sources/EMDesignSystem/EMStatusBadge.swift
import SwiftUI

/// Il simbolo di uno stato dentro la forma del suo ruolo, con l'accessibilità
/// già a posto.
///
/// È il solo modo previsto per disegnare uno stato. Nasce con
/// `accessibilityLabel` presa da ``EMStatus/label``: un badge muto — com'era il
/// pallino d'attesa del KDS, che il lettore saltava del tutto — non è
/// costruibile da qui.
public struct EMStatusBadge: View {
    /// La misura del badge. Segue il Dynamic Type: non è un numero di punti fisso.
    public enum Size: Sendable {
        case compatto, riga, grande

        var base: CGFloat {
            switch self {
            case .compatto: 16
            case .riga: 24
            case .grande: 36
            }
        }
    }

    private let status: EMStatus
    private let size: Size
    @ScaledMetric private var scala: CGFloat = 1

    public init(_ status: EMStatus, size: Size = .riga) {
        self.status = status
        self.size = size
    }

    private var lato: CGFloat { size.base * scala }

    public var body: some View {
        ZStack {
            forma.fill(EMPalette.fondo(status.role))
            forma.stroke(EMPalette.accento(status.role), lineWidth: max(1.5, lato / 12))
            Image(systemName: status.symbol)
                .font(.system(size: lato * 0.5, weight: .bold))
                .foregroundStyle(EMPalette.accento(status.role))
        }
        .frame(width: lato, height: lato)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(status.label))
    }

    // Il disegno vero sta su `EMStatusShape.shape(cornerRadius:)`, dove il test
    // di distinguibilità può interrogarlo senza costruire una view.
    private var forma: AnyShape {
        EMPalette.forma(status.role).shape(cornerRadius: lato * 0.22)
    }
}

/// Un poligono regolare inscritto, per le forme che SwiftUI non ha già.
struct EMRegularPolygon: Shape {
    let sides: Int
    let rotation: Angle

    func path(in rect: CGRect) -> Path {
        let centro = CGPoint(x: rect.midX, y: rect.midY)
        let raggio = min(rect.width, rect.height) / 2
        var path = Path()
        for i in 0..<sides {
            let angolo = rotation.radians - .pi / 2 + (2 * .pi * Double(i) / Double(sides))
            let punto = CGPoint(x: centro.x + raggio * cos(angolo),
                                y: centro.y + raggio * sin(angolo))
            if i == 0 { path.move(to: punto) } else { path.addLine(to: punto) }
        }
        path.closeSubpath()
        return path
    }
}

#if DEBUG
private let esempi: [EMStatus] = [
    EMStatus(role: .quiete, symbol: "checkmark", label: "Libero"),
    EMStatus(role: .attesa, symbol: "clock", label: "In attesa"),
    EMStatus(role: .urgenza, symbol: "exclamationmark", label: "In ritardo"),
    EMStatus(role: .corso, symbol: "person.2.fill", label: "Occupato"),
    EMStatus(role: .programmato, symbol: "calendar", label: "Prenotato"),
    EMStatus(role: .richiamo, symbol: "bell.badge.fill", label: "Da servire"),
    EMStatus(role: .neutro, symbol: "archivebox", label: "Chiuso"),
]

// @MainActor: una proprietà globale è nonisolated, e costruire una view da lì
// fa scattare «call to main actor-isolated initializer in a synchronous
// nonisolated context» sotto Swift 6.
@MainActor private var griglia: some View {
    HStack(spacing: 12) {
        ForEach(esempi) { EMStatusBadge($0, size: .grande) }
    }.padding()
}

#Preview("Chiaro") { griglia }
#Preview("Scuro") { griglia.preferredColorScheme(.dark) }
// Il contesto in cui i badge devono restare distinguibili senza il colore:
// se qui due ruoli si somigliano, la forma non sta facendo il suo lavoro.
#Preview("Senza colore") { griglia.grayscale(1) }
#Preview("Dynamic Type massimo") {
    griglia.environment(\.dynamicTypeSize, .accessibility5)
}
#endif
```

- [ ] **Step 7: Esegui i test e la build**

Run: `cd Packages/EMDesignSystem && swift test`
Expected: PASS, tutti i test del pacchetto.

- [ ] **Step 8: Commit**

```bash
git add Packages/EMDesignSystem/Sources/EMDesignSystem/EMStatus.swift \
        Packages/EMDesignSystem/Sources/EMDesignSystem/EMStatusBadge.swift \
        Packages/EMDesignSystem/Sources/EMDesignSystem/EMPalette.swift \
        Packages/EMDesignSystem/Tests/EMDesignSystemTests/StatusTests.swift
git commit -m "feat(design): uno stato ha un ruolo, una forma e un simbolo suo"
```

---

### Task 3: la scala dei tap target

`EMTheme.tapTargetMinHeight = 56` esiste dal Piano 1 e lo usa un solo componente. Il problema non è il numero: è che non c'è un modo di applicarlo, quindi nessuno lo applica.

**Files:**
- Modify: `Packages/EMDesignSystem/Sources/EMDesignSystem/Theme.swift` (interamente riscritto)
- Create: `Packages/EMDesignSystem/Sources/EMDesignSystem/EMTapTarget.swift`
- Create: `Packages/EMDesignSystem/Tests/EMDesignSystemTests/TapTargetTests.swift`
- Modify: `Packages/EMDesignSystem/Sources/EMDesignSystem/EMButton.swift:29` (il `frame` diventa il modifier)
- Modify: `Packages/EMDesignSystem/Sources/EMDesignSystem/PinPadView.swift:49,62` (i due 72×72 fissi)

**Interfaces:**
- Produces:
  - `enum EMTapTarget: Sendable, CaseIterable` con casi `compatto`, `riga`, `primario` e `var base: CGFloat`
  - `extension View { func emTapTarget(_ scala: EMTapTarget, allargaInLarghezza: Bool = false) -> some View }`
  - `EMTheme.cornerRadius` resta; `EMTheme.tapTargetMinHeight` resta come alias deprecato di `EMTapTarget.primario.base`

- [ ] **Step 1: Scrivi il test**

```swift
// Packages/EMDesignSystem/Tests/EMDesignSystemTests/TapTargetTests.swift
import Testing
import SwiftUI
@testable import EMDesignSystem

struct TapTargetTests {
    /// 44 pt è il minimo delle Human Interface Guidelines: nessuna scala può
    /// stare sotto, o il modifier legittimerebbe un bersaglio troppo piccolo.
    @Test func noScaleIsSmallerThanTheSystemMinimum() {
        for scala in EMTapTarget.allCases {
            #expect(scala.base >= 44)
        }
    }

    @Test func scalesAreOrderedAndDistinct() {
        #expect(EMTapTarget.compatto.base < EMTapTarget.riga.base)
        #expect(EMTapTarget.riga.base < EMTapTarget.primario.base)
    }

    /// La riga operativa è quella del servizio: KDS, comanda, piastrelle. È il
    /// controllo più toccato del locale e sta a 56, non al minimo di sistema.
    @Test func theOperationalRowKeepsItsHistoricalHeight() {
        #expect(EMTapTarget.riga.base == 56)
    }

    /// L'alias di compatibilità deve valere quello che valeva prima, non un
    /// numero nuovo: `OrderTakingView` lo usa ancora per i `+`/`−` della
    /// quantità, e se qui passasse a `primario` quei tasti crescerebbero da 56 a
    /// 72 senza che nessuno l'abbia chiesto e senza che niente lo dica.
    @Test func theCompatibilityAliasStillMeansWhatItAlwaysMeant() {
        #expect(EMTheme.tapTargetMinHeight == 56)
        #expect(EMTheme.tapTargetMinHeight == EMTapTarget.riga.base)
    }
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

Run: `cd Packages/EMDesignSystem && swift test --filter TapTargetTests`
Expected: FAIL con `cannot find 'EMTapTarget' in scope`.

- [ ] **Step 3: Riscrivi `Theme.swift`**

```swift
// Packages/EMDesignSystem/Sources/EMDesignSystem/Theme.swift
import SwiftUI

/// Le costanti visive condivise dal design system «da sala».
public enum EMTheme {
    /// Il raggio degli angoli arrotondati, condiviso da bottoni e riquadri.
    public static let cornerRadius: CGFloat = 12

    /// Altezza minima di un controllo che si tocca in servizio.
    ///
    /// Vale ``EMTapTarget/riga``, cioè **esattamente i 56 pt che valeva prima**:
    /// è un alias di compatibilità, e un alias che cambia il numero sotto ai
    /// chiamanti non convertiti non è compatibilità, è una regressione muta.
    ///
    /// - Note: resta solo per i chiamanti non ancora convertiti; il modo
    ///   previsto è ``EMTapTarget`` col modifier
    ///   `emTapTarget(_:allargaInLarghezza:)`, che scala anche col Dynamic Type.
    public static let tapTargetMinHeight: CGFloat = EMTapTarget.riga.base
}
```

- [ ] **Step 4: Scrivi `EMTapTarget`**

```swift
// Packages/EMDesignSystem/Sources/EMDesignSystem/EMTapTarget.swift
import SwiftUI

/// Quanto dev'essere grande una cosa che si tocca.
///
/// Tre misure e non una, perché una riga d'elenco in amministrazione e il tasto
/// «Invia comanda» non hanno lo stesso peso né lo stesso contesto: la prima si
/// legge seduti, il secondo si preme di fretta e con le dita bagnate.
public enum EMTapTarget: Sendable, CaseIterable {
    /// 44 pt — il minimo delle HIG: liste in amministrazione, controlli secondari.
    case compatto
    /// 56 pt — le righe operative: KDS, comanda, piastrelle della sala.
    case riga
    /// 72 pt — le azioni grosse e quelle irreversibili.
    case primario

    /// La misura in punti, prima dello scalamento col Dynamic Type.
    public var base: CGFloat {
        switch self {
        case .compatto: 44
        case .riga: 56
        case .primario: 72
        }
    }
}

private struct EMTapTargetModifier: ViewModifier {
    let scala: EMTapTarget
    let allargaInLarghezza: Bool
    @ScaledMetric private var fattore: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .frame(minWidth: allargaInLarghezza ? nil : scala.base * fattore,
                   maxWidth: allargaInLarghezza ? .infinity : nil,
                   minHeight: scala.base * fattore)
            // Senza questo l'area cresce ma la zona sensibile no: il bersaglio
            // sembra grande e continua a mancare i tocchi ai bordi. È l'errore
            // silenzioso che rende inutile metà del lavoro sui tap target.
            .contentShape(Rectangle())
    }
}

public extension View {
    /// Porta il controllo alla misura minima della scala indicata, e ne rende
    /// sensibile tutta l'area.
    ///
    /// La misura segue il Dynamic Type: cresce col testo invece di tagliarlo.
    /// - Parameters:
    ///   - scala: quanto conta questo controllo.
    ///   - allargaInLarghezza: `true` per occupare tutta la riga.
    func emTapTarget(_ scala: EMTapTarget,
                     allargaInLarghezza: Bool = false) -> some View {
        modifier(EMTapTargetModifier(scala: scala, allargaInLarghezza: allargaInLarghezza))
    }
}
```

- [ ] **Step 5: Adegua `EMButton` e `PinPadView`**

`EMButton.swift`, sostituisci la riga `.frame(maxWidth: .infinity, minHeight: EMTheme.tapTargetMinHeight)`:

```swift
                .emTapTarget(.primario, allargaInLarghezza: true)
```

`PinPadView.swift`, sostituisci i due `frame(width: 72, height: 72)` (righe 49 e 62) e il `Color.clear`:

```swift
                                case nil:
                                    Color.clear.emTapTarget(.primario)
```

```swift
    private func key(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.title)
                .emTapTarget(.primario)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
    }
```

- [ ] **Step 6: Esegui i test**

Run: `cd Packages/EMDesignSystem && swift test`
Expected: PASS.

- [ ] **Step 7: Commit**

```bash
git add Packages/EMDesignSystem/Sources/EMDesignSystem/
git commit -m "feat(design): il tocco ha una scala, e la scala segue il testo"
```

---

### Task 4: migrazione 00025 — le impostazioni di feedback della postazione

Tre colonne su `stations` e una funzione che lascia a ogni postazione regolare **le proprie**. Serve la funzione perché la RLS su `stations` è admin-only: senza, l'iPad della cucina non potrebbe abbassarsi il suono da solo, e il locale finirebbe per zittirlo dal volume di sistema — che spegne anche tutto il resto.

**Files:**
- Create: `supabase/migrations/00025_feedback_postazione.sql`
- Create: `scripts/check_feedback_db.sh`
- Modify: `scripts/verify.sh` (aggancio del nuovo harness, dopo `check_combo_db.sh`)

**Interfaces:**
- Consumes: `stations`, `station_role()`, `auth.uid()`
- Produces:
  - colonne `stations.sound_enabled boolean not null default true`, `stations.haptics_enabled boolean not null default true`, `stations.sound_volume smallint not null default 80 check (sound_volume between 0 and 100)`
  - `set_my_station_feedback(p_sound_enabled boolean, p_haptics_enabled boolean, p_sound_volume smallint) returns void`

- [ ] **Step 1: Scrivi la migrazione**

```sql
-- supabase/migrations/00025_feedback_postazione.sql
-- Suono e vibrazione, regolabili per postazione.
--
-- Sono preferenze di presentazione, non dati di dominio: nessun importo, nessun
-- dato personale. Stanno su `stations` perche' l'unita' che le possiede e' la
-- postazione fisica -- il KDS della cucina deve poter suonare mentre l'iPhone
-- di sala tace, e viceversa.
alter table stations
  add column sound_enabled   boolean  not null default true,
  add column haptics_enabled boolean  not null default true,
  -- 80 e non 100: e' il valore da cui si alza se serve, invece di quello da cui
  -- tutti scappano al primo turno.
  add column sound_volume    smallint not null default 80
    check (sound_volume between 0 and 100);

-- La RLS su `stations` e' admin-only (00001_core.sql:93). Senza questa funzione
-- una postazione non potrebbe regolare nemmeno il proprio suono, e il locale lo
-- zittirebbe dal volume di sistema dell'iPad -- che spegne anche gli allarmi.
-- La funzione tocca **solo la riga di chi chiama**: e' cio' che la rende sicura
-- da concedere a ogni ruolo.
create or replace function set_my_station_feedback(
  p_sound_enabled   boolean,
  p_haptics_enabled boolean,
  p_sound_volume    smallint
) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if p_sound_volume is null or p_sound_volume < 0 or p_sound_volume > 100 then
    raise exception 'volume fuori scala: %', p_sound_volume;
  end if;

  update stations
     set sound_enabled   = p_sound_enabled,
         haptics_enabled = p_haptics_enabled,
         sound_volume    = p_sound_volume
   where auth_user_id = auth.uid();

  if not found then
    raise exception 'nessuna postazione per questo utente';
  end if;
end $$;

revoke all on function set_my_station_feedback(boolean, boolean, smallint) from public;
grant execute on function set_my_station_feedback(boolean, boolean, smallint) to authenticated;
```

- [ ] **Step 2: Applica la migrazione**

Run: `supabase db reset`
Expected: termina senza errori, con `00025_feedback_postazione.sql` fra le applicate.

- [ ] **Step 3: Aggiungi `assert_sql_fails` a `db_assert.sh` se manca**

Verifica prima: `grep -n "assert_sql_fails" scripts/db_assert.sh`. Se non c'è, aggiungilo in coda al file:

```bash
# Il gemello di assert_sql_succeeds: serve a provare che un vincolo morda.
assert_sql_fails() {
  local label="$1" sql="$2"
  if db_query "$sql" >/dev/null 2>&1; then
    echo "FAIL: $label -- lo statement e' riuscito e non doveva" >&2; exit 1
  fi
}
```

- [ ] **Step 4: Scrivi l'harness**

```bash
#!/bin/bash
# scripts/check_feedback_db.sh
# Verifica la 00025: default, vincolo di scala, e -- il punto vero -- che la
# funzione tocchi soltanto la postazione di chi chiama.
set -euo pipefail
cd "$(dirname "$0")/.."
source "$(dirname "$0")/db_assert.sh"

echo "-- default delle tre colonne"
assert "t|t|80" "una postazione nuova nasce con suono e aptica accesi, volume 80" \
"begin;
  insert into stations (name, role) values ('P11 default', 'cucina');
  select sound_enabled || '|' || haptics_enabled || '|' || sound_volume
    from stations where name = 'P11 default';
rollback;"

echo "-- il volume sta nella scala"
assert_sql_fails "un volume sopra 100 e' rifiutato dal vincolo" \
"insert into stations (name, role, sound_volume) values ('P11 fuori', 'sala', 101);"
assert_sql_fails "un volume negativo e' rifiutato dal vincolo" \
"insert into stations (name, role, sound_volume) values ('P11 neg', 'sala', -1);"

echo "-- la funzione tocca solo la riga di chi chiama"
assert "f|60|t|80" "set_my_station_feedback cambia la mia postazione e non quella accanto" \
"begin;
  insert into stations (id, name, role, auth_user_id)
    values ('11111111-1111-1111-1111-111111111111', 'P11 mia', 'cucina',
            '99999999-9999-9999-9999-999999999999');
  insert into stations (id, name, role, auth_user_id)
    values ('22222222-2222-2222-2222-222222222222', 'P11 altrui', 'sala',
            '88888888-8888-8888-8888-888888888888');
  set local \"request.jwt.claims\" =
    '{\"sub\":\"99999999-9999-9999-9999-999999999999\",\"app_metadata\":{\"station_role\":\"cucina\"}}';
  set local role authenticated;
  perform set_my_station_feedback(false, true, 60::smallint);
  reset role;
  select (select sound_enabled || '|' || sound_volume from stations
            where id = '11111111-1111-1111-1111-111111111111')
      || '|' ||
         (select sound_enabled || '|' || sound_volume from stations
            where id = '22222222-2222-2222-2222-222222222222');
rollback;"

echo "-- una postazione non admin non scrive comunque la tabella a mano"
assert_sql_fails "la scrittura diretta su stations resta admin" \
"begin;
  set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cucina\"}}';
  set local role authenticated;
  update stations set sound_volume = 0;
rollback;"

echo "CHECK FEEDBACK DB OK"
```

- [ ] **Step 5: Rendi eseguibile e lancia**

```bash
chmod +x scripts/check_feedback_db.sh
./scripts/check_feedback_db.sh
```
Expected: `CHECK FEEDBACK DB OK`.

- [ ] **Step 6: Aggancia a `verify.sh`**

In `scripts/verify.sh`, subito dopo le due righe di `check_combo_db.sh`:

```bash
  echo "== Feedback DB harness =="
  ./scripts/check_feedback_db.sh
```

- [ ] **Step 7: Commit**

```bash
git add supabase/migrations/00025_feedback_postazione.sql \
        scripts/check_feedback_db.sh scripts/db_assert.sh scripts/verify.sh
git commit -m "feat(db): ogni postazione regola il proprio suono, senza passare da admin"
```

---

### Task 5: `EMFeedback` — l'occasione, non il dispositivo

Zero `sensoryFeedback` in tutto il repo, e un `AudioServicesPlaySystemSound(1007)` senza controllo né annuncio. Il vincolo che decide il progetto: **l'iPad non ha il Taptic Engine**, quindi in cucina l'aptica non arriva e serve altro.

Il suono è **sintetizzato**, non un file: `AudioServicesPlaySystemSound` non ha volume, e un `.caf` nel bundle sarebbe un blob binario che nessuno può rivedere in un diff — mentre un generatore di WAV è quaranta righe e si prova con un test.

**Files:**
- Create: `Packages/EMDesignSystem/Sources/EMDesignSystem/EMFeedback.swift`
- Create: `Packages/EMDesignSystem/Sources/EMDesignSystem/EMChime.swift`
- Create: `Packages/EMDesignSystem/Tests/EMDesignSystemTests/ChimeTests.swift`

**Interfaces:**
- Produces:
  - `enum EMFeedbackOccasion: Sendable, CaseIterable` — `confermato`, `avanzato`, `irreversibile`, `errore`, `richiamo`
  - `struct EMFeedbackSettings: Sendable, Equatable` — `soundEnabled: Bool`, `hapticsEnabled: Bool`, `volume: Int`, `static let predefinite`
  - `EnvironmentValues.emFeedbackSettings`
  - `extension View { func emFeedback<T: Equatable>(_ occasion: EMFeedbackOccasion, trigger: T) -> some View }`
  - `enum EMChime { static func wav(notes:) -> Data; static let sampleRate: Double }`

- [ ] **Step 1: Scrivi il test del suono sintetizzato**

```swift
// Packages/EMDesignSystem/Tests/EMDesignSystemTests/ChimeTests.swift
import Foundation
import Testing
@testable import EMDesignSystem

/// Il suono è dato, non un file: qui si prova che il dato sia un WAV valido.
///
/// Un `.caf` nel bundle sarebbe un blob che nessuno rivede in un diff, e
/// `AudioServicesPlaySystemSound` — l'unica alternativa senza file — a volume
/// non si comanda, che è precisamente ciò che il locale ci chiede di fare.
struct ChimeTests {
    @Test func theHeaderIsAWellFormedWav() {
        let data = EMChime.wav()
        func testo(_ range: Range<Int>) -> String {
            String(decoding: data[range], as: UTF8.self)
        }
        #expect(testo(0..<4) == "RIFF")
        #expect(testo(8..<12) == "WAVE")
        #expect(testo(12..<16) == "fmt ")
        #expect(testo(36..<40) == "data")
    }

    @Test func theDeclaredSizesMatchTheActualBytes() {
        let data = EMChime.wav()
        func intero(_ offset: Int) -> UInt32 {
            data[offset..<(offset + 4)].reversed()
                .reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        }
        #expect(Int(intero(4)) == data.count - 8)     // chunk RIFF
        #expect(Int(intero(40)) == data.count - 44)   // chunk data
    }

    @Test func theDurationIsTheSumOfTheNotes() {
        let data = EMChime.wav(notes: [(hz: 880, seconds: 0.1)])
        let campioni = (data.count - 44) / 2
        #expect(campioni == Int(EMChime.sampleRate * 0.1))
    }

    // Un salto da zero all'ampiezza piena si sente come un clic, e in cucina un
    // clic e' indistinguibile da un rumore qualsiasi. L'inviluppo lo evita, e
    // qui si controlla che ci sia davvero.
    @Test func theSoundFadesInAndOutInsteadOfClicking() {
        let data = EMChime.wav(notes: [(hz: 880, seconds: 0.1)])
        func campione(_ i: Int) -> Int16 {
            let off = 44 + i * 2
            return Int16(bitPattern: UInt16(data[off]) | (UInt16(data[off + 1]) << 8))
        }
        let totale = (data.count - 44) / 2
        #expect(abs(Int(campione(0))) < 500)
        #expect(abs(Int(campione(totale - 1))) < 500)
        let picco = (0..<totale).map { abs(Int(campione($0))) }.max() ?? 0
        #expect(picco > 5000)
    }
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

Run: `cd Packages/EMDesignSystem && swift test --filter ChimeTests`
Expected: FAIL con `cannot find 'EMChime' in scope`.

- [ ] **Step 3: Scrivi `EMChime`**

```swift
// Packages/EMDesignSystem/Sources/EMDesignSystem/EMChime.swift
import Foundation

/// Il richiamo sonoro della cucina, costruito in memoria invece che caricato.
///
/// `AudioServicesPlaySystemSound` — quello che il KDS usava — suona al volume
/// della suoneria e non si comanda; l'unica alternativa è un `AVAudioPlayer`, che
/// vuole dei byte. Sintetizzarli costa quaranta righe, si verifica con un test e
/// tiene il pacchetto senza risorse, invece di aggiungere un binario che nessuno
/// può rivedere leggendo un diff.
public enum EMChime {
    /// La frequenza di campionamento del WAV prodotto.
    public static let sampleRate: Double = 44_100

    /// Le due note del richiamo: un intervallo che si sente sopra il rumore di
    /// una cucina senza essere sgradevole al decimo turno.
    public static let noteRichiamo: [(hz: Double, seconds: Double)] =
        [(880, 0.09), (1174.66, 0.12)]

    /// Un WAV PCM a 16 bit, mono, con le note indicate in sequenza.
    /// - Parameter notes: frequenza in hertz e durata in secondi di ogni nota.
    public static func wav(notes: [(hz: Double, seconds: Double)] = noteRichiamo) -> Data {
        var campioni: [Int16] = []
        for nota in notes {
            let quanti = Int(sampleRate * nota.seconds)
            guard quanti > 0 else { continue }
            for i in 0..<quanti {
                let t = Double(i) / sampleRate
                // 5 ms di attacco e decadimento fino a zero: senza, il salto da
                // silenzio ad ampiezza piena si sente come un clic.
                let attacco = min(1, t / 0.005)
                let decadimento = 1 - (Double(i) / Double(quanti))
                let valore = sin(2 * .pi * nota.hz * t) * attacco * decadimento * 0.6
                campioni.append(Int16(valore * Double(Int16.max)))
            }
        }

        var data = Data()
        func scrivi32(_ v: UInt32) {
            withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) }
        }
        func scrivi16(_ v: UInt16) {
            withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) }
        }

        let byteAudio = UInt32(campioni.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        scrivi32(36 + byteAudio)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        scrivi32(16)                              // lunghezza del chunk fmt
        scrivi16(1)                               // PCM non compresso
        scrivi16(1)                               // mono
        scrivi32(UInt32(sampleRate))
        scrivi32(UInt32(sampleRate) * 2)          // byte al secondo
        scrivi16(2)                               // allineamento di blocco
        scrivi16(16)                              // bit per campione
        data.append(contentsOf: Array("data".utf8))
        scrivi32(byteAudio)
        for c in campioni { scrivi16(UInt16(bitPattern: c)) }
        return data
    }
}
```

- [ ] **Step 4: Esegui i test**

Run: `cd Packages/EMDesignSystem && swift test --filter ChimeTests`
Expected: PASS, 4 test.

- [ ] **Step 5: Scrivi `EMFeedback`**

```swift
// Packages/EMDesignSystem/Sources/EMDesignSystem/EMFeedback.swift
import SwiftUI
import AVFoundation

/// Il momento a cui l'app reagisce — non il modo in cui reagisce.
///
/// La distinzione conta perché **l'iPad non ha il Taptic Engine**: in cucina
/// l'aptica semplicemente non arriva, e la stessa occasione lì deve diventare un
/// suono. Chi chiama dichiara cosa è successo; come si sente lo decide qui.
public enum EMFeedbackOccasion: Sendable, CaseIterable {
    /// Qualcosa è andato a buon fine: comanda inviata, pagamento registrato.
    case confermato
    /// Un passo avanti nel flusso: riga al passe, portata richiamata.
    case avanzato
    /// **Un'azione che non si torna indietro**: scontrino battuto, reso emesso.
    case irreversibile
    /// Qualcosa è fallito.
    case errore
    /// Arriva lavoro nuovo e qualcuno deve accorgersene: comanda in cucina.
    case richiamo

    var sensory: SensoryFeedback {
        switch self {
        case .confermato: .success
        case .avanzato: .impact(weight: .light)
        case .irreversibile: .impact(weight: .heavy)
        case .errore: .error
        case .richiamo: .warning
        }
    }

    /// Se l'occasione merita di farsi sentire anche dove l'aptica non c'è.
    var suona: Bool {
        switch self {
        case .richiamo, .irreversibile, .errore: true
        case .confermato, .avanzato: false
        }
    }
}

/// Come questa postazione vuole essere avvisata.
///
/// Arriva dalla riga `stations` e la compone l'app: `EMDesignSystem` non conosce
/// `EMCore` e non deve iniziare adesso.
public struct EMFeedbackSettings: Sendable, Equatable {
    public var soundEnabled: Bool
    public var hapticsEnabled: Bool
    /// Da 0 a 100.
    public var volume: Int

    public init(soundEnabled: Bool = true, hapticsEnabled: Bool = true, volume: Int = 80) {
        self.soundEnabled = soundEnabled
        self.hapticsEnabled = hapticsEnabled
        self.volume = volume
    }

    /// Ciò che vale prima che la postazione sia configurata: tutto acceso.
    /// Una postazione muta per sbaglio è peggio di una rumorosa.
    public static let predefinite = EMFeedbackSettings()
}

public extension EnvironmentValues {
    /// Le impostazioni di avviso della postazione.
    @Entry var emFeedbackSettings: EMFeedbackSettings = .predefinite
}

/// Tiene vivo un solo lettore: ricrearlo a ogni suono introduce un ritardo
/// percepibile, e in cucina il ritardo è la differenza fra sentire il richiamo e
/// sentirlo dopo che è già passato qualcuno.
@MainActor
final class EMChimePlayer {
    static let shared = EMChimePlayer()
    private var player: AVAudioPlayer?

    private init() {}

    func play(volume: Int) {
        if player == nil {
            player = try? AVAudioPlayer(data: EMChime.wav())
            player?.prepareToPlay()
        }
        player?.volume = Float(max(0, min(100, volume))) / 100
        player?.currentTime = 0
        player?.play()
    }
}

private struct EMFeedbackModifier<T: Equatable>: ViewModifier {
    let occasion: EMFeedbackOccasion
    let trigger: T
    @Environment(\.emFeedbackSettings) private var settings
    @State private var pulsa = false

    func body(content: Content) -> some View {
        content
            // La pulsazione è per la cucina: rumorosa, luminosa e senza aptica.
            .overlay {
                if pulsa {
                    RoundedRectangle(cornerRadius: EMTheme.cornerRadius)
                        .stroke(EMPalette.accento(occasion == .errore ? .urgenza : .richiamo),
                                lineWidth: 4)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .sensoryFeedback(occasion.sensory, trigger: trigger) { _, _ in
                settings.hapticsEnabled
            }
            .onChange(of: trigger) { _, _ in
                if settings.soundEnabled && occasion.suona {
                    EMChimePlayer.shared.play(volume: settings.volume)
                }
                // L'annuncio non dipende dalle impostazioni: chi usa VoiceOver
                // deve sapere cosa e' successo anche a suono e aptica spenti.
                AccessibilityNotification.Announcement(occasion.annuncio).post()
                withAnimation(.easeOut(duration: 0.15)) { pulsa = true }
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    withAnimation(.easeIn(duration: 0.3)) { pulsa = false }
                }
            }
    }
}

extension EMFeedbackOccasion {
    /// Cosa VoiceOver dice quando l'occasione scatta. Risolta qui, contro il
    /// bundle del pacchetto: una `LocalizedStringResource` costruita dentro un
    /// pacchetto cercherebbe la traduzione nel bundle principale.
    var annuncio: String {
        switch self {
        case .confermato: String(localized: "Fatto", bundle: .module)
        case .avanzato: String(localized: "Avanzato", bundle: .module)
        case .irreversibile: String(localized: "Emesso", bundle: .module)
        case .errore: String(localized: "Errore", bundle: .module)
        case .richiamo: String(localized: "Nuova comanda", bundle: .module)
        }
    }
}

public extension View {
    /// Fa sentire un'occasione quando `trigger` cambia.
    ///
    /// Rende aptica dove il motore c'è, suono dove non c'è, una pulsazione
    /// sempre, e **sempre** un annuncio a VoiceOver — che è la parte che oggi
    /// non esiste affatto.
    func emFeedback<T: Equatable>(_ occasion: EMFeedbackOccasion,
                                  trigger: T) -> some View {
        modifier(EMFeedbackModifier(occasion: occasion, trigger: trigger))
    }
}
```

- [ ] **Step 6: Crea il catalogo di stringhe del pacchetto**

`EMDesignSystem` non ha ancora un `.xcstrings` né `defaultLocalization`. Aggiungi in `Package.swift`, dopo `name:`:

```swift
    defaultLocalization: "it",
```

E crea `Packages/EMDesignSystem/Sources/EMDesignSystem/Localizable.xcstrings`:

```json
{
  "sourceLanguage" : "it",
  "strings" : {
    "Avanzato" : {},
    "Emesso" : {},
    "Errore" : {},
    "Fatto" : {},
    "Nuova comanda" : {}
  },
  "version" : "1.0"
}
```

- [ ] **Step 7: Esegui i test e la build**

Run: `cd Packages/EMDesignSystem && swift test`
Expected: PASS.

- [ ] **Step 8: Commit**

```bash
git add Packages/EMDesignSystem/
git commit -m "feat(design): il feedback e' un'occasione, e in cucina diventa suono"
```

---

### Task 6: `EMNotice`

Trentaquattro punti colorano a mano un testo di stato, più sei file con banner di vetro o alert. Nessuno si somiglia, e il banner bianco-su-vetro-rosso non può promettere un contrasto — il vetro prende il colore di ciò che ha sotto.

**Files:**
- Create: `Packages/EMDesignSystem/Sources/EMDesignSystem/EMNotice.swift`
- Modify: `Packages/EMDesignSystem/Sources/EMDesignSystem/Localizable.xcstrings`

**Interfaces:**
- Consumes: `EMStatusRole`, `EMPalette`, `EMTapTarget`
- Produces:
  - `enum EMNoticeKind: Sendable, CaseIterable` — `errore`, `avviso`, `conferma`, `informazione`, con `var role: EMStatusRole` e `var symbol: String`
  - `struct EMNoticeState: Sendable, Equatable, Identifiable` — `kind`, `text: String`, `azione: EMNoticeAction?`
  - `struct EMNoticeAction: Sendable, Equatable` — `title: String`, `disabled: Bool`, e un `id` per l'uguaglianza (la chiusura non è `Equatable`)
  - `struct EMNotice: View` — la presentazione inline
  - `extension View { func emNotice(_ state: Binding<EMNoticeState?>, azione: (() -> Void)? = nil) -> some View }` — la presentazione a comparsa

- [ ] **Step 1: Scrivi `EMNotice`**

Non c'è un test unitario sensato per una view di presentazione: la garanzia sta nel contrasto (già provato in Task 1) e nelle preview. Il test qui è il lint della Task 8, che impedisce di ricominciare a colorare errori a mano.

```swift
// Packages/EMDesignSystem/Sources/EMDesignSystem/EMNotice.swift
import SwiftUI

/// Che tipo di avviso è.
public enum EMNoticeKind: Sendable, CaseIterable {
    case errore, avviso, conferma, informazione

    /// Il ruolo da cui prende colore e forma.
    public var role: EMStatusRole {
        switch self {
        case .errore: .urgenza
        case .avviso: .attesa
        case .conferma: .quiete
        case .informazione: .corso
        }
    }

    public var symbol: String {
        switch self {
        case .errore: "exclamationmark.triangle.fill"
        case .avviso: "exclamationmark.circle.fill"
        case .conferma: "checkmark.circle.fill"
        case .informazione: "info.circle.fill"
        }
    }

    /// Se sparisce da solo. Una conferma sì; un errore no, o lo si perde mentre
    /// si guarda altrove.
    public var sparisceDaSolo: Bool { self == .conferma }
}

/// L'azione di riparo che un avviso può portare con sé — la «Ristampa» di sala
/// è esattamente questa cosa.
public struct EMNoticeAction: Sendable, Equatable {
    public let title: String
    public let disabled: Bool

    public init(title: String, disabled: Bool = false) {
        self.title = title
        self.disabled = disabled
    }
}

/// Un avviso da mostrare.
public struct EMNoticeState: Sendable, Equatable, Identifiable {
    public let id = UUID()
    public var kind: EMNoticeKind
    public var text: String
    public var azione: EMNoticeAction?

    public init(_ kind: EMNoticeKind, _ text: String, azione: EMNoticeAction? = nil) {
        self.kind = kind
        self.text = text
        self.azione = azione
    }

    public static func == (a: EMNoticeState, b: EMNoticeState) -> Bool {
        a.kind == b.kind && a.text == b.text && a.azione == b.azione
    }
}

/// L'avviso, disegnato. Da usare inline — dentro una `Form`, sotto un campo —
/// oppure lasciato comporre a ``SwiftUI/View/emNotice(_:azione:)``.
///
/// Il contrasto qui è garantito perché fondo e testo sono token con un test
/// dietro: è la ragione per cui questo componente non usa il Liquid Glass, che
/// prende il colore di ciò che ha sotto e non può promettere nulla.
public struct EMNotice: View {
    private let state: EMNoticeState
    private let azione: (() -> Void)?

    public init(_ state: EMNoticeState, azione: (() -> Void)? = nil) {
        self.state = state
        self.azione = azione
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: state.kind.symbol)
                .foregroundStyle(EMPalette.accento(state.kind.role))
            Text(state.text)
                .foregroundStyle(EMPalette.suFondo)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let azioneState = state.azione, let azione {
                Button(azioneState.title, action: azione)
                    .buttonStyle(.bordered)
                    .disabled(azioneState.disabled)
                    .emTapTarget(.compatto)
            }
        }
        .padding(12)
        .background(EMPalette.fondo(state.kind.role),
                    in: RoundedRectangle(cornerRadius: EMTheme.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: EMTheme.cornerRadius)
                .stroke(EMPalette.accento(state.kind.role), lineWidth: 1.5)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(state.kind == .errore ? .isStaticText : [])
    }
}

private struct EMNoticeOverlay: ViewModifier {
    @Binding var state: EMNoticeState?
    let azione: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let corrente = state {
                    EMNotice(corrente, azione: azione)
                        .padding()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .task(id: corrente.id) {
                            guard corrente.kind.sparisceDaSolo else { return }
                            try? await Task.sleep(for: .seconds(3))
                            withAnimation { state = nil }
                        }
                }
            }
            .animation(.snappy, value: state)
            // Un avviso che compare mentre si guarda altrove va detto, non solo
            // disegnato: e' la meta' che oggi manca in tutte e sei le varianti.
            .onChange(of: state) { _, nuovo in
                guard let nuovo else { return }
                AccessibilityNotification.Announcement(nuovo.text).post()
            }
    }
}

public extension View {
    /// Mostra un avviso in fondo alla schermata, se ce n'è uno.
    func emNotice(_ state: Binding<EMNoticeState?>,
                  azione: (() -> Void)? = nil) -> some View {
        modifier(EMNoticeOverlay(state: state, azione: azione))
    }
}

#if DEBUG
// @MainActor per la stessa ragione di EMStatusBadge: una proprietà globale è
// nonisolated e costruire view da lì fa warning sotto Swift 6.
@MainActor private var tutti: some View {
    VStack(spacing: 12) {
        EMNotice(EMNoticeState(.errore, "Stampa fallita sulla stampante di cucina",
                               azione: EMNoticeAction(title: "Ristampa"))) {}
        EMNotice(EMNoticeState(.avviso, "Tre piatti sono esauriti"))
        EMNotice(EMNoticeState(.conferma, "Comanda inviata"))
        EMNotice(EMNoticeState(.informazione, "Listino serale attivo dalle 19:00"))
    }.padding()
}

#Preview("Chiaro") { tutti }
#Preview("Scuro") { tutti.preferredColorScheme(.dark) }
#Preview("Dynamic Type massimo") {
    tutti.environment(\.dynamicTypeSize, .accessibility5)
}
#endif
```

- [ ] **Step 2: Compila**

Run: `cd Packages/EMDesignSystem && swift build`
Expected: build pulita.

- [ ] **Step 3: Esegui tutti i test**

Run: `cd Packages/EMDesignSystem && swift test`
Expected: PASS.

- [ ] **Step 4: Commit**

```bash
git add Packages/EMDesignSystem/Sources/EMDesignSystem/EMNotice.swift
git commit -m "feat(design): un avviso solo, con il contrasto garantito invece che sperato"
```

---

### Task 7: `EMMoneyText`

Diciassette punti antepongono `"€ "` a mano a un `Money.formatted()` che il simbolo non ce l'ha, e VoiceOver legge numeri nudi.

**Files:**
- Create: `Packages/EMDesignSystem/Sources/EMDesignSystem/EMMoneyText.swift`
- Create: `Packages/EMDesignSystem/Tests/EMDesignSystemTests/MoneyTextTests.swift`

**Interfaces:**
- Produces:
  - `enum EMMoney { static let currencyCode = "EUR"; static func testo(cents: Int, locale: Locale) -> String }`
  - `struct EMMoneyText: View` con `init(cents: Int, stile: Stile = .normale)` e `enum Stile { case normale, totale }`

- [ ] **Step 1: Scrivi il test**

```swift
// Packages/EMDesignSystem/Tests/EMDesignSystemTests/MoneyTextTests.swift
import Foundation
import Testing
@testable import EMDesignSystem

/// Il formato non lo scriviamo noi: lo chiediamo al sistema, che conosce
/// separatori e posizione del simbolo di ogni lingua. Qui si prova che glielo
/// stiamo davvero chiedendo — con la lingua fissata, o su un simulatore inglese
/// il test fallirebbe per il motivo sbagliato.
struct MoneyTextTests {
    private let italiano = Locale(identifier: "it_IT")

    @Test func italianPutsTheSymbolAfterTheAmount() {
        let testo = EMMoney.testo(cents: 1250, locale: italiano)
        #expect(testo.contains("12,50"))
        #expect(testo.contains("€"))
        #expect(testo.hasSuffix("€"))
    }

    @Test func centsBelowOneEuroKeepBothDecimals() {
        #expect(EMMoney.testo(cents: 5, locale: italiano).contains("0,05"))
        #expect(EMMoney.testo(cents: 50, locale: italiano).contains("0,50"))
    }

    /// I resi sono importi negativi e devono restare riconoscibili come tali.
    @Test func refundsKeepTheirSign() {
        let testo = EMMoney.testo(cents: -1250, locale: italiano)
        #expect(testo.contains("12,50"))
        #expect(testo.contains("-") || testo.contains("−"))
    }

    @Test func zeroIsNotEmpty() {
        #expect(EMMoney.testo(cents: 0, locale: italiano).contains("0,00"))
    }

    // Il denaro resta in centesimi interi fino all'ultimo passo: se qui entrasse
    // un Double, 1_000_000_01 centesimi tornerebbero arrotondati.
    @Test func largeAmountsStayExact() {
        #expect(EMMoney.testo(cents: 100_000_001, locale: italiano).contains("000.000,01"))
    }
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

Run: `cd Packages/EMDesignSystem && swift test --filter MoneyTextTests`
Expected: FAIL con `cannot find 'EMMoney' in scope`.

- [ ] **Step 3: Scrivi `EMMoneyText`**

```swift
// Packages/EMDesignSystem/Sources/EMDesignSystem/EMMoneyText.swift
import SwiftUI

/// Come si scrivono i soldi.
///
/// Prende **centesimi interi** e non un `Money`: `Money` vive in `EMHardwareKit`,
/// e farlo entrare qui trascinerebbe l'hardware dentro il design system. Il
/// valore resta esatto perché la conversione passa da `Decimal`, mai da `Double`.
public enum EMMoney {
    /// La valuta del locale. Un posto solo, per il giorno che non fosse l'euro.
    public static let currencyCode = "EUR"

    /// L'importo come va mostrato, simbolo compreso.
    ///
    /// Il formato lo decide il sistema: in italiano `"12,50 €"`, altrove il
    /// simbolo sta davanti e il separatore è un punto. Scriverlo a mano — come
    /// facevano diciassette punti dell'app — significa sbagliarlo appena la
    /// lingua cambia, e far leggere a VoiceOver un numero senza unità.
    public static func testo(cents: Int, locale: Locale = .current) -> String {
        (Decimal(cents) / 100).formatted(
            .currency(code: currencyCode).locale(locale))
    }
}

/// Un importo a schermo: formattato, incolonnabile, e leggibile da VoiceOver
/// come una somma di denaro invece che come un numero.
public struct EMMoneyText: View {
    /// Quanto pesa questo importo nella schermata.
    public enum Stile: Sendable {
        /// Una riga qualsiasi.
        case normale
        /// Il totale: è il numero che si cerca guardando lo scontrino.
        case totale
    }

    private let cents: Int
    private let stile: Stile
    @Environment(\.locale) private var locale

    public init(cents: Int, stile: Stile = .normale) {
        self.cents = cents
        self.stile = stile
    }

    public var body: some View {
        Text(EMMoney.testo(cents: cents, locale: locale))
            .font(stile == .totale ? .title3.bold() : .body)
            .monospacedDigit()
            .foregroundStyle(cents < 0 ? AnyShapeStyle(EMPalette.accento(.urgenza))
                                       : AnyShapeStyle(.primary))
    }
}

#if DEBUG
#Preview("Importi", traits: .sizeThatFitsLayout) {
    VStack(alignment: .trailing, spacing: 8) {
        EMMoneyText(cents: 5)
        EMMoneyText(cents: 1250)
        EMMoneyText(cents: 12_345_67, stile: .totale)
        EMMoneyText(cents: -1250)     // un reso
    }.padding()
}
#endif
```

- [ ] **Step 4: Esegui i test**

Run: `cd Packages/EMDesignSystem && swift test --filter MoneyTextTests`
Expected: PASS, 5 test.

Se `largeAmountsStayExact` fallisce sul separatore delle migliaia, verifica che il locale del test sia `it_IT` e non quello di sistema: la stringa attesa è con il punto come separatore di migliaia.

- [ ] **Step 5: Commit**

```bash
git add Packages/EMDesignSystem/Sources/EMDesignSystem/EMMoneyText.swift \
        Packages/EMDesignSystem/Tests/EMDesignSystemTests/MoneyTextTests.swift
git commit -m "feat(design): i soldi si scrivono in un posto solo, unita' compresa"
```

---

### Task 8: il lint, con l'allowlist che dichiara il debito

Il pezzo che impedisce a questo piano di essere rifatto fra due piani. Nasce adesso, prima della conversione, con un'allowlist che elenca **ogni file non ancora convertito**: ogni task della Parte C ne cancella le proprie righe, e quando l'allowlist è vuota la conversione è finita per davvero.

**Files:**
- Create: `scripts/check_ui.sh`
- Create: `scripts/ui_allowlist.txt`
- Modify: `scripts/verify.sh` (aggancio, **fuori** da `EM_IT=1`: è grep, non gli serve il database)

**Interfaces:**
- Produces: `scripts/check_ui.sh` che esce non-zero se un file fuori allowlist viola una delle quattro regole.

- [ ] **Step 1: Scrivi il lint**

```bash
#!/bin/bash
# scripts/check_ui.sh
# Tiene fatta la conversione del Piano 11.
#
# E' grep e non analisi statica, di proposito: costa niente, gira ovunque e
# prende esattamente le regressioni che ci interessano. Le eccezioni sono
# dichiarate in scripts/ui_allowlist.txt, un file per riga; l'allowlist nasce
# piena (tutto cio' che il Piano 11 deve ancora convertire) e si svuota task
# dopo task. Quando e' vuota, la conversione e' finita.
set -euo pipefail
cd "$(dirname "$0")/.."

ALLOWLIST="scripts/ui_allowlist.txt"
FALLITO=0

# I file da controllare: le view, escluso il design system stesso -- che i
# colori e il vetro li definisce, e' il suo mestiere.
#
# Niente `mapfile`: /bin/bash su macOS e' la 3.2 e non ce l'ha. Un file
# temporaneo e un `while read` funzionano ovunque.
ELENCO="$(mktemp)"
trap 'rm -f "$ELENCO"' EXIT
find App Packages -name "*.swift" \
     -not -path "*/.build/*" -not -path "*/Tests/*" \
     -not -path "Packages/EMDesignSystem/*" | sort > "$ELENCO"

esente() {
  grep -qxF "$1" "$ALLOWLIST" 2>/dev/null
}

segnala() {
  echo "  $1:$2: $3" >&2
  FALLITO=1
}

while read -r file; do
  [ -z "$file" ] && continue
  esente "$file" && continue

  # 1. Nessun colore di sistema nominato: si nomina un ruolo, non una tinta.
  while IFS=: read -r n riga; do
    [ -z "$n" ] && continue
    segnala "$file" "$n" "colore di sistema: usa EMPalette.accento(.ruolo) —${riga:0:60}"
  done < <(grep -nE '(Color\.|\.)(orange|blue|red|green|yellow|purple|pink|teal|indigo|mint|brown)\b' "$file" \
           | grep -vE '//|EMStatusRole|\.role' || true)

  # 2. Nessun euro scritto a mano: c'e' EMMoneyText.
  while IFS=: read -r n riga; do
    [ -z "$n" ] && continue
    segnala "$file" "$n" "euro a mano: usa EMMoneyText(cents:) —${riga:0:60}"
  done < <(grep -n '€' "$file" | grep -v '//' || true)

  # 3. Il Liquid Glass sta in un posto solo, il tastierino. Il vetro prende il
  #    colore di cio' che ha sotto: un contrasto garantito non lo puo' promettere.
  while IFS=: read -r n riga; do
    [ -z "$n" ] && continue
    segnala "$file" "$n" "glassEffect fuori da PinPadView —${riga:0:60}"
  done < <(grep -n 'glassEffect' "$file" | grep -v '//' || true)

  # 4. Niente opacita' su un colore di stato: da' un risultato diverso a seconda
  #    di cosa ha sotto, ed e' perche' al buio i riempimenti sparivano.
  while IFS=: read -r n riga; do
    [ -z "$n" ] && continue
    segnala "$file" "$n" "opacity su un colore: usa EMPalette.fondo(.ruolo) —${riga:0:60}"
  done < <(grep -nE '(Color|accento|fondo)[^)]*\.opacity\(' "$file" | grep -v '//' || true)
done < "$ELENCO"

# Un'allowlist che nomina file spariti mente: dice che c'e' debito dove non ce
# n'e' piu', e nasconde quello vero.
while read -r riga; do
  [ -z "$riga" ] && continue
  case "$riga" in \#*) continue ;; esac
  if [ ! -f "$riga" ]; then
    echo "  allowlist: '$riga' non esiste piu', togli la riga" >&2
    FALLITO=1
  fi
done < "$ALLOWLIST"

if [ "$FALLITO" -ne 0 ]; then
  echo "CHECK UI FALLITO" >&2
  exit 1
fi

RIMASTI=$(grep -cvE '^\s*(#|$)' "$ALLOWLIST" || true)
echo "CHECK UI OK (${RIMASTI} file ancora da convertire)"
```

- [ ] **Step 2: Genera l'allowlist iniziale**

```bash
chmod +x scripts/check_ui.sh
{
  echo "# File non ancora convertiti al design system (Piano 11)."
  echo "# Ogni task della Parte C cancella le proprie righe. Quando resta solo"
  echo "# questa intestazione, la conversione e' finita."
  find App Packages -name "*.swift" \
       -not -path "*/.build/*" -not -path "*/Tests/*" \
       -not -path "Packages/EMDesignSystem/*" | sort
} > scripts/ui_allowlist.txt
```

- [ ] **Step 3: Verifica che il lint passi con l'allowlist piena**

Run: `./scripts/check_ui.sh`
Expected: `CHECK UI OK (N file ancora da convertire)` con N intorno a 90.

- [ ] **Step 4: Verifica che il lint morda davvero**

Togli una riga dall'allowlist e controlla che protesti:

```bash
grep -v 'Packages/EMFloorPlanManager/Sources/EMFloorPlanManager/FloorPlanView.swift' \
  scripts/ui_allowlist.txt > /tmp/al.txt && cp /tmp/al.txt scripts/ui_allowlist.txt
./scripts/check_ui.sh; echo "uscita: $?"
```
Expected: elenca le violazioni di `FloorPlanView.swift` (righe 73, 74, 75, 97, 109) e `uscita: 1`.

Poi rimetti la riga:

```bash
echo "Packages/EMFloorPlanManager/Sources/EMFloorPlanManager/FloorPlanView.swift" >> scripts/ui_allowlist.txt
sort -o scripts/ui_allowlist.txt scripts/ui_allowlist.txt
./scripts/check_ui.sh
```
Expected: `CHECK UI OK`.

Nota: `sort` sposta le righe di commento; riportale in cima a mano se serve.

- [ ] **Step 5: Aggancia a `verify.sh`**

In `scripts/verify.sh`, subito **prima** di `echo "== Package tests =="` (è il controllo più veloce, tanto vale che fallisca per primo):

```bash
echo "== UI lint =="
./scripts/check_ui.sh
```

- [ ] **Step 6: Commit**

```bash
git add scripts/check_ui.sh scripts/ui_allowlist.txt scripts/verify.sh
git commit -m "test(ui): un lint che tiene la conversione fatta, e un'allowlist che dice quanto manca"
```

---

# Parte B — i vocabolari di dominio

### Task 9: la sala — `EMStatus(table:)` e la precedenza

Qui muore E1. Oggi `FloorPlanView.tint(_:)` è una catena di `if` dentro una view, quindi non è provabile; e la capsula «al passe» disegna un secondo segnale sopra il primo, con lo stesso blu del «prenotato».

**Files:**
- Create: `Packages/EMFloorPlanManager/Sources/EMFloorPlanManager/TableStatus+EMStatus.swift`
- Create: `Packages/EMFloorPlanManager/Tests/EMFloorPlanManagerTests/TableStatusMappingTests.swift`

**Interfaces:**
- Consumes: `EMCore.TableStatus`, `EMDesignSystem.EMStatus`
- Produces: `extension EMStatus { init(table: TableStatus) }` e `enum PrecedenzaTavolo { static let daServire = 3, occupato = 2, prenotato = 1, libero = 0 }`

- [ ] **Step 1: Scrivi il test**

```swift
// Packages/EMFloorPlanManager/Tests/EMFloorPlanManagerTests/TableStatusMappingTests.swift
import Foundation
import Testing
import EMCore
import EMDesignSystem
@testable import EMFloorPlanManager

/// La regola di precedenza della mappa, finalmente provabile.
///
/// Era una catena di `if` dentro `FloorPlanView.tint(_:)`: funzionava, ma non
/// c'era modo di dimostrarlo, e il caso che sbagliava — occupato **e** con
/// piatti al passe — era proprio quello che mostrava due colori insieme.
struct TableStatusMappingTests {
    private func tavolo(occupied: Bool = false, reservedAt: Date? = nil,
                        readyCount: Int = 0) -> TableStatus {
        TableStatus(tableId: UUID(), roomId: UUID(), name: "7", seats: 4,
                    posX: 0, posY: 0, shape: "square",
                    orderId: occupied ? UUID() : nil,
                    covers: occupied ? 4 : nil,
                    openedAt: occupied ? Date() : nil,
                    occupied: occupied, reservedAt: reservedAt,
                    reservedName: reservedAt != nil ? "Bianchi" : nil,
                    readyCount: readyCount)
    }

    @Test func anEmptyTableIsAtRest() {
        #expect(EMStatus(table: tavolo()).role == .quiete)
    }

    @Test func aBookedTableIsScheduledNotUrgent() {
        #expect(EMStatus(table: tavolo(reservedAt: Date())).role == .programmato)
    }

    /// Gente che mangia è servizio normale, non un allarme: era arancione e
    /// diventa `corso`.
    @Test func anOccupiedTableIsWorkInProgress() {
        #expect(EMStatus(table: tavolo(occupied: true)).role == .corso)
    }

    /// **Il caso che rompeva la mappa.** Prima: arancione con sopra una capsula
    /// blu, e il blu era anche il colore del prenotato. Adesso è uno stato solo.
    @Test func aTableWithFoodAtThePassIsASingleLoudState() {
        let stato = EMStatus(table: tavolo(occupied: true, readyCount: 3))
        #expect(stato.role == .richiamo)
        #expect(stato.priority == PrecedenzaTavolo.daServire)
    }

    @Test func servingBeatsEverythingElse() {
        let tutto = tavolo(occupied: true, reservedAt: Date(), readyCount: 1)
        #expect(EMStatus(table: tutto).role == .richiamo)
    }

    /// Un tavolo in servizio resta in servizio anche se ha una prenotazione più
    /// tardi: la sala perderebbe di vista chi sta mangiando adesso.
    @Test func serviceNowBeatsABookingLater() {
        let stato = EMStatus(table: tavolo(occupied: true, reservedAt: Date()))
        #expect(stato.role == .corso)
    }

    @Test func prioritiesAreStrictlyOrdered() {
        #expect(PrecedenzaTavolo.daServire > PrecedenzaTavolo.occupato)
        #expect(PrecedenzaTavolo.occupato > PrecedenzaTavolo.prenotato)
        #expect(PrecedenzaTavolo.prenotato > PrecedenzaTavolo.libero)
    }
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

Run: `cd Packages/EMFloorPlanManager && swift test --filter TableStatusMappingTests`
Expected: FAIL con `cannot find 'PrecedenzaTavolo' in scope`.

- [ ] **Step 3: Scrivi la conversione**

```swift
// Packages/EMFloorPlanManager/Sources/EMFloorPlanManager/TableStatus+EMStatus.swift
import EMCore
import EMDesignSystem

/// Quale stato vince, quando su un tavolo ne valgono due.
///
/// Era una catena di `if` dentro la view. Qui è una costante pubblica, quindi si
/// può provare — e infatti il caso che sbagliava era proprio quello che nessuno
/// aveva mai potuto asserire.
public enum PrecedenzaTavolo {
    /// Ha piatti pronti al passe: è la sola informazione che chiede un'azione
    /// immediata, quindi passa davanti a tutto.
    public static let daServire = 3
    public static let occupato = 2
    public static let prenotato = 1
    public static let libero = 0
}

public extension EMStatus {
    /// Lo stato di un tavolo, come va mostrato in mappa.
    ///
    /// «Da servire» è uno stato **a sé** e non un badge appiccicato sopra
    /// «occupato»: due segnali sulla stessa piastrella competono, ed è così che
    /// nasceva il tavolo mezzo arancione e mezzo blu.
    init(table: TableStatus) {
        if table.readyCount > 0 {
            self.init(role: .richiamo, symbol: "bell.badge.fill",
                      label: String(localized: "Da servire", bundle: .module),
                      priority: PrecedenzaTavolo.daServire)
        } else if table.occupied {
            self.init(role: .corso, symbol: "person.2.fill",
                      label: String(localized: "Occupato", bundle: .module),
                      priority: PrecedenzaTavolo.occupato)
        } else if table.reservedAt != nil {
            self.init(role: .programmato, symbol: "calendar.badge.clock",
                      label: String(localized: "Prenotato", bundle: .module),
                      priority: PrecedenzaTavolo.prenotato)
        } else {
            self.init(role: .quiete, symbol: "checkmark",
                      label: String(localized: "Libero", bundle: .module),
                      priority: PrecedenzaTavolo.libero)
        }
    }
}
```

Aggiungi le quattro chiavi (`Da servire`, `Occupato`, `Prenotato`, `Libero`) a
`Packages/EMFloorPlanManager/Sources/EMFloorPlanManager/Localizable.xcstrings`,
nella forma già usata dalle altre voci del catalogo.

- [ ] **Step 4: Esegui i test**

Run: `cd Packages/EMFloorPlanManager && swift test`
Expected: PASS, inclusi i test già esistenti di `FloorPlanModelTests` e `CounterRoomTests`.

- [ ] **Step 5: Commit**

```bash
git add Packages/EMFloorPlanManager/
git commit -m "feat(sala): la precedenza dei tavoli e' una costante provabile, non un if in una view"
```

---

### Task 10: la cucina — `EMStatus(line:)` e `WaitLevel`

`WaitLevel+Color.swift` restituisce un `Color`; diventa un ruolo. E le righe pronte, che oggi in cucina non hanno colore affatto, ne prendono uno.

**Files:**
- Delete: `Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/WaitLevel+Color.swift`
- Create: `Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/WaitLevel+Status.swift`
- Create: `Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/LineStatus+EMStatus.swift`
- Create: `Packages/EMKitchenDisplay/Tests/EMKitchenDisplayTests/StatusMappingTests.swift`

**Interfaces:**
- Consumes: `EMCore.OrderLineStatus`, `WaitLevel`, `EMDesignSystem.EMStatus`
- Produces: `extension WaitLevel { var status: EMStatus }`, `extension EMStatus { init(line: OrderLineStatus) }`

- [ ] **Step 1: Scrivi il test**

```swift
// Packages/EMKitchenDisplay/Tests/EMKitchenDisplayTests/StatusMappingTests.swift
import Testing
import EMCore
import EMDesignSystem
@testable import EMKitchenDisplay

struct StatusMappingTests {
    /// Il semaforo dell'attesa: verde, ambra, rosso. È lo stesso vocabolario
    /// delle scadenze in magazzino, e adesso lo è per costruzione.
    @Test func theWaitTrafficLightKeepsItsMeaning() {
        #expect(WaitLevel.calmo.status.role == .quiete)
        #expect(WaitLevel.attesa.status.role == .attesa)
        #expect(WaitLevel.ritardo.status.role == .urgenza)
    }

    @Test func everyWaitLevelSpeaks() {
        // Il pallino d'attesa era un `Circle` muto e il lettore lo saltava.
        for livello in WaitLevel.allCases {
            #expect(!livello.status.symbol.isEmpty)
        }
    }

    @Test func lineStatusesWalkFromWaitingToDone() {
        #expect(EMStatus(line: .inviata).role == .attesa)
        #expect(EMStatus(line: .inPreparazione).role == .corso)
        #expect(EMStatus(line: .servita).role == .neutro)
    }

    /// Una riga pronta al passe si sta raffreddando: è la definizione di
    /// `richiamo`. Oggi in cucina non ha colore affatto.
    @Test func aReadyLineCallsForSomeone() {
        #expect(EMStatus(line: .pronta).role == .richiamo)
    }

    /// Dentro un vocabolario i simboli non si ripetono: è la garanzia che regge
    /// quando il colore non arriva — daltonismo, sole a picco, schermo sbiadito.
    @Test func symbolsAreDistinctWithinTheVocabulary() {
        let simboli = OrderLineStatus.allCases.map { EMStatus(line: $0).symbol }
        #expect(Set(simboli).count == OrderLineStatus.allCases.count)
    }
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

Run: `cd Packages/EMKitchenDisplay && swift test --filter StatusMappingTests`
Expected: FAIL con `value of type 'WaitLevel' has no member 'status'`.

- [ ] **Step 3: Sostituisci `WaitLevel+Color.swift`**

```bash
git rm Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/WaitLevel+Color.swift
```

```swift
// Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/WaitLevel+Status.swift
import EMDesignSystem

public extension WaitLevel {
    /// L'escalation dell'attesa nel vocabolario comune: in tempo, in accumulo,
    /// in ritardo. Prima era un `Color` scelto qui; adesso è un significato, e il
    /// colore lo decide la tavolozza — la stessa che usa il magazzino per le
    /// scadenze, che è lo stesso semaforo.
    var status: EMStatus {
        switch self {
        case .calmo: EMStatus(role: .quiete, symbol: "checkmark",
                              label: String(localized: "In tempo", bundle: .module))
        case .attesa: EMStatus(role: .attesa, symbol: "clock",
                               label: String(localized: "In attesa", bundle: .module))
        case .ritardo: EMStatus(role: .urgenza, symbol: "exclamationmark",
                                label: String(localized: "In ritardo", bundle: .module))
        }
    }
}
```

- [ ] **Step 4: Scrivi `LineStatus+EMStatus.swift`**

```swift
// Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/LineStatus+EMStatus.swift
import EMCore
import EMDesignSystem

public extension EMStatus {
    /// Lo stato di una riga di comanda, come lo vede la cucina.
    ///
    /// «Pronta» è `richiamo` e non `quiete`: dal punto di vista della cucina il
    /// lavoro è finito, ma il piatto è al passe che si raffredda, e quello è
    /// esattamente uno stato che chiede a qualcuno di muoversi.
    init(line: OrderLineStatus) {
        switch line {
        case .inviata:
            self.init(role: .attesa, symbol: "tray.and.arrow.down",
                      label: String(localized: "Inviata", bundle: .module))
        case .inPreparazione:
            self.init(role: .corso, symbol: "flame",
                      label: String(localized: "In preparazione", bundle: .module))
        case .pronta:
            self.init(role: .richiamo, symbol: "bell.badge.fill",
                      label: String(localized: "Pronta", bundle: .module))
        case .servita:
            self.init(role: .neutro, symbol: "checkmark.circle",
                      label: String(localized: "Servita", bundle: .module))
        }
    }
}
```

Aggiungi le sette chiavi nuove (`In tempo`, `In attesa`, `In ritardo`, `Inviata`,
`In preparazione`, `Pronta`, `Servita`) al catalogo
`Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/Localizable.xcstrings`.

- [ ] **Step 5: Esegui i test**

Run: `cd Packages/EMKitchenDisplay && swift test`
Expected: FAIL — `KitchenViews.swift` usa ancora `level.color`, che non esiste più.

- [ ] **Step 6: Tampona il richiamo in `KitchenViews.swift`**

La conversione vera della view è la Task 13; qui serve solo che compili. Alle righe 123 e 150, sostituisci `Circle().fill(level.color)` con:

```swift
            EMStatusBadge(level.status, size: .compatto)
```

E aggiungi `import EMDesignSystem` in cima al file.

- [ ] **Step 7: Esegui i test**

Run: `cd Packages/EMKitchenDisplay && swift test`
Expected: PASS.

- [ ] **Step 8: Commit**

```bash
git add -A Packages/EMKitchenDisplay/
git commit -m "feat(cucina): l'attesa e le righe parlano il vocabolario comune, e il pallino non e' piu' muto"
```

---

### Task 11: gli altri sei vocabolari

`ExpiryLevel` e `ReservationStatus` vivono nei loro pacchetti. `TransmissionStatus`, `OrderStatus`, `DeviceHealth` e `ExternalOrderState` nascono in pacchetti che **non conoscono il design system** (`EMCore`, `EMHardwareKit`, `EMIntegrationsKit`) e non devono iniziare adesso: le loro conversioni vanno nell'app, che è il compositore.

**Files:**
- Delete: `Packages/EMInventoryManager/Sources/EMInventoryManager/ExpiryLevel+Color.swift`
- Create: `Packages/EMInventoryManager/Sources/EMInventoryManager/ExpiryLevel+Status.swift`
- Create: `Packages/EMReservations/Sources/EMReservations/ReservationStatus+EMStatus.swift`
- Create: `App/Shell/StatusMapping.swift`
- Create: `AppTests/StatusMappingTests.swift`
- Create: `Packages/EMInventoryManager/Tests/EMInventoryManagerTests/ExpiryStatusTests.swift`

**Interfaces:**
- Produces:
  - `extension ExpiryLevel { var status: EMStatus }`
  - `extension EMStatus { init(reservation: ReservationStatus) }`
  - `extension EMStatus { init(transmission:) }`, `init(order:)`, `init(device:)`, `init(external:)` — nel target app

- [ ] **Step 1: Scrivi i test dei pacchetti**

```swift
// Packages/EMInventoryManager/Tests/EMInventoryManagerTests/ExpiryStatusTests.swift
import Testing
import EMDesignSystem
@testable import EMInventoryManager

struct ExpiryStatusTests {
    /// Lo stesso semaforo dell'attesa in cucina: era una coincidenza fra due file
    /// `+Color`, adesso è la stessa tavolozza per costruzione.
    @Test func expiryUsesTheSameTrafficLightAsTheKitchen() {
        #expect(ExpiryLevel.ok.status.role == .quiete)
        #expect(ExpiryLevel.vicina.status.role == .attesa)
        #expect(ExpiryLevel.scaduta.status.role == .urgenza)
    }

    @Test func symbolsAreDistinct() {
        let simboli = ExpiryLevel.allCases.map(\.status.symbol)
        #expect(Set(simboli).count == ExpiryLevel.allCases.count)
    }
}
```

- [ ] **Step 2: Sostituisci `ExpiryLevel+Color.swift`**

```bash
git rm Packages/EMInventoryManager/Sources/EMInventoryManager/ExpiryLevel+Color.swift
```

```swift
// Packages/EMInventoryManager/Sources/EMInventoryManager/ExpiryLevel+Status.swift
import EMDesignSystem

public extension ExpiryLevel {
    /// Il semaforo delle scadenze nel vocabolario comune.
    var status: EMStatus {
        switch self {
        case .ok: EMStatus(role: .quiete, symbol: "checkmark",
                           label: String(localized: "In tempo", bundle: .module))
        case .vicina: EMStatus(role: .attesa, symbol: "clock.badge.exclamationmark",
                               label: String(localized: "In scadenza", bundle: .module))
        case .scaduta: EMStatus(role: .urgenza, symbol: "xmark.octagon",
                                label: String(localized: "Scaduto", bundle: .module))
        }
    }
}
```

Nota: `ExpiryLevel.label` era definita dentro `ExpiryLevel+Color.swift`, che qui sparisce. Verifica chi la usa (`grep -rn "\.label" Packages/EMInventoryManager/Sources`) e sostituisci con `.status.label`. Il tipo passa da `LocalizedStringKey` a `String` già risolta: `Text(livello.label)` diventa `Text(livello.status.label)` e continua a compilare, ma con una differenza che conta — prima la chiave veniva risolta contro il bundle **principale**, cioè fuori dal pacchetto, quindi in un'app tradotta avrebbe mancato la traduzione senza dirlo.

- [ ] **Step 3: Scrivi la conversione delle prenotazioni**

```swift
// Packages/EMReservations/Sources/EMReservations/ReservationStatus+EMStatus.swift
import EMCore
import EMDesignSystem

public extension EMStatus {
    /// Lo stato di una prenotazione.
    ///
    /// «Confermata» è `programmato` e non `quiete`: è una cosa che deve ancora
    /// succedere, e la mappa la mostra col colore delle cose future.
    init(reservation: ReservationStatus) {
        switch reservation {
        case .attesa:
            self.init(role: .attesa, symbol: "questionmark.circle",
                      label: String(localized: "Da confermare", bundle: .module))
        case .confermata:
            self.init(role: .programmato, symbol: "calendar.badge.checkmark",
                      label: String(localized: "Confermata", bundle: .module))
        case .arrivata:
            self.init(role: .corso, symbol: "person.fill.checkmark",
                      label: String(localized: "Arrivata", bundle: .module))
        case .noShow:
            self.init(role: .neutro, symbol: "person.slash",
                      label: String(localized: "Non presentato", bundle: .module))
        }
    }
}
```

Aggiungi le chiavi nuove ai cataloghi dei due pacchetti: `In scadenza` e
`Scaduto` in `EMInventoryManager` (`In tempo` c'è già), e le quattro delle
prenotazioni in `EMReservations`.

- [ ] **Step 4: Scrivi le conversioni dell'app**

```swift
// App/Shell/StatusMapping.swift
import EMCore
import EMDesignSystem
import EMHardwareKit
import EMIntegrationsKit

// Le conversioni dei vocabolari che nascono in pacchetti senza design system.
//
// `EMCore`, `EMHardwareKit` ed `EMIntegrationsKit` non conoscono EMDesignSystem
// e non devono iniziare adesso: EMCore e' il livello dei dati, e la stessa
// ragione per cui non ha un catalogo di stringhe vale per i colori. L'app e' il
// compositore, quindi la traduzione sta qui.

// Qui `String(localized:)` non porta `bundle:`: siamo nel target app, e il
// bundle principale e' quello giusto.
extension EMStatus {
    /// L'esito dell'invio all'Agenzia delle Entrate.
    init(transmission: TransmissionStatus) {
        switch transmission {
        case .ok:
            self.init(role: .quiete, symbol: "checkmark.icloud",
                      label: String(localized: "Inviato"))
        case .errore:
            self.init(role: .urgenza, symbol: "exclamationmark.icloud",
                      label: String(localized: "Invio fallito"))
        case .sconosciuto:
            self.init(role: .neutro, symbol: "questionmark.circle",
                      label: String(localized: "Esito sconosciuto"))
        }
    }

    /// Il ciclo di vita di un conto.
    init(order: OrderStatus) {
        switch order {
        case .aperto:
            self.init(role: .corso, symbol: "fork.knife",
                      label: String(localized: "Aperto"))
        case .chiuso:
            self.init(role: .neutro, symbol: "checkmark.circle",
                      label: String(localized: "Chiuso"))
        case .annullato:
            self.init(role: .neutro, symbol: "xmark.circle",
                      label: String(localized: "Annullato"))
        }
    }

    /// Se un dispositivo risponde.
    init(device: DeviceHealth) {
        switch device {
        case .ok:
            self.init(role: .quiete, symbol: "checkmark.circle",
                      label: String(localized: "Pronto"))
        case .failing(let messaggio):
            // Il messaggio del driver e' l'unica cosa che dice *cosa* non va:
            // buttarlo lascerebbe l'operatore davanti a un triangolo rosso muto.
            self.init(role: .urgenza, symbol: "exclamationmark.triangle",
                      label: String(localized: "Non risponde: \(messaggio)"))
        }
    }

    /// Lo stato di un ordine arrivato da un portale esterno.
    init(external: ExternalOrderState) {
        switch external {
        case .accepted:
            self.init(role: .corso, symbol: "checkmark",
                      label: String(localized: "Accettato"))
        case .rejected:
            self.init(role: .urgenza, symbol: "xmark",
                      label: String(localized: "Rifiutato"))
        case .ready:
            self.init(role: .richiamo, symbol: "bag.badge.checkmark",
                      label: String(localized: "Pronto per il ritiro"))
        }
    }
}
```

Aggiungi le undici chiavi a `App/Resources/Localizable.xcstrings`.

- [ ] **Step 5: Scrivi il test dell'app**

```swift
// AppTests/StatusMappingTests.swift
import Testing
import EMCore
import EMDesignSystem
import EMHardwareKit
import EMIntegrationsKit
@testable import EasyManager

/// I quattro vocabolari che l'app traduce per conto di pacchetti che non
/// conoscono il design system.
struct AppStatusMappingTests {
    @Test func aFailedTransmissionIsUrgentAndAnUnknownOneIsNot() {
        #expect(EMStatus(transmission: .ok).role == .quiete)
        #expect(EMStatus(transmission: .errore).role == .urgenza)
        // «Sconosciuto» non è un errore: la RT non ha risposto in modo
        // interpretabile, e colorarlo di rosso manderebbe la cassa a cercare un
        // guasto che non c'è.
        #expect(EMStatus(transmission: .sconosciuto).role == .neutro)
    }

    @Test func aDeliveryOrderReadyForPickupCallsForSomeone() {
        #expect(EMStatus(external: .ready).role == .richiamo)
        #expect(EMStatus(external: .rejected).role == .urgenza)
    }

    @Test func closedAndCancelledLookAlikeButNotIdentical() {
        let chiuso = EMStatus(order: .chiuso), annullato = EMStatus(order: .annullato)
        #expect(chiuso.role == annullato.role)      // entrambi conclusi
        #expect(chiuso.symbol != annullato.symbol)  // ma distinguibili
    }

    @Test func aBrokenDeviceIsUrgent() {
        #expect(EMStatus(device: .failing("niente rete")).role == .urgenza)
        #expect(EMStatus(device: .ok).role == .quiete)
    }
}
```

- [ ] **Step 6: Esegui tutto**

```bash
cd Packages/EMInventoryManager && swift test && cd ../..
cd Packages/EMReservations && swift test && cd ../..
xcodegen generate
xcodebuild test -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' | tail -5
```
Expected: PASS ovunque.

- [ ] **Step 7: Commit**

```bash
git add -A Packages/EMInventoryManager Packages/EMReservations App/Shell/StatusMapping.swift AppTests/
git commit -m "feat(stati): gli undici vocabolari parlano tutti la stessa lingua"
```

---

# Parte C — la conversione

**Regola comune a tutte le task di questa parte.** Ogni task:

1. converte i file elencati;
2. **cancella le proprie righe da `scripts/ui_allowlist.txt`**;
3. esegue `./scripts/check_ui.sh` e lo vede passare;
4. esegue i test del pacchetto (o dell'app) toccato.

Il punto 2 non è burocrazia: è ciò che rende la fine di questo piano una condizione verificabile invece che un'opinione.

**Cosa vuol dire «convertire»**, in concreto:

- ogni colore di sistema diventa `EMPalette.accento(.ruolo)` o un `EMStatusBadge`;
- ogni riga che si tocca prende `.emTapTarget(.riga)` — o `.compatto` in amministrazione;
- ogni `"€ \(...)"` diventa `EMMoneyText(cents:)`;
- ogni errore o messaggio diventa `EMNotice`/`.emNotice(...)`;
- ogni azione che non si torna indietro prende `.emFeedback(.irreversibile, trigger:)`;
- ogni elemento che comunica **solo con il colore** prende un `accessibilityLabel`.

---

### Task 12: la sala

**Files:**
- Modify: `Packages/EMFloorPlanManager/Sources/EMFloorPlanManager/FloorPlanView.swift:63-115`
- Modify: `App/Sections/SalaHomeView.swift:140-196`
- Modify: `App/Sections/ComandeAperteView.swift`
- Modify: `scripts/ui_allowlist.txt` (tre righe in meno)

**Interfaces:**
- Consumes: `EMStatus(table:)` (Task 9), `EMStatusBadge`, `EMNotice`, `EMPalette`, `emTapTarget`, `emFeedback`

- [ ] **Step 1: Converti la piastrella di `FloorPlanView`**

Sostituisci `tint(_:)` (righe 69-76) e `tile(_:)` (righe 78-115) per intero:

```swift
    private func tile(_ table: TableStatus) -> some View {
        let stato = EMStatus(table: table)
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                EMStatusBadge(stato, size: .compatto)
                Text(table.name).font(.title2.bold())
            }
            Text("\(table.seats) posti", bundle: .module).font(.caption)
            if table.occupied {
                Label(String(localized: "\(table.covers ?? 0) coperti", bundle: .module),
                      systemImage: "person.2.fill")
                    .font(.caption2)
            }
            // Il conteggio del passe sta dentro lo stato, non sopra: la piastrella
            // e' gia' tutta del colore del richiamo, e una capsula in piu' era il
            // secondo segnale che competeva col primo.
            if table.readyCount > 0 {
                Text("\(table.readyCount) al passe", bundle: .module)
                    .font(.caption.bold())
            }
            if !table.occupied, let reservedAt = table.reservedAt {
                Label(reservedAt.formatted(date: .omitted, time: .shortened),
                      systemImage: "calendar.badge.clock")
                    .font(.caption2)
                if let name = table.reservedName {
                    Text(name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .foregroundStyle(EMPalette.suFondo)
        .emTapTarget(.primario, allargaInLarghezza: true)
        .frame(minHeight: 96)
        .background(EMPalette.fondo(stato.role),
                    in: RoundedRectangle(cornerRadius: EMTheme.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: EMTheme.cornerRadius)
                .stroke(EMPalette.accento(stato.role), lineWidth: 2)
        }
        // Prima la piastrella si leggeva come stringhe scollegate, con lo stato
        // codificato solo nel colore -- cioe' invisibile al lettore.
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Tavolo \(table.name)", bundle: .module))
        .accessibilityValue(Text(stato.label))
    }
```

- [ ] **Step 2: Converti l'errore di `FloorPlanView`**

Riga 63-65:

```swift
            if let error = model.lastError {
                EMNotice(EMNoticeState(.errore, error)).padding(.horizontal)
            }
```

- [ ] **Step 3: Converti il banner di `SalaHomeView`**

Sostituisci `OrderStatusBanner` (righe 168-196) — via il Liquid Glass, dentro `EMNotice`:

```swift
/// Avviso a comparsa in fondo alla sala. Se l'errore è una stampa fallita porta
/// il pulsante di ristampa.
///
/// Era bianco su vetro tinto: il vetro prende il colore di ciò che ha sotto,
/// quindi il contrasto non si poteva promettere. `EMNotice` usa token con un
/// test dietro.
struct OrderStatusBanner: View {
    let text: String
    let isError: Bool
    var reprint: (() -> Void)? = nil
    var reprintDisabled = false

    var body: some View {
        EMNotice(
            EMNoticeState(isError ? .errore : .conferma, text,
                          azione: reprint == nil ? nil
                            : EMNoticeAction(title: String(localized: "Ristampa"),
                                             disabled: reprintDisabled)),
            azione: reprint)
        .padding()
    }
}
```

Togli le due `@State` (`daAprire`, `copertiProposti`) rimaste dentro `OrderStatusBanner`: non le usava — sono un residuo di un copia-incolla, e il compilatore le segnala come inutilizzate.

- [ ] **Step 4: Converti il badge offline di `SalaHomeView`**

Righe 140-152:

```swift
    @ViewBuilder
    private var offlineBadge: some View {
        if pendingOrders > 0 {
            let stato = EMStatus(role: .attesa, symbol: "arrow.triangle.2.circlepath",
                                 label: "Comande in attesa di invio")
            Label("Offline — \(pendingOrders) comande in attesa",
                  systemImage: "arrow.triangle.2.circlepath")
                .font(.callout.bold())
                .foregroundStyle(EMPalette.suFondo)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(EMPalette.fondo(stato.role), in: Capsule())
                .overlay(Capsule().stroke(EMPalette.accento(stato.role), lineWidth: 1.5))
                .padding(.top, 8)
                .accessibilityLabel(Text(stato.label))
        }
    }
```

- [ ] **Step 5: Aggiungi il feedback all'invio comanda**

In `SalaHomeView`, sul contenitore che osserva `flow.lastMessage`:

```swift
        .emFeedback(.confermato, trigger: flow.lastMessage)
        .emFeedback(.errore, trigger: flow.lastError)
```

- [ ] **Step 6: Converti `ComandeAperteView`**

Applica le regole comuni: `.emTapTarget(.riga)` su ogni riga d'elenco, `EMMoneyText(cents:)` su ogni importo, `EMNotice` su ogni errore, `EMStatus(order:)` per lo stato del conto. Verifica con `grep -nE '€|\.(orange|blue|red|green)' App/Sections/ComandeAperteView.swift` che non resti nulla.

- [ ] **Step 7: Svuota le tre righe di allowlist**

```bash
for f in Packages/EMFloorPlanManager/Sources/EMFloorPlanManager/FloorPlanView.swift \
         App/Sections/SalaHomeView.swift App/Sections/ComandeAperteView.swift; do
  grep -vxF "$f" scripts/ui_allowlist.txt > /tmp/al && mv /tmp/al scripts/ui_allowlist.txt
done
./scripts/check_ui.sh
```
Expected: `CHECK UI OK` con tre file in meno.

- [ ] **Step 8: Esegui i test e la build**

```bash
cd Packages/EMFloorPlanManager && swift test && cd ../..
xcodegen generate && xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'generic/platform=iOS Simulator' build | tail -3
```
Expected: PASS e `BUILD SUCCEEDED`.

- [ ] **Step 9: Commit**

```bash
git add -A Packages/EMFloorPlanManager App/Sections scripts/ui_allowlist.txt
git commit -m "feat(sala): il tavolo con piatti al passe e' uno stato solo, e si legge da lontano"
```

---

### Task 13: il Kitchen Display

La riga del KDS è il controllo più toccato del locale e sta a `padding(6)`. E il suono è un `AudioServicesPlaySystemSound` grezzo.

**Files:**
- Modify: `Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/KitchenViews.swift`
- Modify: `Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/KitchenBoardView.swift:69`
- Modify: `scripts/ui_allowlist.txt` (due righe in meno)

- [ ] **Step 1: Porta le righe alla misura giusta**

In `KitchenLineRow.body`, sostituisci `.padding(6)` e lo sfondo condizionale (righe 125-126):

```swift
        .padding(.horizontal, 8)
        .emTapTarget(.riga, allargaInLarghezza: true)
        .background(line.status == .inPreparazione
                    ? AnyShapeStyle(EMPalette.fondo(.corso)) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: 8))
```

- [ ] **Step 2: Dai uno stato alla riga**

Sostituisci il badge d'attesa (riga 123, già toccata nella Task 10) con la coppia stato-riga più attesa, e togli lo `strikethrough` — che comunicava «pronta» a colpo di sola grafia:

```swift
            Spacer()
            EMStatusBadge(EMStatus(line: line.status), size: .compatto)
            EMStatusBadge(level.status, size: .compatto)
```

E alla riga 113 togli il modificatore `.strikethrough(line.status == .pronta)`.

- [ ] **Step 3: Converti la nota in arancione**

Riga 118-120: la nota di riga usa `.orange` per farsi notare. È un `richiamo` — dice al cuoco che questo piatto non è come gli altri:

```swift
                if let note = line.note, !note.isEmpty {
                    Text(note).font(.caption).italic()
                        .foregroundStyle(EMPalette.accento(.richiamo))
                        .accessibilityLabel(Text("Nota: \(note)", bundle: .module))
                }
```

- [ ] **Step 4: Converti il badge delivery**

Righe 69-75: `.purple` diventa `programmato` — un ordine che esce dal locale è previsto per dopo, non in corso qui:

```swift
                if ticket.channel == .delivery {
                    Text("Delivery", bundle: .module)
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(EMPalette.fondo(.programmato), in: .capsule)
                        .foregroundStyle(EMPalette.accento(.programmato))
                }
```

- [ ] **Step 5: Sostituisci il suono grezzo**

In `KitchenBoardView.swift`, togli la riga 69 (`AudioServicesPlaySystemSound(1007)`) e l'`import AudioToolbox` se resta orfano, poi aggiungi sul corpo della vista:

```swift
        .emFeedback(.richiamo, trigger: board.lines.count)
```

Il richiamo adesso rispetta le impostazioni della postazione, ha un volume, pulsa (che in cucina conta più dell'aptica, visto che l'iPad non ce l'ha) e **si annuncia a VoiceOver** — cosa che il tock di sistema non faceva.

- [ ] **Step 6: Svuota le due righe di allowlist ed esegui**

```bash
for f in Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/KitchenViews.swift \
         Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/KitchenBoardView.swift; do
  grep -vxF "$f" scripts/ui_allowlist.txt > /tmp/al && mv /tmp/al scripts/ui_allowlist.txt
done
./scripts/check_ui.sh
cd Packages/EMKitchenDisplay && swift test && cd ../..
```
Expected: `CHECK UI OK` e test verdi.

- [ ] **Step 7: Commit**

```bash
git add -A Packages/EMKitchenDisplay scripts/ui_allowlist.txt
git commit -m "feat(cucina): la riga si preme davvero, e il richiamo si sente e si annuncia"
```

---

### Task 14: la presa comanda

`OrderTakingView.swift` è 725 righe e i `+`/`−` della quantità stanno a ~22 pt. La conversione va colta per dividerlo: è il file più grande del repo e ogni modifica futura ci passa in mezzo.

**Files:**
- Modify: `Packages/EMOrderTaking/Sources/EMOrderTaking/OrderTakingView.swift`
- Create: `Packages/EMOrderTaking/Sources/EMOrderTaking/OrderTakingRows.swift`
- Create: `Packages/EMOrderTaking/Sources/EMOrderTaking/OrderTakingSheets.swift`
- Modify: `scripts/ui_allowlist.txt` (una riga in meno, tre da non aggiungere)

- [ ] **Step 1: Dividi il file**

Sposta in `OrderTakingRows.swift` le view di riga (la riga della bozza, lo stepper di quantità, la riga del menù) e in `OrderTakingSheets.swift` i fogli modali (varianti, nota, portata, menù composto). `OrderTakingView.swift` resta con la struttura della schermata e lo stato.

Verifica dopo lo spostamento: `wc -l Packages/EMOrderTaking/Sources/EMOrderTaking/OrderTaking*.swift` — nessuno dei tre sopra le ~300 righe.

- [ ] **Step 2: Porta i controlli di quantità alla misura giusta**

Ogni `Button` di `+`/`−`:

```swift
                Button { model.decrementa(riga) } label: {
                    Image(systemName: "minus")
                        .emTapTarget(.riga)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(Text("Togli uno", bundle: .module))
```

Lo stesso per `+` con `"plus"` e `"Aggiungi uno"`. Senza `accessibilityLabel` VoiceOver leggerebbe «più», che non dice di cosa.

- [ ] **Step 3: Converti prezzi, errori e stati**

- ogni importo → `EMMoneyText(cents:)`;
- ogni riga d'elenco → `.emTapTarget(.riga)`;
- ogni errore → `EMNotice`;
- lo stato della riga in bozza → `EMStatusBadge(EMStatus(line: ...))`.

- [ ] **Step 4: Aggiungi il feedback all'invio**

Sul contenitore, dove l'invio conclude:

```swift
        .emFeedback(.irreversibile, trigger: model.ultimoInvio)
```

- [ ] **Step 5: Aggiorna l'allowlist ed esegui**

I due file nuovi **non** vanno aggiunti all'allowlist — nascono convertiti.

```bash
grep -vxF 'Packages/EMOrderTaking/Sources/EMOrderTaking/OrderTakingView.swift' \
  scripts/ui_allowlist.txt > /tmp/al && mv /tmp/al scripts/ui_allowlist.txt
./scripts/check_ui.sh
cd Packages/EMOrderTaking && swift test && cd ../..
```
Expected: `CHECK UI OK` e test verdi.

- [ ] **Step 6: Commit**

```bash
git add -A Packages/EMOrderTaking scripts/ui_allowlist.txt
git commit -m "feat(comande): i tasti della quantita' si prendono al primo colpo, e il file si legge"
```

---

### Task 15: la cassa

**Files:**
- Modify: `Packages/EMCheckout/Sources/EMCheckout/CheckoutView.swift`, `SplitControls.swift`
- Modify: `App/Sections/ContiView.swift`, `VenditaBancoView.swift`, `SospesiDiClienteView.swift`
- Modify: `scripts/ui_allowlist.txt` (cinque righe in meno)

- [ ] **Step 1: Converti gli importi**

`CheckoutView.swift` ha sette `"€ \(...)"` (righe 45, 56, 64, 106, 109, 129) e `SplitControls.swift` uno (riga 17). Ognuno diventa `EMMoneyText(cents:)`; il totale prende `stile: .totale`. Nei bottoni, dove il testo è interpolato, usa `EMMoney.testo(cents:)`:

```swift
                    Button("Contanti — tutto (\(EMMoney.testo(cents: model.outstanding.cents)))") {
```

- [ ] **Step 2: Converti il banner di `VenditaBancoView`**

Righe 85-95: stesso trattamento di `SalaHomeView` — via il vetro, dentro `EMNotice`.

- [ ] **Step 3: Segna il conto sospeso**

In `SospesiDiClienteView` e in `ContiView`, un sospeso è `attesa` — sono soldi che devono ancora rientrare:

```swift
                EMStatusBadge(EMStatus(role: .attesa, symbol: "clock.arrow.circlepath",
                                       label: "Sospeso"), size: .compatto)
```

- [ ] **Step 4: Feedback sulle azioni irreversibili**

Battere lo scontrino non si torna indietro:

```swift
        .emFeedback(.irreversibile, trigger: model.ultimoDocumento)
```

- [ ] **Step 5: Converti errori e tap target**

Ogni `Text(errore).foregroundStyle(.red)` → `EMNotice(EMNoticeState(.errore, errore))`. Ogni riga selezionabile → `.emTapTarget(.riga)`.

- [ ] **Step 6: Aggiorna l'allowlist ed esegui**

```bash
for f in Packages/EMCheckout/Sources/EMCheckout/CheckoutView.swift \
         Packages/EMCheckout/Sources/EMCheckout/SplitControls.swift \
         App/Sections/ContiView.swift App/Sections/VenditaBancoView.swift \
         App/Sections/SospesiDiClienteView.swift; do
  grep -vxF "$f" scripts/ui_allowlist.txt > /tmp/al && mv /tmp/al scripts/ui_allowlist.txt
done
./scripts/check_ui.sh
cd Packages/EMCheckout && swift test && cd ../..
```
Expected: `CHECK UI OK` e test verdi.

- [ ] **Step 7: Commit**

```bash
git add -A Packages/EMCheckout App/Sections scripts/ui_allowlist.txt
git commit -m "feat(cassa): gli importi hanno un'unita', e battere lo scontrino si sente"
```

---

### Task 16: agenda, prenotazioni e clienti

`AgendaView.swift` è il file con più colori nudi del repo: sette.

**Files:**
- Modify: `Packages/EMReservations/Sources/EMReservations/AgendaView.swift`, `ReservationEditor.swift`
- Modify: `Packages/EMLoyalty/Sources/EMLoyalty/ClientiView.swift`
- Modify: `scripts/ui_allowlist.txt` (tre righe in meno)

- [ ] **Step 1: Converti gli stati dell'agenda**

Ogni colore che codifica lo stato di una prenotazione diventa `EMStatusBadge(EMStatus(reservation: ...))` (Task 11). L'etichetta arriva da lì, quindi le stringhe di stato scritte a mano nella view spariscono.

- [ ] **Step 2: Le righe si toccano**

Ogni riga dell'agenda → `.emTapTarget(.riga)`.

- [ ] **Step 3: Converti `ClientiView`**

Il saldo alla riga 106 diventa `EMMoneyText(cents: saldo.balanceCents)`; un saldo a debito esce già rosso perché negativo. Gli errori diventano `EMNotice`.

- [ ] **Step 4: Aggiorna l'allowlist ed esegui**

```bash
for f in Packages/EMReservations/Sources/EMReservations/AgendaView.swift \
         Packages/EMReservations/Sources/EMReservations/ReservationEditor.swift \
         Packages/EMLoyalty/Sources/EMLoyalty/ClientiView.swift; do
  grep -vxF "$f" scripts/ui_allowlist.txt > /tmp/al && mv /tmp/al scripts/ui_allowlist.txt
done
./scripts/check_ui.sh
cd Packages/EMReservations && swift test && cd ../..
cd Packages/EMLoyalty && swift test && cd ../..
```
Expected: `CHECK UI OK` e test verdi.

- [ ] **Step 5: Commit**

```bash
git add -A Packages/EMReservations Packages/EMLoyalty scripts/ui_allowlist.txt
git commit -m "feat(agenda): lo stato di una prenotazione si legge, non si indovina dal colore"
```

---

### Task 17: il magazzino

**Files:**
- Modify: `Packages/EMInventoryManager/Sources/EMInventoryManager/MagazzinoView.swift`, `ScadenzeView.swift`, `ListaSpesaView.swift`
- Modify: `scripts/ui_allowlist.txt` (tre righe in meno)

- [ ] **Step 1: Converti il semaforo delle scadenze**

Ogni `livello.color` → `EMStatusBadge(livello.status, size: .compatto)`; ogni `Text(livello.label)` → `Text(livello.status.label)` (Task 11).

- [ ] **Step 2: Righe, importi ed errori**

`.emTapTarget(.riga)` sulle righe d'elenco, `EMMoneyText(cents:)` sui valori di carico, `EMNotice` sugli errori.

- [ ] **Step 3: Aggiorna l'allowlist ed esegui**

```bash
for f in Packages/EMInventoryManager/Sources/EMInventoryManager/MagazzinoView.swift \
         Packages/EMInventoryManager/Sources/EMInventoryManager/ScadenzeView.swift \
         Packages/EMInventoryManager/Sources/EMInventoryManager/ListaSpesaView.swift; do
  grep -vxF "$f" scripts/ui_allowlist.txt > /tmp/al && mv /tmp/al scripts/ui_allowlist.txt
done
./scripts/check_ui.sh
cd Packages/EMInventoryManager && swift test && cd ../..
```
Expected: `CHECK UI OK` e test verdi.

- [ ] **Step 4: Commit**

```bash
git add -A Packages/EMInventoryManager scripts/ui_allowlist.txt
git commit -m "feat(magazzino): le scadenze usano lo stesso semaforo della cucina"
```

---

### Task 18: amministrazione — menù, listini, coperto

Le schermate di amministrazione non hanno stati da mostrare: prendono avvisi, importi e bersagli.

**Files:**
- Modify: `App/Sections/MenuEditorView.swift`, `MenuListView.swift`, `MenuSearchView.swift`, `ComboEditorView.swift`, `ListiniView.swift`, `CopertoSaleView.swift`
- Modify: `scripts/ui_allowlist.txt` (sei righe in meno)

- [ ] **Step 1: Converti gli avvisi**

Sei `Section { Text(avviso).foregroundStyle(.red) }` (`MenuEditorView:102`, `ComboEditorView:85`, `ListiniView:83` e `:189`, `ResoView:72` — quest'ultima nella Task 19, `CopertoSaleView:38`) diventano:

```swift
                Section { EMNotice(EMNoticeState(.errore, avviso)) }
```

- [ ] **Step 2: Converti gli importi**

`MenuListView:116`, `ListiniView:236`, `MenuSearchView:35`, `ComboEditorView:50`. Il delta di un'opzione combo mantiene il segno:

```swift
                                 : Text("+ ") + Text(EMMoney.testo(cents: opzione.priceDeltaCents))
```

- [ ] **Step 3: `MenuListView:113` — l'esaurito**

Il rosso dell'esaurito è uno stato, non un errore:

```swift
                    EMStatusBadge(EMStatus(role: .neutro, symbol: "xmark.circle",
                                           label: "Esaurito"), size: .compatto)
```

- [ ] **Step 4: Tap target in amministrazione**

Ogni riga tappabile → `.emTapTarget(.compatto)`: qui si lavora seduti, 44 pt bastano.

- [ ] **Step 5: Aggiorna l'allowlist ed esegui**

```bash
for f in App/Sections/MenuEditorView.swift App/Sections/MenuListView.swift \
         App/Sections/MenuSearchView.swift App/Sections/ComboEditorView.swift \
         App/Sections/ListiniView.swift App/Sections/CopertoSaleView.swift; do
  grep -vxF "$f" scripts/ui_allowlist.txt > /tmp/al && mv /tmp/al scripts/ui_allowlist.txt
done
./scripts/check_ui.sh
xcodegen generate && xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'generic/platform=iOS Simulator' build | tail -3
```
Expected: `CHECK UI OK` e `BUILD SUCCEEDED`.

- [ ] **Step 6: Commit**

```bash
git add -A App/Sections scripts/ui_allowlist.txt
git commit -m "feat(admin): menu' e listini parlano la lingua del design system"
```

---

### Task 19: amministrazione — fiscale, hardware, integrazioni

**Files:**
- Modify: `App/Sections/DocumentiView.swift`, `DiagnosticaFiscaleView.swift`, `HardwareAdminView.swift`, `ResoView.swift`, `IncassoView.swift`, `IntegrazioniView.swift`, `PersonaleView.swift`
- Modify: `scripts/ui_allowlist.txt` (sette righe in meno)

- [ ] **Step 1: Converti l'esito di trasmissione**

`DocumentiView.swift:81` e `:187` colorano a mano l'esito dell'invio all'AdE. Diventa `EMStatusBadge(EMStatus(transmission: documento.transmissionStatus))` (Task 11), che porta anche l'etichetta per VoiceOver.

- [ ] **Step 2: L'importo di un reso resta negativo**

`DocumentiView.swift:192` costruisce il segno a mano. `EMMoneyText` lo fa da sé, e lo colora:

```swift
            EMMoneyText(cents: documento.kind == .reso
                        ? -documento.totalCents : documento.totalCents)
```

- [ ] **Step 3: Converti la diagnostica RT**

`DiagnosticaFiscaleView.swift:50`, `:70` (arancione) e `:78` (rosso): il primo è un avviso, il secondo un errore. `EMNotice(EMNoticeState(.avviso, ...))` e `.errore`.

- [ ] **Step 4: Converti lo stato dispositivo**

`HardwareAdminView.swift:37` → `EMStatusBadge(EMStatus(device: salute))`.

- [ ] **Step 5: Converti le integrazioni**

`IntegrazioniView.swift:23`, `:54` (rosso) e `:56` («In lavorazione» in arancione, che è `corso`): i primi due `EMNotice`, il terzo `EMStatusBadge(EMStatus(external: stato))`.

- [ ] **Step 6: Importi**

`IncassoView.swift:24` e `ResoView.swift:48`, `:63` → `EMMoneyText(cents:)`, il totale del reso con `stile: .totale`.

- [ ] **Step 7: Il reso è irreversibile**

`ResoView.swift`, sul contenitore:

```swift
        .emFeedback(.irreversibile, trigger: fatto)
```

- [ ] **Step 8: Aggiorna l'allowlist ed esegui**

```bash
for f in App/Sections/DocumentiView.swift App/Sections/DiagnosticaFiscaleView.swift \
         App/Sections/HardwareAdminView.swift App/Sections/ResoView.swift \
         App/Sections/IncassoView.swift App/Sections/IntegrazioniView.swift \
         App/Sections/PersonaleView.swift; do
  grep -vxF "$f" scripts/ui_allowlist.txt > /tmp/al && mv /tmp/al scripts/ui_allowlist.txt
done
./scripts/check_ui.sh
xcodegen generate && xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'generic/platform=iOS Simulator' build | tail -3
```
Expected: `CHECK UI OK` e `BUILD SUCCEEDED`.

- [ ] **Step 9: Commit**

```bash
git add -A App/Sections scripts/ui_allowlist.txt
git commit -m "feat(admin): l'esito di un invio all'AdE si legge anche col lettore acceso"
```

---

### Task 20: lo shell, il setup e il pannello del feedback

L'ultimo pezzo di conversione, e il posto dove le impostazioni della Task 4 diventano raggiungibili. Vanno nell'`OperatorMenu`, che sta nella toolbar di **ogni** sezione di **ogni** ruolo: è il solo punto dell'app dove una postazione parla di sé.

**Files:**
- Modify: `App/Shell/RoleShellView.swift`, `App/Shell/Toolbars.swift`
- Modify: `App/Application/RootView.swift`, `App/Setup/UnlockView.swift`, `App/Setup/StationSetupView.swift`
- Modify: `App/Application/AppModel.swift` (iniezione delle impostazioni nell'ambiente)
- Modify: `Packages/EMCore/Sources/EMCore/Models.swift` (tre campi su `Station`)
- Modify: `Packages/EMCore/Sources/EMCore/StaffRepository.swift` (la RPC di salvataggio)
- Create: `App/Sections/FeedbackPostazioneView.swift`
- Modify: `scripts/ui_allowlist.txt` (le ultime righe)

- [ ] **Step 1: Aggiungi i tre campi a `Station`**

In `Models.swift`, dentro `struct Station`, dopo `authUserId`:

```swift
    /// Se questa postazione fa sentire i suoni di avviso.
    public let soundEnabled: Bool
    /// Se questa postazione vibra — dove c'è un motore che lo permetta.
    public let hapticsEnabled: Bool
    /// Il volume degli avvisi, da 0 a 100.
    public let soundVolume: Int
```

E in `CodingKeys`:

```swift
        case soundEnabled = "sound_enabled"
        case hapticsEnabled = "haptics_enabled"
        case soundVolume = "sound_volume"
```

- [ ] **Step 2: Aggiungi la scrittura al repository**

In coda a `StationRepository`:

```swift
    /// Cambia le impostazioni di avviso **di questa postazione**.
    ///
    /// Passa da una funzione `security definer` perché la RLS su `stations` è
    /// admin-only: senza, l'iPad della cucina non potrebbe nemmeno abbassarsi il
    /// suono. La funzione tocca solo la riga di chi chiama.
    public func setMyFeedback(soundEnabled: Bool, hapticsEnabled: Bool,
                              volume: Int) async throws {
        // Una struct `Encodable` per i parametri, come ogni altra RPC del
        // repository (vedi `MenuRepository.setSoldOut`).
        struct Params: Encodable {
            let p_sound_enabled: Bool
            let p_haptics_enabled: Bool
            let p_sound_volume: Int
        }
        _ = try await client.rpc("set_my_station_feedback",
            params: Params(p_sound_enabled: soundEnabled,
                           p_haptics_enabled: hapticsEnabled,
                           p_sound_volume: volume)).execute()
    }
```

- [ ] **Step 3: Inietta le impostazioni nell'ambiente**

In `RoleShellView.body`, sul `TabView`:

```swift
        .environment(\.emFeedbackSettings,
                     EMFeedbackSettings(soundEnabled: station.soundEnabled,
                                        hapticsEnabled: station.hapticsEnabled,
                                        volume: station.soundVolume))
```

- [ ] **Step 4: Scrivi il pannello**

```swift
// App/Sections/FeedbackPostazioneView.swift
import SwiftUI
import EMCore
import EMDesignSystem

/// Come questa postazione vuole essere avvisata.
///
/// Ogni postazione regola i propri: il KDS della cucina può suonare mentre
/// l'iPhone di sala tace. Senza questa schermata l'unico modo di zittire l'app
/// sarebbe il volume di sistema dell'iPad — che spegne anche tutto il resto.
struct FeedbackPostazioneView: View {
    let model: AppModel
    let station: Station

    @State private var suono: Bool
    @State private var aptica: Bool
    @State private var volume: Double
    @State private var avviso: EMNoticeState?
    @State private var prova = 0

    init(model: AppModel, station: Station) {
        self.model = model
        self.station = station
        _suono = State(initialValue: station.soundEnabled)
        _aptica = State(initialValue: station.hapticsEnabled)
        _volume = State(initialValue: Double(station.soundVolume))
    }

    var body: some View {
        Form {
            Section("Postazione \(station.name)") {
                Toggle("Suono", isOn: $suono)
                if suono {
                    VStack(alignment: .leading) {
                        Text("Volume \(Int(volume))%")
                        Slider(value: $volume, in: 0...100, step: 5)
                            .accessibilityLabel("Volume degli avvisi")
                            .accessibilityValue("\(Int(volume)) per cento")
                    }
                }
                Toggle("Vibrazione", isOn: $aptica)
            }

            Section {
                Button("Prova") { prova += 1 }
                    .emTapTarget(.riga, allargaInLarghezza: true)
            } footer: {
                // L'iPad non ha il Taptic Engine: dirlo qui evita di far cercare
                // un guasto dove non c'e'.
                Text("Su iPad la vibrazione non è disponibile: l'avviso arriva come suono e come lampeggio.")
            }

            Section {
                EMButton("Salva") {
                    Task { await salva() }
                }
            }
        }
        .emNotice($avviso)
        // La prova usa le impostazioni **appena scelte**, non quelle salvate:
        // altrimenti si proverebbe sempre lo stato precedente.
        .environment(\.emFeedbackSettings,
                     EMFeedbackSettings(soundEnabled: suono, hapticsEnabled: aptica,
                                        volume: Int(volume)))
        .emFeedback(.richiamo, trigger: prova)
        .navigationTitle("Suono e vibrazione")
    }

    private func salva() async {
        do {
            try await model.stationRepository.setMyFeedback(
                soundEnabled: suono, hapticsEnabled: aptica, volume: Int(volume))
            avviso = EMNoticeState(.conferma, String(localized: "Impostazioni salvate"))
            await model.reloadStation()
        } catch {
            avviso = EMNoticeState(.errore, error.localizedDescription)
        }
    }
}
```

Nota: `AppModel` deve esporre `stationRepository` e un `reloadStation()` che rilegge la postazione e aggiorna `phase`. Se non ci sono, aggiungili — `reloadStation()` è `myStation()` più l'assegnazione a `phase`, sulla falsariga di `configure(email:password:)` a `AppModel.swift:52`.

- [ ] **Step 5: Aggiungi la voce all'`OperatorMenu`**

In `Toolbars.swift`, dentro il `Menu`, dopo «Blocca turno», serve una destinazione. Poiché `ToolbarContent` non può presentare fogli da sé, aggiungi un binding:

```swift
struct OperatorMenu: ToolbarContent {
    let model: AppModel
    let station: Station
    let staff: Staff
    /// Alzato dalla voce «Suono e vibrazione»; il foglio lo presenta lo shell.
    @Binding var feedbackAperto: Bool

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Section(staff.name) {
                    Label("Postazione \(station.name)", systemImage: "ipad")
                }
                Button("Suono e vibrazione", systemImage: "speaker.wave.2") {
                    feedbackAperto = true
                }
                Button("Blocca turno", systemImage: "lock") { model.lock() }
            } label: {
                Label(staff.name, systemImage: "person.crop.circle")
            }
        }
    }
}
```

E in `RoleShellView`: uno `@State private var feedbackAperto = false`, il passaggio `feedbackAperto: $feedbackAperto` a `OperatorMenu`, e sul `TabView`:

```swift
        .sheet(isPresented: $feedbackAperto) {
            NavigationStack { FeedbackPostazioneView(model: model, station: station) }
        }
```

- [ ] **Step 6: Converti setup e sblocco**

`StationSetupView.swift:19` e `UnlockView.swift`: gli errori diventano `EMNotice`. `RootView.swift` non ha nulla da convertire ma va tolto dall'allowlist se il lint non lo segnala.

- [ ] **Step 7: Svuota le ultime righe ed esegui**

```bash
for f in App/Shell/RoleShellView.swift App/Shell/Toolbars.swift \
         App/Application/RootView.swift App/Application/AppModel.swift \
         App/Setup/UnlockView.swift App/Setup/StationSetupView.swift; do
  grep -vxF "$f" scripts/ui_allowlist.txt > /tmp/al && mv /tmp/al scripts/ui_allowlist.txt
done
./scripts/check_ui.sh
```
Expected: `CHECK UI OK`. Se restano file, sono quelli che nessuna task ha reclamato: convertili qui.

- [ ] **Step 8: Commit**

```bash
git add -A App Packages/EMCore scripts/ui_allowlist.txt
git commit -m "feat(postazione): ogni postazione decide come farsi sentire, e lo prova prima di salvare"
```

---

### Task 21: la chiusura

**Files:**
- Modify: `scripts/ui_allowlist.txt` (resta la sola intestazione)
- Modify: `Packages/EMDesignSystem/Sources/EMDesignSystem/EMDesignSystem.docc/EMDesignSystem.md`
- Modify: `docs/superpowers/plans/2026-07-19-easymanager-roadmap.md`
- Modify: `README.md` (se cita EMDesignSystem)

- [ ] **Step 1: Verifica che l'allowlist sia vuota**

```bash
grep -cvE '^\s*(#|$)' scripts/ui_allowlist.txt
```
Expected: `0`. Se no, quei file vanno convertiti prima di chiudere — non aggiunti a un'eccezione permanente.

- [ ] **Step 2: Verifica che il design system sia importato dove è dichiarato**

Il difetto d'origine era otto pacchetti che lo dichiaravano e sei file che lo importavano.

```bash
comm -23 \
  <(grep -l EMDesignSystem Packages/*/Package.swift | xargs -n1 dirname | xargs -n1 basename | sort) \
  <(grep -rl "import EMDesignSystem" --include="*.swift" Packages/*/Sources | cut -d/ -f2 | sort -u)
```
Expected: nessuna riga (a parte `EMDesignSystem` stesso, che non importa sé). Se un pacchetto lo dichiara senza usarlo, **togli la dipendenza**: una dichiarazione che nessuno onora è come stavamo prima.

- [ ] **Step 3: Aggiorna il catalogo DocC**

In `EMDesignSystem.md`, sostituisci l'elenco di argomenti con la struttura vera del pacchetto:

```markdown
## Topics

### Il vocabolario degli stati
- ``EMStatusRole``
- ``EMStatus``
- ``EMStatusBadge``

### I colori
- ``EMColorToken``
- ``EMPalette``

### Il tocco
- ``EMTapTarget``
- ``EMTheme``

### Avvisi e feedback
- ``EMNotice``
- ``EMNoticeState``
- ``EMFeedbackOccasion``
- ``EMFeedbackSettings``

### Denaro
- ``EMMoneyText``
- ``EMMoney``

### Componenti
- ``EMButton``
- ``PinPadView``
```

- [ ] **Step 4: Aggiorna la roadmap**

In `2026-07-19-easymanager-roadmap.md`, riga 30, aggiungi il riferimento al piano come per i Piani 9 e 10:

```markdown
| 11 | **Fondamenta UI** (`2026-08-05-easymanager-plan-11-fondamenta-ui.md`) | `EMStatus` (vocabolario unico degli stati, stesso colore e stessa icona in mappa/KDS/conti/agenda) + token colore e tipografia con varianti chiaro/scuro/alto contrasto + tap target ≥ 56pt ovunque + feedback aptico sulle azioni irreversibili + VoiceOver sulle schermate operative | confronto §E |
```

- [ ] **Step 5: Esegui la verifica completa**

```bash
./scripts/verify.sh
```
Expected: `VERIFY OK`, con `== UI lint ==` che riporta `CHECK UI OK (0 file ancora da convertire)`.

Poi con il database:

```bash
EM_IT=1 ./scripts/verify.sh
```
Expected: `VERIFY OK`, incluso `CHECK FEEDBACK DB OK`.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "docs(sdd): il Piano 11 e' fatto, e l'allowlist vuota lo dimostra"
```

---

## Cosa questo piano non fa

- **Nessuna funzione di dominio nuova.** Se una conversione scopre un difetto funzionale, si annota e si lascia al piano che lo riguarda.
- **La tavolozza non è configurabile per locale.** Un contrasto garantito su colori scelti dall'utente sarebbe una promessa falsa.
- **Niente libreria di snapshot testing.** Sarebbe la prima dipendenza esterna del repo, per verificare pixel che cambiano a ogni versione di iOS.
- **Il rapporto Z e i driver non-Epson restano al Piano 12**; la reportistica del titolare (§F2) al piano che la riguarda.
