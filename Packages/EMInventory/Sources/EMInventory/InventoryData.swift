public import EMEssentials
public import Foundation

/// Stable failures produced by an ``InventoryData`` implementation.
public enum InventoryDataFailure: Error, Sendable, Equatable {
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
}

/// Inventory reads and mutations, independent of a database SDK.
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
