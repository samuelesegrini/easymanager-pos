internal import Foundation
public import EMCoreDomain
public import EMFloorPlanManager

/// Una sala che consegna gli aggiornamenti che le si scrivono.
///
/// L'adapter deterministico del pacchetto, spedito invece che nascosto: la
/// mappa dei tavoli, lo stato stale e la riconnessione si provano senza un
/// database e senza aspettare un realtime.
public struct ScriptedFloorPlanData: FloorPlanData {
    private let script: [FloorPlanUpdate]

    /// - Parameter script: Gli aggiornamenti da consegnare, nell'ordine.
    public init(script: [FloorPlanUpdate]) {
        self.script = script
    }

    /// Una sala con un solo snapshot autorevole.
    public init(snapshot: FloorPlanSnapshot) {
        self.init(script: [.current(snapshot)])
    }

    /// Una sala che parte stale: è lo stato con cui il monitor si apre quando
    /// il server non risponde, e disegnarlo era impossibile senza staccare un
    /// cavo.
    public init(stale failure: FloorPlanDataFailure, last: FloorPlanSnapshot? = nil) {
        self.init(script: [.stale(last, failure)])
    }

    public func updates() -> AsyncStream<FloorPlanUpdate> {
        let script = self.script
        return AsyncStream { continuation in
            for update in script { continuation.yield(update) }
            continuation.finish()
        }
    }
}
