import Foundation
import Testing
import EMCoreDomain
import EMHardwareKit
import EMMoney
@testable import EMOrderTaking

func item(_ name: String, _ cents: Int, _ department: String,
          variants: [MenuItem.Variant] = []) -> MenuItem {
    MenuItem(id: UUID(), categoryId: UUID(), name: name, priceCents: cents,
             vatRate: 10, department: department, variants: variants,
             allergens: [], soldOut: false, sort: 0)
}

let bufala = MenuItem.Variant(name: "Bufala", priceDeltaCents: 250)
let noBasil = MenuItem.Variant(name: "Senza basilico", priceDeltaCents: 0)

@MainActor @Test func totalIncludesVariantDeltas() {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"), quantity: 2,
              variants: [bufala])
    draft.add(item("Caffè", 120, "bar"), quantity: 1)
    #expect(draft.total == Money(cents: 2220))
}

@MainActor @Test func differentVariantsStaySeparate() {
    let draft = OrderDraft()
    let pizza = item("Margherita", 800, "pizzeria")
    draft.add(pizza, variants: [bufala])
    draft.add(pizza, variants: [])
    #expect(draft.items.count == 2)
}

@MainActor @Test func sameSelectionMergesRegardlessOfVariantOrder() {
    let draft = OrderDraft()
    let pizza = item("Margherita", 800, "pizzeria")
    draft.add(pizza, quantity: 1, variants: [bufala, noBasil])
    draft.add(pizza, quantity: 2, variants: [noBasil, bufala])
    #expect(draft.items.count == 1)
    #expect(draft.items.first?.quantity == 3)
}

@MainActor @Test func differentNotesStaySeparate() {
    let draft = OrderDraft()
    let pizza = item("Margherita", 800, "pizzeria")
    draft.add(pizza, note: "ben cotta")
    draft.add(pizza, note: nil)
    #expect(draft.items.count == 2)
}

@MainActor @Test func changingQuantityToZeroRemovesLine() throws {
    let draft = OrderDraft()
    draft.add(item("Caffè", 120, "bar"), quantity: 2)
    let line = try #require(draft.items.first)
    draft.changeQuantity(line.id, to: 0)
    #expect(draft.isEmpty)
}

@MainActor @Test func newLinesContainOnlyDatabaseInputs() throws {
    let draft = OrderDraft()
    let pizza = item("Margherita", 800, "pizzeria")
    draft.add(pizza, quantity: 2, variants: [bufala],
              note: "ben cotta", course: 2)
    let line = try #require(draft.newLines().first)
    #expect(line == NewOrderLine(
        menuItemId: pizza.id,
        quantity: 2,
        variants: [OrderVariant(name: "Bufala", priceDeltaCents: 250)],
        note: "ben cotta",
        course: 2
    ))
}

@MainActor @Test func clearEmptiesDraft() {
    let draft = OrderDraft()
    draft.add(item("Caffè", 120, "bar"))
    draft.clear()
    #expect(draft.isEmpty)
    #expect(draft.total == .zero)
}

@MainActor @Test func oversizedInitialQuantityDoesNotAdd() {
    let draft = OrderDraft()
    draft.add(item("Margherita", 2, "pizzeria"), quantity: .max)

    #expect(draft.isEmpty)
    #expect(draft.total == .zero)
}

@MainActor @Test func mergeQuantityOverflowPreservesExistingLine() {
    let draft = OrderDraft()
    let coffee = item("Caffè", 1, "bar")
    draft.add(coffee, quantity: .max)

    draft.add(coffee)

    #expect(draft.items.count == 1)
    #expect(draft.items.first?.quantity == .max)
    #expect(draft.total == Money(cents: .max))
}

@MainActor @Test func changingQuantityToOverflowPreservesExistingLine() throws {
    let draft = OrderDraft()
    draft.add(item("Margherita", 2, "pizzeria"))
    let line = try #require(draft.items.first)

    draft.changeQuantity(line.id, to: .max)

    #expect(draft.items.count == 1)
    #expect(draft.items.first?.quantity == 1)
    #expect(draft.total == Money(cents: 2))
}

@MainActor @Test func aggregateTotalOverflowRejectsOtherwiseValidLine() {
    let draft = OrderDraft()
    draft.add(item("Caffè", 1, "bar"), quantity: .max)

    draft.add(item("Acqua", 1, "bar"))

    #expect(draft.items.count == 1)
    #expect(draft.total == Money(cents: .max))
}

@MainActor @Test func normalQuantityChangesKeepExpectedTotal() throws {
    let draft = OrderDraft()
    draft.add(item("Caffè", 120, "bar"), quantity: 2)
    let line = try #require(draft.items.first)

    draft.changeQuantity(line.id, to: 3)

    #expect(draft.items.first?.quantity == 3)
    #expect(draft.total == Money(cents: 360))
}
