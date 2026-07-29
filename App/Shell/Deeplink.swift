import Foundation

extension RoleSection {
    /// L'identificativo stabile nei deep link (`easymanager://<id>`): il valore
    /// grezzo del `case`. Il nome dice a cosa serve — è un contratto verso
    /// l'esterno (widget, Siri, link salvati), non un dettaglio interno.
    var deeplinkID: String { rawValue }

    /// Ricostruisce la sezione dal suo ``deeplinkID``; `nil` se non corrisponde.
    init?(deeplinkID: String) { self.init(rawValue: deeplinkID) }
}

/// Un punto d'ingresso via URL (`easymanager://…`): dal widget, da Siri, o da un
/// link. Per ora porta a una sezione; il posto giusto per far crescere il routing
/// (per esempio `easymanager://table/<id>` verso una comanda precisa) è qui.
enum Deeplink: Equatable {
    case section(RoleSection)

    /// Lo schema URL dell'app.
    static let scheme = "easymanager"

    /// Interpreta un URL come deep link; `nil` se non è nostro o non è valido.
    init?(url: URL) {
        guard url.scheme == Deeplink.scheme,
              let host = url.host(),
              let section = RoleSection(deeplinkID: host)
        else { return nil }
        self = .section(section)
    }
}
