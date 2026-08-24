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

}
