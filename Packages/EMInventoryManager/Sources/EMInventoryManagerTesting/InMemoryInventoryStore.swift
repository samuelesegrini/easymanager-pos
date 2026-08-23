public import Foundation
public import EMCoreDomain
public import EMInventoryManager

/// Un magazzino che tiene tutto in memoria.
///
/// L'adapter deterministico del pacchetto, spedito invece che nascosto: chi
/// integra EMInventoryManager prova carichi, scarichi e scadenze senza un
/// database.
public actor InMemoryInventoryStore {
    public private(set) var overviewValue: InventoryOverview
    public private(set) var byBarcode: [String: ProductStock]
    /// Cosa è stato scritto.
    public private(set) var creati: [(name: String, unit: String, minStock: Double)] = []
    public private(set) var movimenti: [(productId: UUID, quantity: Double, kind: MovementKind)] = []

    public var failure: InventoryDataFailure?

    public init(
        overview: InventoryOverview = InventoryOverview(
            stock: [], expiring: [], shopping: [], costs: []
        ),
        byBarcode: [String: ProductStock] = [:],
        failure: InventoryDataFailure? = nil
    ) {
        self.overviewValue = overview
        self.byBarcode = byBarcode
        self.failure = failure
    }

    /// Fa fallire ogni operazione successiva, per disegnare lo stato di errore.
    public func fail(with failure: InventoryDataFailure?) { self.failure = failure }

    private func guardFailure() throws(InventoryDataFailure) {
        if let failure { throw failure }
    }

    /// La superficie pronta da iniettare.
    public var data: any InventoryData { Superficie(store: self) }
}

extension InMemoryInventoryStore {
    public struct Superficie: InventoryData {
        let store: InMemoryInventoryStore

        public func overview() async throws(InventoryDataFailure) -> InventoryOverview {
            try await store.readOverview()
        }
        public func productBy(
            barcode: String
        ) async throws(InventoryDataFailure) -> ProductStock? {
            try await store.lookup(barcode: barcode)
        }
        public func createProduct(
            barcode: String?, name: String, unit: String, minStock: Double
        ) async throws(InventoryDataFailure) -> UUID {
            try await store.create(name: name, unit: unit, minStock: minStock)
        }
        public func recordMovement(
            productId: UUID, quantity: Double, lot: String?, expiry: Date?,
            kind: MovementKind, staffId: UUID?, unitCostCents: Int?
        ) async throws(InventoryDataFailure) -> UUID {
            try await store.record(productId: productId, quantity: quantity, kind: kind)
        }
    }

    func readOverview() throws(InventoryDataFailure) -> InventoryOverview {
        try guardFailure()
        return overviewValue
    }
    func lookup(barcode: String) throws(InventoryDataFailure) -> ProductStock? {
        try guardFailure()
        return byBarcode[barcode]
    }
    func create(
        name: String, unit: String, minStock: Double
    ) throws(InventoryDataFailure) -> UUID {
        try guardFailure()
        creati.append((name, unit, minStock))
        return UUID()
    }
    func record(
        productId: UUID, quantity: Double, kind: MovementKind
    ) throws(InventoryDataFailure) -> UUID {
        try guardFailure()
        movimenti.append((productId, quantity, kind))
        return UUID()
    }
}
