import Foundation
import Testing
import EMCoreDomain
import EMHardwareKit
import EMMoney
@testable import EMOrderTaking


func authoritativeLine(
    orderID: UUID = UUID(),
    itemName: String,
    unitPriceCents: Int,
    department: String,
    quantity: Int = 1,
    variants: [OrderVariant] = [],
    note: String? = nil,
    course: Int = 1
) -> OrderLine {
    OrderLine(
        id: UUID(), orderId: orderID, menuItemId: UUID(), itemName: itemName,
        unitPriceCents: unitPriceCents, department: department, quantity: quantity,
        variants: variants, note: note, course: course, status: .inviata,
        createdAt: Date(timeIntervalSince1970: 1_000)
    )
}

func mixedDepartmentLines(orderID: UUID = UUID()) -> [OrderLine] {
    [
        authoritativeLine(
            orderID: orderID, itemName: "Margherita server", unitPriceCents: 800,
            department: "pizzeria", quantity: 2,
            variants: [OrderVariant(name: "Senza basilico", priceDeltaCents: 0)]
        ),
        authoritativeLine(
            orderID: orderID, itemName: "Diavola", unitPriceCents: 1_000,
            department: "pizzeria", course: 2
        ),
        authoritativeLine(
            orderID: orderID, itemName: "Caffè", unitPriceCents: 120,
            department: "bar", quantity: 3, note: "decaffeinato", course: 3
        ),
    ]
}

@Test func buildsOneJobPerDepartment() {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentLines())
    #expect(Set(jobs.keys) == ["pizzeria", "bar"])
}

@Test func eachJobContainsOnlyItsDepartment() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentLines())
    let texts = try #require(jobs["pizzeria"]).lines.map(\.text)
    #expect(texts.contains("Margherita server"))
    #expect(texts.contains { $0.contains("Diavola") })
    #expect(!texts.contains { $0.contains("Caffè") })
}

@Test func headerContainsTableWaiterAndTime() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentLines())
    let bar = try #require(jobs["bar"])
    #expect(bar.title == "TAVOLO 12")
    #expect(bar.subtitle == "Mario · 20:14")
}

@Test func variantsAndNotesAreIndented() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentLines())
    let pizza = try #require(jobs["pizzeria"])
    #expect(try #require(pizza.lines.first { $0.text == "Senza basilico" }).indented)
    let bar = try #require(jobs["bar"])
    #expect(try #require(bar.lines.first { $0.text == "decaffeinato" }).indented)
}

@Test func quantityTravelsWithDishLine() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentLines())
    let bar = try #require(jobs["bar"])
    #expect(try #require(bar.lines.first { $0.text == "Caffè" }).quantity == 3)
}

@Test func courseHeadingsRemainVisible() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentLines())
    let pizza = try #require(jobs["pizzeria"])
    #expect(pizza.lines.map(\.text).contains("1ª PORTATA"))
    #expect(pizza.lines.map(\.text).contains("2ª PORTATA"))
    let bar = try #require(jobs["bar"])
    #expect(bar.lines.map(\.text).contains("DESSERT"))
}

@Test func noLinesMeansNoJobs() {
    #expect(OrderPrintBuilder.jobs(tableName: "1", waiter: "X",
                                   time: "10:00", lines: []).isEmpty)
}
