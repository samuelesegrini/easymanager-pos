public import Foundation
public import EMCoreDomain
public import EMKitchenDisplay

/// Una cucina che consegna gli aggiornamenti che le si scrivono.
///
/// L'adapter deterministico del pacchetto, spedito invece che nascosto: chi
/// integra EMKitchenDisplay prova il monitor — compresi lo stato stale e la
/// riconnessione — senza un database e senza aspettare.
public final class ScriptedKitchenData: KitchenData, @unchecked Sendable {
    private let script: [KitchenUpdate]
    private let lock = NSLock()
    private var advanced: [(lineID: UUID, status: OrderLineStatus)] = []
    private var failure: KitchenDataFailure?

    /// - Parameters:
    ///   - script: Gli aggiornamenti da consegnare, nell'ordine.
    ///   - failure: Se valorizzato, ``advance(lineID:to:)`` fallisce così.
    public init(script: [KitchenUpdate], failure: KitchenDataFailure? = nil) {
        self.script = script
        self.failure = failure
    }

    /// Un monitor con un solo snapshot autorevole.
    public convenience init(snapshot: KitchenSnapshot) {
        self.init(script: [.current(snapshot)])
    }

    /// Le righe fatte avanzare, nell'ordine in cui è successo.
    public var righeAvanzate: [(lineID: UUID, status: OrderLineStatus)] {
        lock.withLock { advanced }
    }

    /// Fa fallire ogni avanzamento successivo.
    public func fail(with failure: KitchenDataFailure?) {
        lock.withLock { self.failure = failure }
    }

    public func updates(department: String) -> AsyncStream<KitchenUpdate> {
        let script = self.script
        return AsyncStream { continuation in
            for update in script { continuation.yield(update) }
            continuation.finish()
        }
    }

    public func advance(
        lineID: UUID, to status: OrderLineStatus
    ) async throws(KitchenDataFailure) {
        let caduta = lock.withLock { () -> KitchenDataFailure? in
            if let failure { return failure }
            advanced.append((lineID, status))
            return nil
        }
        if let caduta { throw caduta }
    }
}
