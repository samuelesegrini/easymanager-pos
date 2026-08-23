import Testing
import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
import EMMoney
import EMDesignSystem
@testable import EMCheckout

/// I buoni pasto: denaro che entra, ma con una regola che il contante non ha —
/// non danno resto.
@Suite("Buoni pasto")
struct VoucherTests {
    @Test("Due buoni da 8 € su un conto da 20 € valgono 16 €")
    func addsUpBelowTheBill() {
        #expect(voucherAmount(value: Money(cents: 800), count: 2,
                              outstanding: Money(cents: 2000)) == Money(cents: 1600))
    }

    @Test("Un buono da 8 € su un conto da 6 € vale 6 €: il resto non si dà")
    func neverGivesChange() {
        // È la regola che distingue un buono dal contante, e l'unica ragione per
        // cui questa funzione esiste invece di una moltiplicazione a schermo.
        // Registrare 8,00 gonfierebbe l'incasso di 2,00 che nessuno ha ricevuto.
        #expect(voucherAmount(value: Money(cents: 800), count: 1,
                              outstanding: Money(cents: 600)) == Money(cents: 600))
    }

    @Test("Il buono che copre esattamente il conto lo copre tutto")
    func exactCoverage() {
        #expect(voucherAmount(value: Money(cents: 600), count: 1,
                              outstanding: Money(cents: 600)) == Money(cents: 600))
    }

    @Test("Un conto già saldato non assorbe buoni")
    func nothingLeftTakesNothing() {
        #expect(voucherAmount(value: Money(cents: 800), count: 1,
                              outstanding: .zero) == .zero)
    }

    @Test("Zero buoni, o un buono senza valore, non valgono niente")
    func zeroCountOrValue() {
        #expect(voucherAmount(value: Money(cents: 800), count: 0,
                              outstanding: Money(cents: 2000)) == .zero)
        #expect(voucherAmount(value: .zero, count: 3,
                              outstanding: Money(cents: 2000)) == .zero)
        #expect(voucherAmount(value: Money(cents: 800), count: -1,
                              outstanding: Money(cents: 2000)) == .zero)
    }

    @Test("Contanti e POS non possono superare il residuo")
    func cashAndPosRejectOverpayment() {
        #expect(throws: CheckoutFailure.overpayment(
            method: .contanti,
            amount: Money(cents: 700),
            outstanding: Money(cents: 600)
        )) {
            try validatePaymentRecording(
                method: .contanti,
                amount: Money(cents: 700),
                outstanding: Money(cents: 600)
            )
        }
        #expect(throws: CheckoutFailure.overpayment(
            method: .pos,
            amount: Money(cents: 700),
            outstanding: Money(cents: 600)
        )) {
            try validatePaymentRecording(
                method: .pos,
                amount: Money(cents: 700),
                outstanding: Money(cents: 600)
            )
        }
    }

    @Test("Un pagamento a zero non viene registrato")
    func zeroPaymentIsRejected() {
        #expect(throws: CheckoutFailure.invalidPaymentAmount(method: .contanti, amount: .zero)) {
            try validatePaymentRecording(method: .contanti, amount: .zero, outstanding: Money(cents: 600))
        }
    }

    @Test("Gli errori di pagamento formattano gli importi per la UI")
    func paymentFailuresUseMoneyFormatting() {
        #expect(CheckoutFailure.overpayment(
            method: .contanti,
            amount: Money(cents: 700),
            outstanding: Money(cents: 600)
        ).displayMessage == """
        Pagamento contanti da \(EMMoneyFormat.testo(cents: 700)) rifiutato: \
        restano \(EMMoneyFormat.testo(cents: 600)).
        """)

        #expect(CheckoutFailure.invalidPaymentAmount(
            method: .pos,
            amount: .zero
        ).displayMessage == "Pagamento pos da \(EMMoneyFormat.testo(cents: 0)) rifiutato.")
    }

    /// Il dettaglio tecnico resta leggibile, ma non passa dallo schermo di cassa.
    ///
    /// Prima esisteva un caso combinato `.repository, .loyalty, .hardware` che
    /// restituiva la stringa associata: al cassiere arrivava `ReteCaduta()`, o un
    /// `23514` di PostgREST, nel momento in cui il messaggio conta di piu'.
    @Test("Il guasto tecnico si mostra tradotto e si diagnostica per intero")
    func technicalFailuresNeverLeakRawDetailToTheCashier() {
        let grezzo = "PostgrestError(code: 23514, message: \"ordine non aperto\")"

        for failure in [CheckoutFailure.repository(grezzo), .loyalty(grezzo)] {
            #expect(
                !failure.displayMessage.contains(grezzo),
                "il dettaglio grezzo non deve comparire in cassa"
            )
            #expect(!failure.displayMessage.isEmpty)
            #expect(failure.diagnosticDetail == grezzo, "ma deve restare diagnosticabile")
        }

        // `.hardware` e' l'eccezione dichiarata: la stringa arriva gia' scritta
        // per l'operatore da `HardwareIssue.displayMessage`, quindi si mostra.
        let guasto = "Carta esaurita nel registratore."
        #expect(CheckoutFailure.hardware(guasto).displayMessage == guasto)

        // Un errore di dominio non ha dettaglio tecnico da esporre.
        #expect(CheckoutFailure.checkout(.noCustomer).diagnosticDetail == nil)
    }

    @Test("Il buono pasto sulla RT non è né contante né elettronico")
    func hasItsOwnFiscalMethod() {
        #expect(fiscalMethod(.buonoPasto) == .buonoPasto)
        #expect(fiscalMethod(.contanti) == .contanti)
        #expect(fiscalMethod(.pos) == .elettronico)
        #expect(fiscalMethod(.altro) == .nonRiscosso)
    }
}
