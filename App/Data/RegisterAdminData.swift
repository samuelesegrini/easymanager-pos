import Foundation
import EMCore
import EMCoreDomain

// MARK: - Documenti fiscali

/// La superficie dei documenti fiscali posseduta dall'app.
protocol FiscalDocumentData: Sendable {
    func documents(from: Date, to: Date) async throws(AdminDataFailure) -> [FiscalDocument]
    /// Annota una chiusura già fatta dalla RT, e dice quanti documenti ha preso.
    /// Con lo stesso `id` si può ripetere senza farne due.
    func recordClosing(id: UUID, secondsAgo: Int, fromPanel: Bool) async throws(AdminDataFailure) -> Int
    /// Le ultime chiusure, dalla più recente.
    func latestClosings(limit: Int) async throws(AdminDataFailure) -> [FiscalClosing]
    /// Scrive l'esito dell'invio su una chiusura, e dice quanti documenti ha toccato.
    func setTransmission(
        closingID: UUID, status: TransmissionStatus, detail: String?, raw: String?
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

    func recordClosing(id: UUID, secondsAgo: Int, fromPanel: Bool) async throws(AdminDataFailure) -> Int {
        try await admin {
            try await ledger.recordFiscalClosing(id: id, secondsAgo: secondsAgo, fromPanel: fromPanel)
        }
    }

    func latestClosings(limit: Int) async throws(AdminDataFailure) -> [FiscalClosing] {
        try await admin { try await ledger.latestFiscalClosings(limit: limit) }
    }

    func setTransmission(
        closingID: UUID, status: TransmissionStatus, detail: String?, raw: String?
    ) async throws(AdminDataFailure) -> Int {
        try await admin {
            try await ledger.setTransmissionStatus(
                closingId: closingID, status: status, detail: detail, raw: raw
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
    /// Toglie pezzi da una riga già inviata. Il server chiede il permesso
    /// `annulla_conto` e scrive chi, cosa e perché nel registro.
    func voidLine(_ lineID: UUID, quantity: Int, reason: String) async throws(AdminDataFailure)
    /// Sposta il conto su un tavolo libero, o lo unisce a quello che c'è.
    func moveOrder(
        _ orderID: UUID, toTable tableID: UUID, merging: Bool
    ) async throws(AdminDataFailure) -> UUID
    /// Chiama una portata, e restituisce le righe partite con questa chiamata.
    func fireCourse(orderID: UUID, course: Int) async throws(AdminDataFailure) -> [OrderLine]
    /// I conti che un cliente ha lasciato in sospeso, da saldare.
    ///
    /// Stava nella superficie di `EMLoyalty`; dalla 0.1 il pacchetto clienti
    /// non conosce gli ordini, e il legame fra cliente e conto lo tiene l'app.
    func suspendedOrders(customerID: UUID) async throws(AdminDataFailure) -> [Order]
}

struct EMCoreRegisterData: RegisterData {
    let orders: Orders
    let loyalty: Loyalty

    func todayRevenueCents() async throws(AdminDataFailure) -> Int {
        try await admin { try await orders.todayRevenueCents() }
    }

    func lines(orderID: UUID) async throws(AdminDataFailure) -> [OrderLine] {
        try await admin { try await orders.lines(orderId: orderID) }
    }

    func cancelOrder(_ orderID: UUID) async throws(AdminDataFailure) {
        try await admin { try await orders.cancelOrder(orderID) }
    }

    func voidLine(_ lineID: UUID, quantity: Int, reason: String) async throws(AdminDataFailure) {
        try await admin { try await orders.voidLine(lineID, quantity: quantity, reason: reason) }
    }

    func moveOrder(
        _ orderID: UUID, toTable tableID: UUID, merging: Bool
    ) async throws(AdminDataFailure) -> UUID {
        try await admin {
            try await orders.moveOrder(orderID, toTable: tableID, merging: merging)
        }
    }

    func fireCourse(orderID: UUID, course: Int) async throws(AdminDataFailure) -> [OrderLine] {
        try await admin { try await orders.fireCourse(orderId: orderID, course: course) }
    }

    func suspendedOrders(customerID: UUID) async throws(AdminDataFailure) -> [Order] {
        try await admin { try await loyalty.suspendedOrders(customerId: customerID) }
    }
}

// MARK: - Ricetta

/// La ricetta di un piatto, letta per intero.
///
/// È il valore di EMCore, non una sua copia: aveva gli stessi quattro campi, e
/// un secondo tipo identico è solo un posto in più dove possono divergere. La
/// sala ha già fatto questa scelta con `FloorPlanSnapshot`.
typealias RecipeSheet = EMCoreDomain.RecipeSheet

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
        try await admin { try await inventory.recipeSheet(menuItemId: menuItemID) }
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
