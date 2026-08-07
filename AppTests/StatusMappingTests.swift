import Testing
import EMCore
import EMDesignSystem
import EMHardwareKit
import EMIntegrationsKit
@testable import EasyManager

/// I quattro vocabolari che l'app traduce per conto di pacchetti che non
/// conoscono il design system.
struct AppStatusMappingTests {
    @Test func aFailedTransmissionIsUrgentAndAnUnknownOneIsNot() {
        #expect(EMStatus(transmission: .ok).role == .quiete)
        #expect(EMStatus(transmission: .errore).role == .urgenza)
        // «Sconosciuto» non è un errore: la RT non ha risposto in modo
        // interpretabile, e colorarlo di rosso manderebbe la cassa a cercare un
        // guasto che non c'è.
        #expect(EMStatus(transmission: .sconosciuto).role == .neutro)
    }

    @Test func aDeliveryOrderReadyForPickupCallsForSomeone() {
        #expect(EMStatus(external: .ready).role == .richiamo)
        #expect(EMStatus(external: .rejected).role == .urgenza)
    }

    @Test func closedAndCancelledLookAlikeButNotIdentical() {
        let chiuso = EMStatus(order: .chiuso), annullato = EMStatus(order: .annullato)
        #expect(chiuso.role == annullato.role)      // entrambi conclusi
        #expect(chiuso.symbol != annullato.symbol)  // ma distinguibili
    }

    @Test func aBrokenDeviceIsUrgent() {
        #expect(EMStatus(device: .failing("niente rete")).role == .urgenza)
        #expect(EMStatus(device: .ok).role == .quiete)
    }
}
