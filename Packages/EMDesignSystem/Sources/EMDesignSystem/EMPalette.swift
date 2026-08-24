public import SwiftUI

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

/// La forma che accompagna il ruolo. È il secondo canale, quello che resta
/// leggibile a chi non distingue i colori e su uno schermo sbiadito dal sole.
///
/// Le sette silhouette sono scelte misurando quanto si sovrappongono davvero
/// (IoU sull'area), non a occhio: la coppia più simile sta a 0.826, e il test
/// `noTwoShapesDrawTheSameThing` boccia qualunque coppia sopra 0.88.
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
    ///
    /// `chiaro` e `chiaroAltoContrasto` sono tarati anche contro `fondo(_:)`, non
    /// solo contro `superficie`: `EMStatusBadge` disegna bordo e simbolo sopra il
    /// proprio riempimento tinto, non sopra la superficie bianca, e lo stesso fa
    /// `EMNotice` con icona e bordo. `PaletteTests.everyAccentReadsAgainstItsTintedFillToo`
    /// è la prova che chiude quella coppia.
    public static func accento(_ role: EMStatusRole) -> EMColorToken {
        switch role {
        case .quiete: EMColorToken(
            chiaro: rgb(0.004, 0.653, 0.274), scuro: rgb(0.000, 0.600, 0.251),
            chiaroAltoContrasto: rgb(0.000, 0.520, 0.215),
            scuroAltoContrasto: rgb(0.000, 0.659, 0.275))
        case .attesa: EMColorToken(
            chiaro: rgb(0.761, 0.506, 0.000), scuro: rgb(0.698, 0.467, 0.000),
            chiaroAltoContrasto: rgb(0.600, 0.400, 0.000),
            scuroAltoContrasto: rgb(0.780, 0.522, 0.000))
        case .urgenza: EMColorToken(
            chiaro: rgb(1.000, 0.102, 0.000), scuro: rgb(1.000, 0.102, 0.000),
            chiaroAltoContrasto: rgb(0.859, 0.086, 0.000),
            scuroAltoContrasto: rgb(1.000, 0.102, 0.000))
        case .corso: EMColorToken(
            chiaro: rgb(0.000, 0.467, 1.000), scuro: rgb(0.000, 0.467, 1.000),
            chiaroAltoContrasto: rgb(0.008, 0.419, 0.888),
            scuroAltoContrasto: rgb(0.000, 0.467, 1.000))
        case .programmato: EMColorToken(
            chiaro: rgb(0.604, 0.259, 1.000), scuro: rgb(0.541, 0.141, 1.000),
            chiaroAltoContrasto: rgb(0.467, 0.000, 1.000),
            // Le altre sei voci ripetono qui il valore di `chiaro` (è così che il
            // resto del file ottiene l'alto contrasto al buio); per `programmato`
            // il valore di `chiaro` non basta più: contro `fondo(.programmato)`
            // scuroAltoContrasto rendeva 4.349, sotto il pavimento di 4.5 imposto
            // da `everyAccentReadsAgainstItsTintedFillToo`. Schiarito quanto basta
            // per superarlo, restando dentro tutti gli altri vincoli.
            scuroAltoContrasto: rgb(0.615, 0.280, 1.000))
        case .richiamo: EMColorToken(
            chiaro: rgb(1.000, 0.000, 0.502), scuro: rgb(1.000, 0.000, 0.502),
            chiaroAltoContrasto: rgb(0.843, 0.016, 0.431),
            scuroAltoContrasto: rgb(1.000, 0.000, 0.502))
        case .neutro: EMColorToken(
            chiaro: rgb(0.549, 0.549, 0.549), scuro: rgb(0.510, 0.510, 0.510),
            chiaroAltoContrasto: rgb(0.439, 0.439, 0.439),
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
        // `return` esplicito: qui lo switch non e' l'unica istruzione del corpo
        // (c'e' `coppia` sopra), quindi il ritorno implicito di uno switch-espressione
        // non si applica — a differenza di `accento(_:)`, dove lo switch e' da solo.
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
}
