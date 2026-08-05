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

/// La forma che accompagna il ruolo. È il secondo canale, quello che resta
/// leggibile a chi non distingue i colori e su uno schermo sbiadito dal sole.
public enum EMStatusShape: String, Sendable, CaseIterable {
    case cerchio, quadrato, rombo, triangolo, esagono, goccia, capsula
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
    public static func forma(_ role: EMStatusRole) -> EMStatusShape {
        switch role {
        case .quiete: .cerchio
        case .attesa: .goccia
        case .urgenza: .triangolo
        case .corso: .quadrato
        case .programmato: .rombo
        case .richiamo: .esagono
        case .neutro: .capsula
        }
    }
}
