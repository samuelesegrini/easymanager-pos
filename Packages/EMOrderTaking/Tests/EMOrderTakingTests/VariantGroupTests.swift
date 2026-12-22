import Foundation
import Testing
@testable import EMOrderTaking

private let rare = MenuItem.Variant(name: "Al sangue", priceDeltaCents: 0, group: "Cottura")
private let medium = MenuItem.Variant(name: "Media", priceDeltaCents: 0, group: "Cottura")
private let noSalt = MenuItem.Variant(name: "Senza sale", priceDeltaCents: 0)

private func steak(min: Int = 1, max: Int = 1) -> MenuItem {
    MenuItem(
        id: UUID(), categoryId: UUID(), name: "Tagliata", priceCents: 2_000, vatRate: 10,
        department: "cucina", variants: [rare, medium, noSalt], allergens: [], soldOut: false,
        sort: 0, variantGroups: [.init(name: "Cottura", minChoices: min, maxChoices: max)])
}

@MainActor @Test func aDishWithoutItsMandatoryChoiceNeverEntersTheOrder() {
    let draft = OrderDraft()
    #expect(!draft.add(steak(), variants: [noSalt]))
    #expect(!draft.add(steak(), variants: [rare, medium]))
    #expect(draft.isEmpty)
    #expect(draft.add(steak(), variants: [rare, noSalt]))
    #expect(draft.items.first?.variants.map(\.name) == ["Al sangue", "Senza sale"])
}

@MainActor @Test func anOptionalGroupCanBeSkipped() {
    #expect(OrderDraft().add(steak(min: 0)))
}

@Test func aPriceListKeepsTheMandatoryChoices() {
    let dish = steak()
    let priced = applyPriceList([dish.id: 1_800], to: [dish])
    #expect(priced.first?.variantGroups == dish.variantGroups)
}

@Test func aMenuSavedBeforeGroupsStillDecodes() throws {
    var json = try #require(
        JSONSerialization.jsonObject(with: JSONEncoder().encode(steak())) as? [String: Any])
    json["variantGroups"] = nil
    json["variants"] = [["name": "Bufala", "priceDeltaCents": 100]]
    let dish = try JSONDecoder().decode(
        MenuItem.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(dish.variantGroups.isEmpty)
    #expect(dish.variants.first?.group == nil)
}

@Test func aQueuedComboChoiceWithoutVariantsStillDecodes() throws {
    let group = UUID(), dish = UUID()
    let old = Data(#"{"groupId":"\#(group)","menuItemId":"\#(dish)"}"#.utf8)
    let choice = try JSONDecoder().decode(ComboChoice.self, from: old)
    #expect(choice == ComboChoice(groupId: group, menuItemId: dish))
    #expect(choice.chosenVariants.isEmpty)
}

@Test func theTicketSaysWhichCourseWaits() throws {
    func line(_ name: String, course: Int, held: Bool) -> OrderLine {
        OrderLine(
            id: UUID(), orderId: UUID(), menuItemId: UUID(), itemName: name, unitPriceCents: 1,
            department: "cucina", vatRate: 10, quantity: 1, variants: [], note: nil, course: course,
            status: .inviata, createdAt: .now, isHeld: held)
    }
    let job = try #require(OrderPrintBuilder.jobs(
        tableName: "1", waiter: "Anna", time: "20:00",
        lines: [line("Lasagne", course: 1, held: false), line("Tagliata", course: 2, held: true)]
    )["cucina"])
    #expect(job.lines.map(\.text)
        == ["1ª PORTATA", "Lasagne", "2ª PORTATA", "ASPETTA LA CHIAMATA", "Tagliata"])
}
