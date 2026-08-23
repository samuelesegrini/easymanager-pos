import Testing
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney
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
        #expect(EMStatus(device: .unavailable(.notReachable(endpoint: "192.168.1.51"))).role == .urgenza)
        #expect(EMStatus(device: .ready).role == .quiete)
    }

    /// Degradato non è guasto, e la differenza è operativa.
    ///
    /// Con `DeviceHealth` esistevano due soli casi, e una stampante col
    /// coperchio aperto finiva sotto «non risponde»: chi legge va a controllare
    /// la rete invece del coperchio. Ora il terzo caso c'è, e ha un ruolo suo.
    @Test func aDegradedDeviceIsNotTheSameAsABrokenOne() {
        let degradato = EMStatus(device: .degraded(.coverOpen))
        let guasto = EMStatus(device: .unavailable(.notReachable(endpoint: "192.168.1.51")))
        #expect(degradato.role != guasto.role)
        #expect(degradato.role != EMStatus(device: .ready).role)
        // Il messaggio dice *cosa* non va, non solo che qualcosa non va.
        #expect(degradato.label == HardwareIssue.coverOpen.displayMessage)
    }
}
