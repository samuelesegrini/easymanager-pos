import Foundation
import Observation
import EMCheckout
import EMCheckoutFiscalIT
import EMCheckoutUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMMoney

/// Il reso di un documento, come stato che si può guidare.
///
/// La logica stava dentro la vista: quali righe tornano indietro, come si
/// costruiscono le righe fiscali, quale RT le batte, e cosa dire quando il
/// registro non risponde. Sono decisioni che muovono denaro davanti al fisco, e
/// l'unico modo di eseguirle era disegnare una schermata.
@Observable
@MainActor
final class ResoModel {
    private(set) var righe: [CheckoutRefundPlan.Item] = []
    private(set) var inCorso = false
    /// La RT non ha risposto: il reso può essere uscito. Finché non lo si guarda
    /// sulla carta non si ribatte.
    private(set) var esitoIncerto = false
    var fatto = false
    var quantita: [UUID: Int] = [:]
    /// Come tornano i soldi: conta per la quadratura della sera.
    var metodo: CheckoutPaymentMethod = .contanti
    var avviso: String?

    private let registry: any CheckoutPaymentDataStore
    private let devices: any HardwareAdminData
    private let bills: any CheckoutOrderDataStore
    private let documento: EMCoreDomain.FiscalDocument
    private let staffID: UUID?
    private var piano: CheckoutRefundPlan?
    private var incerto: CheckoutFiscalRefund?
    /// Quanto del documento non è ancora tornato indietro.
    private var residuo = Money.zero
    private let issuer: (@MainActor ([DeviceConfiguration]) async -> any CheckoutFiscalIssuing)

    /// - Parameter registry: il registro dei documenti. È la superficie stretta
    ///   della cassa, non le tre insieme: un reso registra, non incassa.
    init(
        registry: any CheckoutPaymentDataStore,
        devices: any HardwareAdminData,
        bills: any CheckoutOrderDataStore,
        documento: EMCoreDomain.FiscalDocument,
        staffID: UUID?,
        issuer: @escaping @MainActor ([DeviceConfiguration]) async -> any CheckoutFiscalIssuing
            = { rows in HardwareCheckoutFiscalIssuer(hub: await HardwareComposer.buildRegistry(from: rows)) }
    ) {
        self.registry = registry
        self.devices = devices
        self.bills = bills
        self.documento = documento
        self.staffID = staffID
        self.issuer = issuer
    }

    /// Il totale che si sta per rendere.
    var totale: Money {
        piano?.total(of: quantita) ?? .zero
    }

    /// `true` quando c'è almeno una riga da rendere.
    var puoEmettere: Bool {
        totale > .zero && !esitoIncerto
    }

    func carica() async {
        guard let orderId = documento.orderId else {
            avviso = String(localized: """
                Questo documento non è legato a un ordine: il reso va fatto a mano sulla RT.
                """)
            return
        }
        do {
            try await leggi(orderId)
        } catch {
            avviso = String(localized: "Non riesco a leggere il conto: riprova quando torna la rete.")
        }
    }

    /// Il conto e quello che ne è già stato reso, da qualunque cassa.
    private func leggi(_ orderId: UUID) async throws(CheckoutDataFailure) {
        let conto = try await bills.bill(orderID: orderId)
        let resi = try await registry.fiscalDocuments(orderId: orderId)
            .filter { $0.kind == .reso && $0.parentDocumentId == documento.id }
        let piano = CheckoutRefundPlan(
            bill: Bill(lines: conto.lines, order: conto.order),
            refunded: resi.flatMap { $0.refundedItems ?? [] }
        )
        self.piano = piano
        righe = piano.items
        residuo = Money(cents: documento.totalCents - resi.reduce(0) { $0 + $1.totalCents })
    }

