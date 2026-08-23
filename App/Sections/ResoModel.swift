import Foundation
import Observation
import EMCheckout
import EMCore
import EMCoreDomain
import EMFiscalIT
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
    private(set) var righe: [OrderLine] = []
    private(set) var inCorso = false
    var fatto = false
    var quantita: [UUID: Int] = [:]
    var avviso: String?

    private let registry: any CheckoutPaymentDataStore
    private let devices: any HardwareAdminData
    private let register: any RegisterData
    private let documento: FiscalDocument
    private let staffID: UUID?
    private let issuer: (@MainActor ([DeviceConfiguration]) async -> any CheckoutFiscalIssuer)

    /// - Parameter registry: il registro dei documenti. È la superficie stretta
    ///   della cassa, non le tre insieme: un reso registra, non incassa.
    init(
        registry: any CheckoutPaymentDataStore,
        devices: any HardwareAdminData,
        register: any RegisterData,
        documento: FiscalDocument,
        staffID: UUID?,
        issuer: @escaping @MainActor ([DeviceConfiguration]) async -> any CheckoutFiscalIssuer
            = { rows in HubFiscalIssuer(hub: await HardwareComposer.buildRegistry(from: rows)) }
    ) {
        self.registry = registry
        self.devices = devices
        self.register = register
        self.documento = documento
        self.staffID = staffID
        self.issuer = issuer
    }

    /// Il totale che si sta per rendere.
    var totale: Money {
        righe.reduce(Money.zero) { somma, riga in
            somma + Money(cents: riga.unitPriceCents * (quantita[riga.id] ?? 0))
        }
    }

    /// `true` quando c'è almeno una riga da rendere.
    var puoEmettere: Bool {
        righe.contains { (quantita[$0.id] ?? 0) > 0 }
    }

    func carica() async {
        guard let orderId = documento.orderId else {
            avviso = String(localized: """
                Questo documento non è legato a un ordine: il reso va fatto a mano sulla RT.
                """)
            return
        }
        righe = (try? await register.lines(orderID: orderId)) ?? []
    }

    func emetti() async {
        inCorso = true
        defer { inCorso = false }

        let daRendere: [FiscalReceipt.Line]
        do {
            daRendere = try righeFiscali()
        } catch {
            avviso = error.displayMessage
            return
        }
        guard !daRendere.isEmpty else { return }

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
                FiscalRefund(
                    lines: daRendere,
                    originalDocumentNumber: documento.docNumber ?? "",
                    originalDate: documento.docDate
                ),
                orderID: documento.orderId,
                parentDocumentID: documento.id
            )
            // Il documento è uscito. Se il registro non l'ha preso, quel che
            // resta da fare è riconciliare, non riprovare: ribattere
            // stamperebbe un secondo reso.
            if esito.needsReconciliation {
                avviso = String(localized: """
                    Reso battuto, ma il registro non l'ha preso: va riconciliato a mano \
                    prima di ribattere.
                    """)
            }
            fatto = true
        } catch {
            avviso = error.displayMessage
        }
    }

    /// Le righe fiscali del reso.
    ///
    /// Una riga può rifiutarsi di nascere: la quantità la digita l'operatore, e
    /// una fuori scala non è un caso da ignorare — è una cosa da dire, prima di
    /// provare a battere il reso.
    private func righeFiscali() throws(HardwareIssue) -> [FiscalReceipt.Line] {
        var fiscali: [FiscalReceipt.Line] = []
        for riga in righe {
            let quantity = quantita[riga.id] ?? 0
            guard quantity > 0 else { continue }
            fiscali.append(
                try FiscalReceipt.Line(
                    description: riga.itemName,
                    quantity: quantity,
                    unitPrice: Money(cents: riga.unitPriceCents),
                    department: fiscalDepartment(forVat: riga.vatRate)
                )
            )
        }
        return fiscali
    }
}
