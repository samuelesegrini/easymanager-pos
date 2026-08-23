import Foundation
import Testing
import EMCoreDomain
import EMMoney
@testable import EMCheckout

/// Capability e prontezza rispondono alla stessa domanda in due momenti: prima
/// dell'operazione, per accendere o spegnere un pulsante; dopo, per rifiutarla.
/// Se le due derivazioni non concordano, il cassiere vede un pulsante acceso e
/// riceve un errore — e non c'è modo di capire quale delle due avesse ragione.
///
/// Dove divergevano vince la più severa: un pulsante spento di troppo fa perdere
/// un gesto, uno acceso di troppo fa perdere fiducia in ciò che la cassa dice.
@Suite("Blocchi: capability e prontezza concordano")
struct BlockerAgreementTests {
    /// Un conto con coperti negativi non è saldabile: `validationErrors` lo
    /// dice, e la prontezza lo riportava già. Le capability no — accendevano
    /// «Salda» su un conto che `settle()` avrebbe poi rifiutato.
    private func invalidPaidSession() -> CheckoutSession {
        let bill = Bill(
            lines: [CheckoutFixtures.orderLine(cents: 1_000)],
            covers: -2,
            coverChargeCents: 0,
            discountCents: 0
        )
        return CheckoutSession(
            bill: bill,
            payments: [],
            customer: nil,
            outstanding: .zero,
            isSuspended: false
        )
    }

    @Test("Un conto strutturalmente invalido non si può saldare")
    func invalidBillCannotBeSettled() {
        let session = invalidPaidSession()

        let capabilities = checkoutCapabilities(for: session, redeemablePoints: 0)
        let readiness = checkoutReadinessForSettlement(session: session)

        #expect(!readiness.isReady)
        #expect(!capabilities.canSettle)
        #expect(!capabilities.canEmitFiscalDocument)
    }

    @Test("Le capability dicono anche perché: il conto non è valido")
    func capabilitiesReportInvalidBillAsAReason() {
        let session = invalidPaidSession()
        let capabilities = checkoutCapabilities(for: session, redeemablePoints: 0)

        let reportsInvalidBill = capabilities.disabledReasons.contains {
            if case .invalidBill = $0 { return true }
            return false
        }
        #expect(reportsInvalidBill)
    }

    /// La proprietà che conta, oltre al caso singolo: qualunque motivo la
    /// prontezza al saldo trovi, le capability non devono offrire il saldo.
    @Test("Nessun blocco al saldo lascia il saldo abilitato", arguments: [
        // conto valido e pagato: saldabile
        (covers: 0, outstanding: 0, lines: 1, settleable: true),
        // conto valido ma non pagato
        (covers: 0, outstanding: 500, lines: 1, settleable: false),
        // conto senza righe
        (covers: 0, outstanding: 0, lines: 0, settleable: false),
        // conto strutturalmente invalido
        (covers: -1, outstanding: 0, lines: 1, settleable: false),
    ])
    func settlementCapabilityFollowsSettlementReadiness(
        covers: Int, outstanding: Int, lines: Int, settleable: Bool
    ) {
        let session = CheckoutSession(
            bill: Bill(
                lines: lines > 0 ? [CheckoutFixtures.orderLine(cents: 1_000)] : [],
                covers: covers,
                coverChargeCents: 0,
                discountCents: 0
            ),
            payments: [],
            customer: nil,
            outstanding: Money(cents: outstanding),
            isSuspended: false
        )

        let capabilities = checkoutCapabilities(for: session, redeemablePoints: 0)
        let readiness = checkoutReadinessForSettlement(session: session)

        #expect(readiness.isReady == settleable)
        #expect(capabilities.canSettle == settleable)
    }

    /// Stessa regola per il sospeso: un conto invalido non si lascia in sospeso.
    @Test("Un conto invalido non si può nemmeno sospendere")
    func invalidBillCannotBeSuspended() {
        let session = CheckoutSession(
            bill: Bill(
                lines: [CheckoutFixtures.orderLine(cents: 1_000)],
                covers: 0,
                coverChargeCents: -100,
                discountCents: 0
            ),
            payments: [],
            customer: CustomerPoints.previewList.first,
            outstanding: Money(cents: 1_000),
            isSuspended: false
        )

        let capabilities = checkoutCapabilities(for: session, redeemablePoints: 0)
        let readiness = checkoutReadinessForSuspension(session: session)

        #expect(!readiness.isReady)
        #expect(!capabilities.canSuspend)
    }
}