    func emetti() async {
        guard !inCorso else { return }
        inCorso = true
        defer { inCorso = false }

        guard let reso = await daEmettere() else { return }

        guard let rows = try? await devices.active(), !rows.isEmpty else {
            avviso = String(localized: "Nessun registratore fiscale configurato in Hardware.")
            return
        }

        // Battere, timbrare, registrare e classificare è un modulo della cassa:
        // qui si chiama, non si riscrive.
        let emitter = CheckoutFiscalEmitter(
            issuer: await issuer(rows),
            registry: registry,
            staffID: staffID
        )
        do {
            let esito = try await emitter.refund(
                reso,
                orderID: documento.orderId,
                parentDocumentID: documento.id,
                method: metodo
            )
            concludi(esito)
        } catch {
            guard error == .fiscalOutcomeUnknown else {
                avviso = error.displayMessage
                return
            }
            incerto = reso
            esitoIncerto = true
            avviso = String(localized: """
                La RT non ha risposto: guarda se il reso è uscito prima di fare altro.
                """)
        }
    }

    /// Il reso è uscito anche se la RT non l'ha detto: si registra col numero
    /// letto sulla carta, senza ribatterlo.
    func registraStampato(numero: String) async {
        let numero = numero.trimmingCharacters(in: .whitespaces)
        guard let reso = incerto, !numero.isEmpty, !inCorso else { return }
        inCorso = true
        defer { inCorso = false }
        let emitter = CheckoutFiscalEmitter(
            issuer: RegistratoreAssente(), registry: registry, staffID: staffID
        )
        let esito = await emitter.recordPrintedRefund(
            reso, documentNumber: numero, orderID: documento.orderId,
            parentDocumentID: documento.id, method: metodo
        )
        chiudiIncerto()
        concludi(esito)
    }

    /// Dalla RT non è uscito niente: si può riprovare.
    func nonStampato() {
        chiudiIncerto()
    }

    private func chiudiIncerto() {
        incerto = nil
        esitoIncerto = false
        avviso = nil
    }

    /// Il documento è uscito. Se il registro non l'ha preso, quel che resta da
    /// fare è riconciliare, non riprovare: ribattere stamperebbe un secondo reso.
    private func concludi(_ esito: FiscalEmissionResult) {
        if esito.needsReconciliation {
            avviso = String(localized: """
                Reso battuto, ma il registro non l'ha preso: va riconciliato a mano \
                prima di ribattere.
                """)
        }
        fatto = true
    }

    /// Il reso da battere, o `nil` quando non si può: allora l'avviso dice perché.
    private func daEmettere() async -> CheckoutFiscalRefund? {
        guard puoEmettere, let orderId = documento.orderId else { return nil }
        let chiesto = totale
        do {
            // Si rilegge un attimo prima di stampare: lo stesso scontrino può
            // essere appena stato reso da un'altra cassa.
            try await leggi(orderId)
        } catch {
            avviso = String(localized: "Non riesco a controllare i resi già fatti: riprova quando torna la rete.")
            return nil
        }
        guard let piano, piano.total(of: quantita) == chiesto else {
            quantita = [:]
            avviso = String(localized: "Qualcuno ha già reso parte di questo scontrino: scegli di nuovo le righe.")
            return nil
        }
        // I resi di prima della 0.9 dicono quanto è tornato indietro e non cosa.
        guard chiesto <= residuo else {
            avviso = String(localized: """
                Di questo scontrino restano da rendere \(EMMoneyFormat.testo(cents: max(residuo.cents, 0))).
                """)
            return nil
        }
        do {
            return try piano.refund(
                of: quantita, originalDocumentNumber: documento.docNumber ?? "",
                originalDate: documento.docDate
            )
        } catch {
            avviso = Self.messaggio(error)
            return nil
        }
    }

    /// Cosa dire quando una riga del reso non si puo' battere.
    ///
    /// La quantita' la digita l'operatore: l'unico caso che puo' davvero
    /// capitare e' un totale fuori scala, gli altri sono difese della cassa.
    private static func messaggio(_ failure: CheckoutFiscalValidationFailure) -> String {
        switch failure {
        case .lineTotalOutOfRange:
            String(localized: "Quantità troppo alta per un solo documento.")
        case .quantityNegative, .unitPriceNegative, .discountUnitPriceNotNegative:
            String(localized: "Riga non valida: controlla quantità e prezzo.")
        }
    }
}
