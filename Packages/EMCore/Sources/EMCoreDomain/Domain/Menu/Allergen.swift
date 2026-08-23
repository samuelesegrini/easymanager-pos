internal import Foundation

/// I 14 allergeni a dichiarazione obbligatoria (Reg. UE 1169/2011, Allegato II).
///
/// È un insieme chiuso di proposito: l'elenco è di legge, non una preferenza
/// del locale, e con il testo libero "glutine" e "Glutine" diventavano due
/// allergeni diversi. Il `rawValue` è il codice scritto su Postgres (colonna
/// `menu_items.allergens`, vincolata dallo stesso elenco lato database).
public enum Allergen: String, CaseIterable, Codable, Sendable, Identifiable {
    case glutine, crostacei, uova, pesce, arachidi, soia, latte
    case fruttaAGuscio = "frutta_a_guscio"
    case sedano, senape, sesamo, solfiti, lupini, molluschi

    public var id: Self { self }

    /// L'etichetta da mostrare in sala e in cucina.
    public var label: String {
        switch self {
        case .glutine: String(localized: "Glutine", bundle: .module)
        case .crostacei: String(localized: "Crostacei", bundle: .module)
        case .uova: String(localized: "Uova", bundle: .module)
        case .pesce: String(localized: "Pesce", bundle: .module)
        case .arachidi: String(localized: "Arachidi", bundle: .module)
        case .soia: String(localized: "Soia", bundle: .module)
        case .latte: String(localized: "Latte", bundle: .module)
        case .fruttaAGuscio: String(localized: "Frutta a guscio", bundle: .module)
        case .sedano: String(localized: "Sedano", bundle: .module)
        case .senape: String(localized: "Senape", bundle: .module)
        case .sesamo: String(localized: "Sesamo", bundle: .module)
        case .solfiti: String(localized: "Solfiti", bundle: .module)
        case .lupini: String(localized: "Lupini", bundle: .module)
        case .molluschi: String(localized: "Molluschi", bundle: .module)
        }
    }

    /// Il simbolo SF usato dai badge in comanda e sul ticket di cucina.
    public var symbol: String {
        switch self {
        case .glutine: "laurel.leading"
        case .crostacei, .molluschi, .pesce: "fish"
        case .uova: "oval"
        case .arachidi, .fruttaAGuscio: "circle.hexagongrid"
        case .soia, .lupini, .sedano, .senape, .sesamo: "leaf"
        case .latte: "drop"
        case .solfiti: "flask"
        }
    }
}
