import Foundation
import Observation
import EMCore
import EMHardwareKit

@Observable
@MainActor
public final class OrderDraft {
    public private(set) var items: [DraftLine] = []
    private var draftTotal = Money.zero
    private var activeSubmissionID: UUID?
    private var retrySubmissionBatch: SubmissionBatch?

    public init() {}

    public struct DraftLine: Identifiable, Sendable, Equatable {
        public let id: UUID
        public let menuItemId: UUID
        public let name: String
        public let unitPriceCents: Int
        public let department: String
        public fileprivate(set) var quantity: Int
        public fileprivate(set) var total: Money
        public let variants: [OrderVariant]
        public let note: String?
        public let course: Int
    }

    struct SubmissionBatch: Sendable {
        let id: UUID
        let lines: [DraftLine]

        var newLines: [NewOrderLine] {
            lines.map {
                NewOrderLine(menuItemId: $0.menuItemId, quantity: $0.quantity,
                             variants: $0.variants, note: $0.note, course: $0.course)
            }
        }
    }

    public var total: Money {
        draftTotal
    }

    public var isEmpty: Bool {
        items.isEmpty
    }

    public func add(_ item: MenuItem, quantity: Int = 1,
                    variants: [MenuItem.Variant] = [], note: String? = nil,
                    course: Int = 1) {
        guard quantity > 0, course > 0 else { return }

        let orderVariants = variants.map {
            OrderVariant(name: $0.name, priceDeltaCents: $0.priceDeltaCents)
        }
        let selected = orderVariants.sorted { lhs, rhs in
            lhs.name == rhs.name
                ? lhs.priceDeltaCents < rhs.priceDeltaCents
                : lhs.name < rhs.name
        }

        var finalPrice = item.priceCents
        for variant in selected {
            let (next, overflow) = finalPrice.addingReportingOverflow(variant.priceDeltaCents)
            guard !overflow else { return }
            finalPrice = next
        }
        guard finalPrice >= 0 else { return }
        guard let lineTotal = Self.checkedLineTotal(
            unitPriceCents: finalPrice, quantity: quantity
        ) else { return }

        let normalizedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let line = DraftLine(
            id: UUID(), menuItemId: item.id, name: item.name,
            unitPriceCents: finalPrice, department: item.department,
            quantity: quantity, total: lineTotal, variants: selected,
            note: normalizedNote?.isEmpty == true ? nil : normalizedNote,
            course: course
        )

        if let index = items.firstIndex(where: {
            $0.menuItemId == line.menuItemId && $0.variants == line.variants
                && $0.note == line.note && $0.course == line.course
        }) {
            let (mergedQuantity, overflow) = items[index].quantity
                .addingReportingOverflow(quantity)
            guard !overflow,
                  let mergedTotal = Self.checkedLineTotal(
                      unitPriceCents: items[index].unitPriceCents,
                      quantity: mergedQuantity
                  ) else { return }

            var prospectiveItems = items
            prospectiveItems[index].quantity = mergedQuantity
            prospectiveItems[index].total = mergedTotal
            guard let prospectiveTotal = Self.checkedAggregateTotal(for: prospectiveItems) else {
                return
            }
            items = prospectiveItems
            draftTotal = prospectiveTotal
        } else {
            let prospectiveItems = items + [line]
            guard let prospectiveTotal = Self.checkedAggregateTotal(for: prospectiveItems) else {
                return
            }
            items = prospectiveItems
            draftTotal = prospectiveTotal
        }
    }

    public func remove(_ id: DraftLine.ID) {
        let prospectiveItems = items.filter { $0.id != id }
        guard let prospectiveTotal = Self.checkedAggregateTotal(for: prospectiveItems) else {
            return
        }
        items = prospectiveItems
        draftTotal = prospectiveTotal
    }

    public func changeQuantity(_ id: DraftLine.ID, to quantity: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }

        if quantity <= 0 {
            var prospectiveItems = items
            prospectiveItems.remove(at: index)
            guard let prospectiveTotal = Self.checkedAggregateTotal(for: prospectiveItems) else {
                return
            }
            items = prospectiveItems
            draftTotal = prospectiveTotal
        } else {
            guard let lineTotal = Self.checkedLineTotal(
                unitPriceCents: items[index].unitPriceCents, quantity: quantity
            ) else { return }
            var prospectiveItems = items
            prospectiveItems[index].quantity = quantity
            prospectiveItems[index].total = lineTotal
            guard let prospectiveTotal = Self.checkedAggregateTotal(for: prospectiveItems) else {
                return
            }
            items = prospectiveItems
            draftTotal = prospectiveTotal
        }
    }

    public func clear() {
        items.removeAll()
        draftTotal = .zero
        if activeSubmissionID == nil {
            retrySubmissionBatch = nil
        }
    }

    public func newLines() -> [NewOrderLine] {
        items.map {
            NewOrderLine(menuItemId: $0.menuItemId, quantity: $0.quantity,
                         variants: $0.variants, note: $0.note, course: $0.course)
        }
    }

    func beginSubmission() throws -> SubmissionBatch {
        guard activeSubmissionID == nil else {
            throw OrderSubmissionError.inProgress
        }
        let batch = retrySubmissionBatch ?? SubmissionBatch(id: UUID(), lines: items)
        activeSubmissionID = batch.id
        return batch
    }

    func cancelSubmission(_ batch: SubmissionBatch) {
        guard activeSubmissionID == batch.id else { return }
        retrySubmissionBatch = batch
        activeSubmissionID = nil
    }

    func completeSubmission(_ batch: SubmissionBatch) {
        guard activeSubmissionID == batch.id else { return }
        var remainingItems = items
        var remainingTotalCents = draftTotal.cents
        for submittedLine in batch.lines {
            guard let index = remainingItems.firstIndex(where: {
                $0.id == submittedLine.id
            }) else { continue }

            if remainingItems[index].quantity <= submittedLine.quantity {
                remainingTotalCents -= remainingItems[index].total.cents
                remainingItems.remove(at: index)
            } else {
                let remainingQuantity = remainingItems[index].quantity - submittedLine.quantity
                let submittedCents = submittedLine.total.cents
                remainingTotalCents -= submittedCents
                remainingItems[index].quantity = remainingQuantity
                remainingItems[index].total = Money(
                    cents: remainingItems[index].total.cents - submittedCents
                )
            }
        }
        items = remainingItems
        draftTotal = Money(cents: remainingTotalCents)
        if retrySubmissionBatch?.id == batch.id {
            retrySubmissionBatch = nil
        }
        activeSubmissionID = nil
    }

    private static func checkedLineTotal(unitPriceCents: Int, quantity: Int) -> Money? {
        let (cents, overflow) = unitPriceCents.multipliedReportingOverflow(by: quantity)
        guard !overflow else { return nil }
        return Money(cents: cents)
    }

    private static func checkedAggregateTotal(for lines: [DraftLine]) -> Money? {
        var cents = 0
        for line in lines {
            let (next, overflow) = cents.addingReportingOverflow(line.total.cents)
            guard !overflow else { return nil }
            cents = next
        }
        return Money(cents: cents)
    }
}
