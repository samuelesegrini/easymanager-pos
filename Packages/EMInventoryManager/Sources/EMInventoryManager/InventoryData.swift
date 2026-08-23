public import EMDesignSystem
public import Foundation
public import EMCoreDomain

public enum InventoryDataFailure: FallimentoLeggibile, Sendable, Equatable {
    case cancelled
    case mutationMayHaveCommitted(String?)
    case unavailable(String?)
    case unauthenticated
    case notFound(String)
    case rejected(String)
    case invalidResponse(String)
    case backend(String?)

    public var mutationDisposition: MutationDisposition {
        if case .mutationMayHaveCommitted = self { return .mayHaveCommitted }
        return .notSent
    }

    /// L'esito, nel vocabolario condiviso: le parole stanno in EMDesignSystem,
    /// il tipo resta di questo pacchetto.
    public var esito: EsitoDiPersistenza {
        switch self {
        case .cancelled: .annullata
        case .mutationMayHaveCommitted: .esitoIncerto
        case .unavailable: .serverNonRaggiungibile
        case .unauthenticated: .sessioneScaduta
        case .notFound(let cosa): .nonTrovato(cosa)
        case .rejected(let codice): .rifiutata(codice)
        case .invalidResponse: .rispostaNonValida
        case .backend: .nonRiuscita
        }
    }

    public var displayMessage: String { esito.displayMessage }

    /// Ogni caso di ``EMCoreError`` ha una risposta esplicita: un `default` che
    /// stringifica l'errore rimetterebbe il vocabolario di EMCore dentro questo
    /// pacchetto, che è esattamente ciò che la seam esiste per impedire.
    init(_ error: EMCoreError) {
        switch error {
        case .cancelled(.mayHaveCommitted):
            self = .mutationMayHaveCommitted("cancelled")
        case .connectivity(let failure) where failure.disposition == .mayHaveCommitted:
            self = .mutationMayHaveCommitted(failure.diagnosticCode)
        case .cancelled:
            self = .cancelled
        case .connectivity(let failure):
            self = .unavailable(failure.diagnosticCode)
        case .configuration:
            self = .unavailable("configuration")
        case .unauthenticated:
            self = .unauthenticated
        case .forbidden:
            self = .rejected("forbidden")
        case .validation(let failure):
            self = .rejected(failure.diagnosticCode)
        case .conflict(let failure):
            self = .rejected(failure.diagnosticCode)
        case .notFound(let reference):
            self = .notFound(reference.kind)
        case .invalidResponse(let failure):
            self = .invalidResponse(failure.diagnosticCode)
        case .backend(let failure):
            self = .backend(failure.diagnosticCode)
        }
    }
}

public protocol InventoryData: Sendable {
    func overview() async throws(InventoryDataFailure) -> InventoryOverview
    func productBy(barcode: String) async throws(InventoryDataFailure) -> ProductStock?
    func createProduct(
        barcode: String?, name: String, unit: String, minStock: Double
    ) async throws(InventoryDataFailure) -> UUID
    func recordMovement(
        productId: UUID, quantity: Double, lot: String?, expiry: Date?,
        kind: MovementKind, staffId: UUID?, unitCostCents: Int?
    ) async throws(InventoryDataFailure) -> UUID
}

public struct EMCoreInventoryData: InventoryData {
    private let inventory: Inventory

    public init(inventory: Inventory) { self.inventory = inventory }

    public func overview() async throws(InventoryDataFailure) -> InventoryOverview {
        try await translate { try await inventory.overview() }
    }

    public func productBy(barcode: String) async throws(InventoryDataFailure) -> ProductStock? {
        try await translate { try await inventory.productBy(barcode: barcode) }
    }

    public func createProduct(
        barcode: String?, name: String, unit: String, minStock: Double
    ) async throws(InventoryDataFailure) -> UUID {
        try await translate {
            try await inventory.createProduct(
                barcode: barcode, name: name, unit: unit, minStock: minStock
            )
        }
    }

    public func recordMovement(
        productId: UUID, quantity: Double, lot: String?, expiry: Date?,
        kind: MovementKind, staffId: UUID?, unitCostCents: Int?
    ) async throws(InventoryDataFailure) -> UUID {
        try await translate {
            try await inventory.recordMovement(
                productId: productId, quantity: quantity, lot: lot,
                expiry: expiry, kind: kind, staffId: staffId,
                unitCostCents: unitCostCents
            )
        }
    }

    private func translate<Value: Sendable>(
        _ operation: () async throws -> Value
    ) async throws(InventoryDataFailure) -> Value {
        do {
            return try await operation()
        } catch let error as EMCoreError {
            throw InventoryDataFailure(error)
        } catch {
            throw .unavailable(String(describing: error))
        }
    }
}
