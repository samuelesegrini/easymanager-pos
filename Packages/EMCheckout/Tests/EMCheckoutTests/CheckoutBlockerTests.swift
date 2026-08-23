import Foundation
import Testing
import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMCheckout

@Suite("Blocchi e scenari")
struct CheckoutBlockerTests {
    /// Ogni blocco deve avere un suggerimento: era il buco di avere due
    /// vocabolari: `checkoutRepairSuggestions` ne vedeva otto su diciannove, e i
    /// motivi di capability restavano senza recupero perche' vivevano altrove.
    @Test("Nessun blocco resta senza suggerimento di recupero")
    func everyBlockerHasARepairSuggestion() {
        let emissione = FiscalEmissionResult(
            kind: .scontrino, orderId: nil, parentDocumentId: nil,
            documentNumber: "DOC-1", total: Money(cents: 100),
            transmissionStatus: .ok, transmissionDetail: nil, rawResponse: nil,
            stampedOrder: false, recordedDocumentId: nil, registryFailureMessage: "offline"
        )
        let tutti: [CheckoutBlocker] = [
            .noOutstandingAmount,
            .paymentMethodDisabled(.pos),
            .manualElectronicPaymentDisabled,
            .missingCustomer,
            .alreadySuspended,
            .suspendedBillsNotSupported(.retail),
            .emptyBill,
            .invalidBill([.negativeCovers(-1)]),
            .notFullyPaid(Money(cents: 500)),
            .nothingToSuspend,
            .noRedeemablePoints,
            .alreadyFiscalized(.scontrino),
            .needsReconciliation(emissione),
        ]

        for blocco in tutti {
            #expect(
                !checkoutRepairSuggestions(for: [blocco]).isEmpty,
                "il blocco \(blocco) non ha un suggerimento"
            )
            #expect(!blocco.displayMessage.isEmpty, "il blocco \(blocco) non ha un messaggio")
        }
    }

    /// Capability e prontezza parlano lo stesso vocabolario: e' la proprieta' che
    /// la fusione dei due enum esiste per garantire.
    @Test("Capability e prontezza riportano lo stesso tipo di blocco")
    func capabilitiesAndReadinessShareOneVocabulary() {
        let session = CheckoutSession(
            bill: Bill(lines: [CheckoutFixtures.orderLine("Margherita", cents: 800)],
                       covers: 0, coverChargeCents: 0, discountCents: 0),
            payments: [], customer: nil, outstanding: Money(cents: 800), isSuspended: false
        )
        let capability: [CheckoutBlocker] = checkoutCapabilities(for: session, redeemablePoints: 0).disabledReasons
        let prontezza: [CheckoutBlocker] = checkoutReadinessForSettlement(session: session).issues

        #expect(prontezza.contains(.notFullyPaid(Money(cents: 800))))
        #expect(capability.contains(.notFullyPaid(Money(cents: 800))),
                "lo stesso blocco, letto dalle due viste, e' lo stesso valore")
    }

    /// Il locale che non e' nessuno dei tre preset: sospesi si', coperto no.
    /// Prima non era esprimibile senza ricompilare il pacchetto.
    @Test("Uno scenario fuori dai tre preset e' un valore come gli altri")
    func aScenarioOutsideThePresetsIsJustAValue() {
        let gastronomia = CheckoutScenario(
            displayName: "gastronomia",
            supportsSuspendedBills: true,
            supportsCoverCharge: false
        )
        #expect(gastronomia.supportsSuspendedBills)
        #expect(!gastronomia.supportsCoverCharge)

        // E la frase mostrata in cassa usa il suo nome, non quello di un preset.
        let blocco = CheckoutBlocker.suspendedBillsNotSupported(gastronomia)
        #expect(blocco.displayMessage.contains("gastronomia"))
    }

    /// Le sezioni di diagnostica non stanno davanti al cassiere durante un
    /// servizio: la cassa mostrava lock, note, coda di sincronizzazione e log
    /// eventi in mezzo alle sezioni che servono a incassare.
    @Test("La diagnostica in cassa e' spenta salvo richiesta esplicita")
    func operatorDiagnosticsAreOffByDefault() {
        #expect(!CheckoutConfiguration.standard.showsOperatorDiagnostics)
        #expect(!CheckoutConfiguration().showsOperatorDiagnostics)
        #expect(CheckoutConfiguration(showsOperatorDiagnostics: true).showsOperatorDiagnostics)
    }

    @Test("I preset storici conservano il comportamento di prima")
    func presetsKeepTheirOldBehaviour() {
        #expect(CheckoutScenario.restaurant.supportsSuspendedBills)
        #expect(CheckoutScenario.restaurant.supportsCoverCharge)
        #expect(!CheckoutScenario.quickService.supportsSuspendedBills)
        #expect(!CheckoutScenario.retail.supportsSuspendedBills)
    }
}
