import Foundation
import EMCore

// MARK: - Documenti fiscali

/// La superficie dei documenti fiscali posseduta dall'app.
protocol FiscalDocumentData: Sendable {
    func documents(from: Date, to: Date) async throws(AdminDataFailure) -> [FiscalDocument]
    /// Aggiorna l'esito di trasmissione di una giornata, e dice quanti ne ha toccati.
    func setTransmission(
        day: Date, status: TransmissionStatus, detail: String?, raw: String?
    ) async throws(AdminDataFailure) -> Int
    func record(
        kind: FiscalDocumentKind,
        orderID: UUID?,
        parentDocumentID: UUID?,
        docNumber: String?,
        totalCents: Int,
        transmissionStatus: TransmissionStatus,
        transmissionDetail: String?,
        rawResponse: String?,
        staffID: UUID?
    ) async throws(AdminDataFailure) -> UUID
}

struct EMCoreFiscalDocumentData: FiscalDocumentData {
    let ledger: CheckoutLedger

    func documents(from: Date, to: Date) async throws(AdminDataFailure) -> [FiscalDocument] {
        try await admin { try await ledger.fiscalDocuments(from: from, to: to) }
    }

    func setTransmission(
        day: Date, status: TransmissionStatus, detail: String?, raw: String?
    ) async throws(AdminDataFailure) -> Int {
        try await admin {
            try await ledger.setTransmissionStatus(
                date: day, status: status, detail: detail, raw: raw
            )
        }
    }

    func record(
        kind: FiscalDocumentKind,
        orderID: UUID?,
        parentDocumentID: UUID?,
        docNumber: String?,
        totalCents: Int,
        transmissionStatus: TransmissionStatus,
        transmissionDetail: String?,
        rawResponse: String?,
        staffID: UUID?
    ) async throws(AdminDataFailure) -> UUID {
        try await admin {
            try await ledger.recordFiscalDocument(
                kind: kind,
                orderId: orderID,
                parentDocumentId: parentDocumentID,
                docNumber: docNumber,
                totalCents: totalCents,
                transmissionStatus: transmissionStatus,
                transmissionDetail: transmissionDetail,
                rawResponse: rawResponse,
                staffId: staffID
            )
        }
    }
}

// MARK: - Conti aperti e incasso

/// La superficie dei conti posseduta dall'app: quanto si è incassato oggi, le
/// righe di un conto da rendere, e lo svuotamento di uno slot di banco.
protocol RegisterData: Sendable {
    func todayRevenueCents() async throws(AdminDataFailure) -> Int
    func lines(orderID: UUID) async throws(AdminDataFailure) -> [OrderLine]
    func cancelOrder(_ orderID: UUID) async throws(AdminDataFailure)
}

struct EMCoreRegisterData: RegisterData {
    let orders: Orders

    func todayRevenueCents() async throws(AdminDataFailure) -> Int {
        try await admin { try await orders.todayRevenueCents() }
    }

    func lines(orderID: UUID) async throws(AdminDataFailure) -> [OrderLine] {
        try await admin { try await orders.lines(orderId: orderID) }
    }

    func cancelOrder(_ orderID: UUID) async throws(AdminDataFailure) {
        try await admin { try await orders.cancelOrder(orderID) }
    }
}

// MARK: - Ricetta

/// La ricetta di un piatto con tutto ciò che serve a leggerla: le righe, i
/// prodotti fra cui scegliere, i costi unitari e il costo del piatto.
///
/// Quattro letture separate mostravano una ricetta con i costi della volta
/// prima, o un elenco prodotti che non conteneva ancora quello appena aggiunto.
struct RecipeSheet: Sendable, Equatable {
    var items: [RecipeItem] = []
    var products: [ProductStock] = []
    var costs: [ProductCost] = []
    var dishCost: DishCost?
}

/// La superficie della ricetta posseduta dall'app.
protocol RecipeData: Sendable {
    func sheet(menuItemID: UUID) async throws(AdminDataFailure) -> RecipeSheet
    func saveItem(
        menuItemID: UUID, productID: UUID, quantity: Double
    ) async throws(AdminDataFailure)
    func deleteItem(id: UUID) async throws(AdminDataFailure)
}

struct EMCoreRecipeData: RecipeData {
    let inventory: Inventory

    func sheet(menuItemID: UUID) async throws(AdminDataFailure) -> RecipeSheet {
        do {
            async let items = inventory.recipe(menuItemId: menuItemID)
            async let overview = inventory.overview()
            async let dishCosts = inventory.dishCosts()
            let loaded = try await overview
            return try await RecipeSheet(
                items: items,
                products: loaded.stock,
                costs: loaded.costs,
                dishCost: dishCosts.first { $0.menuItemId == menuItemID }
            )
        } catch let failure as EMCoreError {
            throw AdminDataFailure(failure)
        } catch {
            throw .invalidResponse("recipe-sheet")
        }
    }

    func saveItem(
        menuItemID: UUID, productID: UUID, quantity: Double
    ) async throws(AdminDataFailure) {
        try await admin {
            try await inventory.saveRecipeItem(
                menuItemId: menuItemID, productId: productID, quantity: quantity
            )
        }
    }

    func deleteItem(id: UUID) async throws(AdminDataFailure) {
        try await admin { try await inventory.deleteRecipeItem(id: id) }
    }
}
