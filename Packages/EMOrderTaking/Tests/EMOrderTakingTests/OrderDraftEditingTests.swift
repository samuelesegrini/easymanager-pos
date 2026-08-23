import Foundation
import Testing
import EMCoreDomain
import EMHardwareKit
import EMMoney
@testable import EMOrderTaking

/// Tag trasversale: marca le prove che toccano il denaro, così `swift test
/// --filter-tag money` le isola. (Traits di Swift Testing, come da guide Apple.)
extension Tag {
    @Tag static var money: Self
}

/// Suite con stato condiviso: Swift Testing crea una nuova istanza — quindi una
/// bozza pulita — per ogni `@Test`, senza setUp/tearDown espliciti.
@Suite("Modifica della bozza", .tags(.money))
@MainActor
struct OrderDraftEditingTests {
    let draft = OrderDraft()

    @Test func removingOneOfSeveralLinesRecomputesTheTotal() throws {
        draft.add(item("Caffè", 120, "bar"))
        draft.add(item("Pizza", 800, "pizzeria"))
        draft.add(item("Acqua", 100, "bar"))

        let pizza = try #require(draft.items.first { $0.name == "Pizza" })
        draft.remove(pizza.id)

        #expect(draft.items.map(\.name) == ["Caffè", "Acqua"])
        #expect(draft.total == Money(cents: 220))
    }

    @Test func removingAnUnknownLineLeavesTheDraftUntouched() {
        draft.add(item("Caffè", 120, "bar"))
        draft.remove(UUID())
        #expect(draft.items.count == 1)
        #expect(draft.total == Money(cents: 120))
    }

    @Test func changingQuantityOfAnUnknownLineIsANoOp() {
        draft.add(item("Caffè", 120, "bar"))
        draft.changeQuantity(UUID(), to: 9)
        #expect(draft.items.first?.quantity == 1)
        #expect(draft.total == Money(cents: 120))
    }

    @Test func whitespaceOnlyNoteCountsAsNoNote() throws {
        let pizza = item("Margherita", 800, "pizzeria")
        draft.add(pizza, note: "   ")
        draft.add(pizza, note: nil)
        // Nota vuota e nessuna nota sono la stessa riga: si fondono.
        #expect(draft.items.count == 1)
        #expect(draft.items.first?.quantity == 2)
        let line = try #require(draft.newLines().first)
        #expect(line.note == nil)
    }

    @Test func nonPositiveCourseIsRejected() {
        #expect(draft.add(item("Caffè", 120, "bar"), course: 0) == false)
        #expect(draft.isEmpty)
    }

    @Test func hasSomethingToSendIsFalseForAnUntouchedTable() {
        #expect(draft.hasSomethingToSend(for: UUID()) == false)
    }
}

/// Un invio parte con una fotografia delle righe. Se nel frattempo la stessa
/// riga cresce, alla conferma va scalata solo la parte partita: il resto resta
/// in bozza. È il pezzo di aritmetica del denaro che nessun'altra prova esercita.
@MainActor @Test(.tags(.money))
func completingAPartlyGrownLineKeepsOnlyTheDelta() throws {
    let draft = OrderDraft()
    let table = UUID()
    draft.add(item("Caffè", 120, "bar"), quantity: 2)

    let batch = try draft.beginSubmission(tableId: table)
    draft.add(item("Caffè", 120, "bar"))   // il cameriere ne aggiunge un altro
    draft.completeSubmission(batch)         // il server conferma i 2 partiti

    #expect(draft.items.count == 1)
    #expect(draft.items.first?.quantity == 1)
    #expect(draft.total == Money(cents: 120))
    #expect(draft.pendingSubmissionQuantity(for: table) == 0)
}
