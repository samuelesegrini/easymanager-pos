internal import Foundation
public import EMCoreDomain

/// Rimette le righe di un menù composto sotto il loro contenitore.
///
/// La board arriva ordinata per istante di invio, e le scelte di un menù possono
/// finire sparse fra altre righe. Un cuoco che legge «Margherita» senza sapere
/// che sta dentro un menù di lavoro prepara la cosa sbagliata.
///
/// Le figlie orfane — contenitore non presente in questo reparto, o già servito —
/// restano in fondo invece di sparire: una riga che sparisce dalla cucina è un
/// piatto che non esce.
/// - Parameter lines: Le righe come arrivano dal read model.
/// - Returns: Le stesse righe, con ogni figlia subito dopo il suo contenitore.
public func nestChildren(_ lines: [KitchenLine]) -> [KitchenLine] {
    let figlie = Dictionary(grouping: lines.filter { $0.parentLineId != nil }) {
        $0.parentLineId!
    }
    guard !figlie.isEmpty else { return lines }

    let presenti = Set(lines.map(\.id))
    var risultato: [KitchenLine] = []
    for riga in lines where riga.parentLineId == nil {
        risultato.append(riga)
        risultato.append(contentsOf: figlie[riga.id] ?? [])
    }
    risultato.append(contentsOf: lines.filter {
        guard let padre = $0.parentLineId else { return false }
        return !presenti.contains(padre)
    })
    return risultato
}
