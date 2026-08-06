import Testing
import EMCore
import EMDesignSystem
@testable import EMKitchenDisplay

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

    /// Dentro un vocabolario i simboli non si ripetono: è la garanzia che regge
    /// quando il colore non arriva — daltonismo, sole a picco, schermo sbiadito.
    @Test func symbolsAreDistinctWithinTheVocabulary() {
        let simboli = OrderLineStatus.allCases.map { EMStatus(line: $0).symbol }
        #expect(Set(simboli).count == OrderLineStatus.allCases.count)
    }
}
