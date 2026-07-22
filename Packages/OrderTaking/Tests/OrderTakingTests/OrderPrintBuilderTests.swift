import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import OrderTaking


@MainActor
func mixedDepartmentDraft() -> [OrderDraft.DraftLine] {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"), quantity: 2,
              variants: [noBasil], course: 1)
    draft.add(item("Diavola", 1000, "pizzeria"), quantity: 1, course: 2)
    draft.add(item("Caffè", 120, "bar"), quantity: 3,
              note: "decaffeinato", course: 3)
    return draft.items
}

@MainActor @Test func buildsOneJobPerDepartment() {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentDraft())
    #expect(Set(jobs.keys) == ["pizzeria", "bar"])
}

@MainActor @Test func eachJobContainsOnlyItsDepartment() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentDraft())
    let texts = try #require(jobs["pizzeria"]).lines.map(\.text)
    #expect(texts.contains { $0.contains("Margherita") })
    #expect(texts.contains { $0.contains("Diavola") })
    #expect(!texts.contains { $0.contains("Caffè") })
}

@MainActor @Test func headerContainsTableWaiterAndTime() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentDraft())
    let bar = try #require(jobs["bar"])
    #expect(bar.title == "TAVOLO 12")
    #expect(bar.subtitle == "Mario · 20:14")
}

@MainActor @Test func variantsAndNotesAreIndented() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentDraft())
    let pizza = try #require(jobs["pizzeria"])
    #expect(try #require(pizza.lines.first { $0.text == "Senza basilico" }).indented)
    let bar = try #require(jobs["bar"])
    #expect(try #require(bar.lines.first { $0.text == "decaffeinato" }).indented)
}

@MainActor @Test func quantityTravelsWithDishLine() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentDraft())
    let bar = try #require(jobs["bar"])
    #expect(try #require(bar.lines.first { $0.text == "Caffè" }).quantity == 3)
}

@MainActor @Test func courseHeadingsRemainVisible() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentDraft())
    let pizza = try #require(jobs["pizzeria"])
    #expect(pizza.lines.map(\.text).contains("1ª PORTATA"))
    #expect(pizza.lines.map(\.text).contains("2ª PORTATA"))
    let bar = try #require(jobs["bar"])
    #expect(bar.lines.map(\.text).contains("DESSERT"))
}

@MainActor @Test func noLinesMeansNoJobs() {
    #expect(OrderPrintBuilder.jobs(tableName: "1", waiter: "X",
                                   time: "10:00", lines: []).isEmpty)
}
