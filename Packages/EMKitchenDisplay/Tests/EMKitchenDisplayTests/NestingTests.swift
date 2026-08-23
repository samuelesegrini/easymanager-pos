import Foundation
import Testing
import EMCoreDomain
@testable import EMKitchenDisplay

/// Le righe di un menù composto vanno lette sotto il loro contenitore: un cuoco
/// che legge «Margherita» senza sapere che sta dentro un menù di lavoro prepara
/// la cosa sbagliata.
@Suite("Righe composte in cucina")
struct NestingTests {
    private func linea(_ name: String, id: UUID = UUID(), parent: UUID? = nil) -> KitchenLine {
        KitchenLine(id: id, orderId: UUID(), itemName: name, quantity: 1,
                    variants: [], note: nil, department: "cucina", course: 1,
                    status: .inviata, createdAt: Date(),
                    channel: .sala, orderOpenedAt: Date(), tableName: "12",
                    parentLineId: parent)
    }

    @Test("Le figlie stanno subito sotto il loro contenitore")
    func childrenFollowTheirParent() {
        let menu = UUID()
        let lines = [
            linea("Coca cola"),                       // riga sciolta, arrivata prima
            linea("Menu di lavoro", id: menu),
            linea("Margherita", parent: menu),
        ]
        #expect(nestChildren(lines).map(\.itemName)
                == ["Coca cola", "Menu di lavoro", "Margherita"])
    }

    @Test("Due menù non si mescolano fra loro")
    func twoCombosStaySeparate() {
        let a = UUID(), b = UUID()
        let lines = [
            linea("Menu A", id: a),
            linea("Menu B", id: b),
            linea("Primo di B", parent: b),
            linea("Primo di A", parent: a),
        ]
        #expect(nestChildren(lines).map(\.itemName)
                == ["Menu A", "Primo di A", "Menu B", "Primo di B"])
    }

    @Test("Un menù con più scelte le tiene tutte, nell'ordine in cui sono arrivate")
    func keepsAllChildrenInOrder() {
        let menu = UUID()
        let lines = [
            linea("Poke", id: menu),
            linea("Salmone", parent: menu),
            linea("Avocado", parent: menu),
        ]
        #expect(nestChildren(lines).map(\.itemName) == ["Poke", "Salmone", "Avocado"])
    }

    @Test("Una figlia orfana non sparisce dalla board")
    func orphansAreStillShown() {
        // Non dovrebbe capitare (la cascata sul database lo impedisce), ma una
        // riga che sparisce dalla cucina è un piatto che non esce: se capita,
        // meglio vederla in fondo che non vederla affatto.
        let orfana = linea("Contorno", parent: UUID())
        #expect(nestChildren([orfana]).map(\.itemName) == ["Contorno"])
    }

    @Test("Senza menù composti l'ordine resta esattamente quello di prima")
    func plainListIsUntouched() {
        let lines = [linea("Margherita"), linea("Diavola"), linea("Tiramisù")]
        #expect(nestChildren(lines).map(\.itemName) == lines.map(\.itemName))
    }
}
