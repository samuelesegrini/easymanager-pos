import Foundation
import EMCore
import EMHardwareKit
import EMMoney

/// Il costruttore delle comande di reparto a partire dalle righe di un ordine.
///
/// Raggruppa le `OrderLine` (di `EMCore`) per reparto e, dentro ciascuno, per portata,
/// producendo un `PrintDocument` per reparto pronto per la sua
/// stampante. Varianti e note vanno rientrate sotto il piatto.
public enum OrderPrintBuilder {
    /// Costruisce una comanda di stampa per ogni reparto coinvolto nell'ordine.
    /// - Parameters:
    ///   - tableName: Il nome del tavolo, in intestazione.
    ///   - waiter: Il nome del cameriere, nel sottotitolo.
    ///   - time: L'orario, nel sottotitolo.
    ///   - lines: Le righe autorevoli dell'ordine da stampare.
    /// - Returns: Un dizionario reparto → `PrintDocument`.
    public static func jobs(tableName: String, waiter: String, time: String,
                            lines: [OrderLine]) -> [String: PrintDocument] {
        Dictionary(grouping: lines, by: \.department).mapValues { departmentLines in
            var printed: [PrintDocument.Line] = []
            let byCourse = Dictionary(grouping: departmentLines, by: \.course)
            for course in byCourse.keys.sorted() {
                printed.append(.init(text: courseTitle(course), emphasis: .big))
                for line in (byCourse[course] ?? []).sorted(
                    by: { $0.itemName < $1.itemName }
                ) {
                    printed.append(.init(text: line.itemName, quantity: line.quantity))
                    for variant in line.variants {
                        printed.append(.init(text: variant.name, indented: true))
                    }
                    if let note = line.note {
                        printed.append(.init(text: note, indented: true))
                    }
                }
            }
            return PrintDocument(title: "TAVOLO \(tableName)",
                            subtitle: "\(waiter) · \(time)", lines: printed)
        }
    }

    private static func courseTitle(_ course: Int) -> String {
        switch course {
        case 1: "1ª PORTATA"
        case 2: "2ª PORTATA"
        case 3: "DESSERT"
        default: "PORTATA \(course)"
        }
    }
}

#if DEBUG
import Playgrounds

// #Playground (Xcode 26): vede il raggruppamento reparto/portata e il testo
// della comanda senza una stampante né il giro completo dell'invio.
#Playground {
    let orderId = UUID()
    func line(_ name: String, dept: String, course: Int,
              variants: [OrderVariant] = [], note: String? = nil) -> OrderLine {
        OrderLine(id: UUID(), orderId: orderId, menuItemId: UUID(), itemName: name,
                  unitPriceCents: 1000, department: dept, quantity: 1,
                  variants: variants, note: note, course: course,
                  status: .inviata, createdAt: Date())
    }
    let jobs = OrderPrintBuilder.jobs(
        tableName: "12", waiter: "Mario", time: "20:15",
        lines: [
            line("Carbonara", dept: "cucina", course: 1,
                 variants: [OrderVariant(name: "Extra pecorino", priceDeltaCents: 200)]),
            line("Tiramisù", dept: "cucina", course: 3),
            line("Vino rosso", dept: "bar", course: 1, note: "freddo"),
        ])
    print("reparti:", jobs.keys.sorted())                       // ["bar", "cucina"]
    print("cucina:", jobs["cucina"]?.lines.map(\.text) ?? [])   // portate + piatti + varianti
    print("bar:", jobs["bar"]?.subtitle ?? "")                  // "Mario · 20:15"
}
#endif
