import Foundation
import Observation
import EMCore

/// Il modello del magazzino: giacenze, scadenze, lista della spesa, e lo scan-first
/// — scansiona un barcode, trova il prodotto (o crealo), poi carico in due tap.
///
/// Lo scarico per ricetta non passa di qui: lo fa un trigger sul database quando la
/// sala invia una comanda, così vale anche per asporto e delivery.
@MainActor
@Observable
public final class InventoryModel {
    /// Le giacenze di tutti i prodotti, per nome.
    public private(set) var stock: [ProductStock] = []
    /// I lotti con scadenza, i più prossimi prima.
    public private(set) var expiring: [ExpiringLot] = []
    /// I prodotti sotto soglia.
    public private(set) var shopping: [ShoppingItem] = []
    /// L'ultimo prodotto trovato per barcode; `nil` se il codice non è censito.
    public private(set) var scanned: ProductStock?
    /// L'ultimo barcode letto, anche quando non corrisponde a nulla: serve alla UI
    /// per proporre «crea questo prodotto».
    public private(set) var lastScannedCode: String?
    /// L'ultimo errore, in chiaro per la UI.
    public private(set) var lastError: String?
    public private(set) var isLoading = false

    private let repo: InventoryRepository
    private let staffId: UUID?

    public init(client: SupabaseClient, staffId: UUID?) {
        self.repo = InventoryRepository(client: client)
        self.staffId = staffId
    }

    /// Ricarica giacenze, scadenze e lista della spesa.
    public func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            stock = try await repo.stock()
            expiring = try await repo.expiring()
            shopping = try await repo.shoppingList()
        } catch {
            lastError = String(describing: error)
        }
    }

    /// Cerca un prodotto per codice a barre e aggiorna ``scanned``.
    ///
    /// Un codice sconosciuto non è un errore: lascia ``scanned`` a `nil` e tiene il
    /// codice in ``lastScannedCode``, così la UI può offrire di crearlo.
    public func lookup(barcode: String) async {
        lastScannedCode = barcode
        do {
            scanned = try await repo.productBy(barcode: barcode)
        } catch {
            lastError = String(describing: error)
            scanned = nil
        }
    }

    /// Registra un carico (quantità, con lotto e scadenza opzionali) e ricarica.
    public func carico(productId: UUID, quantity: Double,
                       expiry: Date? = nil, lot: String? = nil) async {
        guard quantity > 0 else { return }
        do {
            _ = try await repo.recordMovement(productId: productId, quantity: quantity,
                                              lot: lot, expiry: expiry, kind: .carico,
                                              staffId: staffId)
            await load()
            scanned = stock.first { $0.id == productId }
        } catch {
            lastError = String(describing: error)
        }
    }

    /// Rettifica o scarico manuale (sprechi, correzioni d'inventario).
    public func movimento(productId: UUID, quantity: Double, kind: MovementKind) async {
        guard quantity != 0 else { return }
        do {
            _ = try await repo.recordMovement(productId: productId, quantity: quantity,
                                              lot: nil, expiry: nil, kind: kind,
                                              staffId: staffId)
            await load()
            scanned = stock.first { $0.id == productId }
        } catch {
            lastError = String(describing: error)
        }
    }

    /// Crea un prodotto (barcode sconosciuto) e lo rende lo ``scanned`` corrente,
    /// pronto per il primo carico.
    public func createAndLoad(barcode: String?, name: String,
                              unit: String, minStock: Double) async {
        do {
            let id = try await repo.createProduct(barcode: barcode, name: name,
                                                  unit: unit, minStock: minStock)
            await load()
            scanned = stock.first { $0.id == id }
        } catch {
            lastError = String(describing: error)
        }
    }

    /// I lotti che meritano attenzione (scaduti o in scadenza), i più urgenti prima.
    public func daControllare(now: Date,
                              thresholds: ExpiryThresholds = .standard) -> [ExpiringLot] {
        expiring
            .filter { ExpiryLevel.of(expiry: $0.expiry, now: now, thresholds: thresholds) != .ok }
            .sorted { $0.expiry < $1.expiry }
    }
}
