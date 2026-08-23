import Foundation
import Testing
import EMCoreDomain
import EMCore
@testable import EMKitchenDisplay

/// L'adapter su EMCore traduce il vocabolario al confine: la cucina non deve
/// conoscere ``EMCoreError`` per sapere che il monitor non è aggiornato.
@Suite("EMCoreKitchenData")
struct EMCoreKitchenDataTests {
    private let data = EMCoreKitchenData(kitchen: EMCoreClient.unavailable.kitchen)

    @Test("Un backend irraggiungibile arriva come stale con fallimento di feature")
    func unreachableBackendArrivesStale() async {
        var updates: [KitchenUpdate] = []
        for await update in data.updates(department: "cucina") { updates.append(update) }

        #expect(updates == [.stale(nil, .unavailable)])
    }

    /// Avanzare una riga è una mutazione: se un tentativo non partito venisse
    /// riportato come esito incerto, il passe chiederebbe di verificare a mano
    /// una riga che nessuno ha toccato.
    @Test("Un avanzamento non partito non è un esito incerto")
    func notSentAdvanceIsNotUncertain() async {
        do {
            try await data.advance(lineID: UUID(), to: .pronta)
            Issue.record("l'avanzamento doveva fallire")
        } catch {
            #expect(error == .unavailable)
        }
    }
}
