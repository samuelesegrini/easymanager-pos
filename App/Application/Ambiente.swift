import Foundation

/// Con quale progetto lavora l'app: quello del locale o quello di prova.
///
/// Quello di prova serve a chi deve provare l'app senza toccare i dati veri,
/// Apple per prima: la revisione vuole entrare, e l'indirizzo del progetto è
/// scritto dentro la build. C'è solo se la build ne porta uno.
///
/// Ogni ambiente ha la sua sessione, la sua copia offline, i suoi PIN e la sua
/// coda di comande: una comanda di prova non deve poter partire verso il locale.
enum Ambiente: String, Sendable {
    case locale
    case prova

    private static let chiave = "ambiente"

    /// L'ambiente scelto su questo iPad.
    static var corrente: Ambiente { scelto() }

    /// Se la build non porta più un progetto di prova, si torna al locale.
    static func scelto(
        defaults: UserDefaults = .standard,
        provaDisponibile: Bool = EMCoreHostConfiguration.prova() != nil
    ) -> Ambiente {
        guard provaDisponibile else { return .locale }
        return defaults.string(forKey: chiave).flatMap(Ambiente.init) ?? .locale
    }

    /// Ricorda la scelta. Vale dal prossimo ``AppModel/live(ambiente:)``.
    func ricorda(in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.chiave)
    }

    /// La cartella dei dati che l'app tiene su questo iPad.
    var cartella: URL {
        URL.applicationSupportDirectory
            .appending(path: self == .locale ? "EasyManager" : "EasyManager-prova",
                       directoryHint: .isDirectory)
    }

    /// La voce del portachiavi con i PIN che valgono senza rete.
    var voceDeiPIN: String { self == .locale ? "pin" : "pin-prova" }
}
