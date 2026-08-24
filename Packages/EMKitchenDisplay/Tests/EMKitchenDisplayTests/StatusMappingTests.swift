import Testing
import EMDesignSystem
@testable import EMKitchenDisplay
@testable import EMKitchenDisplayUI

struct StatusMappingTests {
    /// Il semaforo dell'attesa: verde, ambra, rosso. È lo stesso vocabolario
    /// delle scadenze in magazzino, e adesso lo è per costruzione.
    @Test func theWaitTrafficLightKeepsItsMeaning() {
        #expect(WaitLevel.calmo.status.role == .quiete)
        #expect(WaitLevel.attesa.status.role == .attesa)
        #expect(WaitLevel.ritardo.status.role == .urgenza)
    }

    @Test func everyWaitLevelSpeaks() {
        // Il pallino d'attesa era un `Circle` muto e il lettore lo saltava.
        for livello in WaitLevel.allCases {
            #expect(!livello.status.symbol.isEmpty)
        }
    }

    @Test func lineStatusesWalkFromWaitingToDone() {
        #expect(EMStatus(line: .inviata).role == .attesa)
        #expect(EMStatus(line: .inPreparazione).role == .corso)
        #expect(EMStatus(line: .servita).role == .neutro)
    }

    /// Una riga pronta al passe si sta raffreddando: è la definizione di
    /// `richiamo`. Oggi in cucina non ha colore affatto.
    @Test func aReadyLineCallsForSomeone() {
        #expect(EMStatus(line: .pronta).role == .richiamo)
    }

    // «I simboli non si ripetono» e «nessuna etichetta è vuota» stavano qui e
    // in ExpiryStatusTests, copiati. Ora l'invariante vale per tutti i
    // vocabolari insieme, in AppTests/VocabolariDiStatoTests: un vocabolario
    // nuovo ci entra conformando il protocollo, non ricopiando due test.
}
