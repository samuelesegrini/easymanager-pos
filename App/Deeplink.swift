import Foundation

extension RoleSection {
    /// L'identificativo stabile nei deep link (`easymanager://<id>`).
    ///
    /// È un contratto verso l'esterno (widget, Siri, link salvati): non cambiarlo
    /// alla leggera, o i link già in giro puntano nel vuoto.
    var deeplinkID: String {
        switch self {
        case .sala: "sala"
        case .comandeAperte: "comande"
        case .hardware: "hardware"
        case .menu: "menu"
        case .personale: "personale"
        case .incasso: "incasso"
        case .cucina: "cucina"
        }
    }

    /// Ricostruisce la sezione dal suo ``deeplinkID``; `nil` se non corrisponde.
    init?(deeplinkID: String) {
        guard let match = RoleSection.allCases.first(where: { $0.deeplinkID == deeplinkID })
        else { return nil }
        self = match
    }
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
