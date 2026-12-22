public import EMOrderTaking
import Foundation

public extension Allergen {
    var label: String {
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

    var symbol: String {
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

public extension ComboGroup {
    var selectionRule: String { choiceRule(min: minChoices, max: maxChoices) }
}

public extension MenuItem.VariantGroup {
    var selectionRule: String { choiceRule(min: minChoices, max: maxChoices) }
}

private func choiceRule(min: Int, max: Int) -> String {
    if min == max {
        return String(localized: "Scegli \(min)", bundle: .module)
    }
    if min == 0 {
        return String(localized: "Fino a \(max), facoltativo", bundle: .module)
    }
    return String(localized: "Scegli da \(min) a \(max)", bundle: .module)
}
