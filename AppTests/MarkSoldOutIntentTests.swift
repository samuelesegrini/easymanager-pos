import Foundation
import Testing
@testable import EasyManager

/// Le due frasi di conferma e la risoluzione per nome sono l'unica logica pura
/// dell'intent «segna esaurito»: il resto è I/O verso Supabase.
@Suite struct MarkSoldOutIntentTests {
    @Test func confirmationSoldOut() {
        #expect(soldOutConfirmation(item: "Carbonara", soldOut: true) == "Segnato «Carbonara» come esaurito.")
    }

    @Test func confirmationAvailable() {
        #expect(soldOutConfirmation(item: "Carbonara", soldOut: false) == "«Carbonara» è di nuovo disponibile.")
    }

    @Test func filterIsCaseInsensitiveContains() {
        let items = [MenuItemEntity(id: UUID(), name: "Carbonara"),
                     MenuItemEntity(id: UUID(), name: "Bruschetta")]
        #expect(filterMenuItems(items, matching: "carb").map(\.name) == ["Carbonara"])
    }

    @Test func emptyQueryReturnsAll() {
        let items = [MenuItemEntity(id: UUID(), name: "Carbonara"),
                     MenuItemEntity(id: UUID(), name: "Bruschetta")]
        #expect(filterMenuItems(items, matching: "  ").count == 2)
    }
}
