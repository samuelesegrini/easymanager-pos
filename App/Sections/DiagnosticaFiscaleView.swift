import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMEpsonEPOS
import EMHardwareKit
import EMFiscalIT
import EMMoney

/// La diagnostica del registratore telematico: cosa gli mandiamo e cosa risponde.
///
/// Esiste per una ragione precisa. Quattro pezzi del dialetto Fiscal ePOS-Print
/// — la domanda sull'esito di trasmissione all'AdE, il reso, il richiamo del
/// documento nel saldo di un sospeso, e il codice pagamento dei buoni pasto —
/// sono stati scritti **dal manuale, non provati su una FP vera**. Vanno
/// confermati sulla RT del locale prima del go-live.
///
/// Senza questa schermata quella conferma vorrebbe dire: andare sul posto,
/// scoprire che la RT risponde altro, tornare, correggere il Swift, ricompilare,
/// ridistribuire, tornare. Qui invece si legge la risposta grezza sul posto, e
/// la correzione è un commit solo.
///
/// **Cosa esegue e cosa no.** Solo la domanda sull'esito di trasmissione parte
/// davvero: è di sola lettura. Le altre tre *emetterebbero documenti fiscali
/// veri* — un reso finto è un reso, con tutto quello che comporta — quindi qui
/// si mostra soltanto l'XML che verrebbe inviato, da confrontare col manuale.
/// Provarle per davvero è una decisione del titolare, e si fa con una
/// transazione vera.
struct DiagnosticaFiscaleView: View {
    let devices: any HardwareAdminData

    @State private var rows: [DeviceConfiguration] = []
    @State private var esito: FiscalOutcome?
    @State private var errore: String?
    @State private var inCorso = false

    /// Un esempio con una riga sola: serve a mostrare la forma dell'XML, non a
    /// battere niente.
    private var esempio: FiscalReceipt.Line {
        // I valori sono letterali e dentro la scala di qualunque RT: se questa
        // riga non si costruisse sarebbe un bug qui, non un caso da gestire.
        try! FiscalReceipt.Line(description: "Esempio", quantity: 1,
                                unitPrice: Money(cents: 1000), department: 2)
    }

    var body: some View {
        List {
            Section {
                EMButton(inCorso ? "Attendere…" : "Chiedi l'esito alla RT") {
                    Task { await interroga() }
                }.disabled(inCorso || registratore == nil)
                if registratore == nil {
                    EMNotice(EMNoticeState(.avviso, String(
                        localized: "Nessun registratore fiscale fra i dispositivi")))
                }
            } header: {
                Text("1 · Esito trasmissione all'Agenzia delle Entrate")
            } footer: {
                Text("È l'unica prova che parte davvero: chiede e basta, non emette niente.")
            }

            if let esito {
                Section("Risposta della RT") {
                    LabeledContent("Esito letto") {
                        let stato = EMStatus(fiscal: esito.transmission)
                        Label(stato.label, systemImage: stato.symbol)
                            .foregroundStyle(EMPalette.accento(stato.role))
                    }
                    if let dettaglio = esito.transmissionDetail {
                        LabeledContent("Dettaglio") { Text(dettaglio) }
                    }
                    if esito.transmission == .sconosciuto {
                        EMNotice(EMNoticeState(.avviso, String(localized: "«Sconosciuto» qui vuol dire che la RT non ha risposto con gli elementi che ci aspettiamo. Leggi il grezzo qui sotto e correggi FiscalXML.transmissionQuery() e EpsonFiscalDevice.transmission(from:).")))
                    }
                    if let grezzo = esito.rawResponse {
                        XMLBlock(titolo: "Risposta grezza", xml: grezzo)
                    }
                }
            }
            if let errore {
                Section { EMNotice(EMNoticeState(.errore, errore)) }
            }

            Section {
                XMLBlock(titolo: "Domanda sull'esito di trasmissione",
                         xml: FiscalXML.transmissionQuery())
                XMLBlock(titolo: "Reso di una riga",
                         xml: FiscalXML.refund(FiscalRefund(
                            lines: [esempio], originalDocumentNumber: "0042",
                            originalDate: Date())))
                XMLBlock(titolo: "Saldo di un sospeso (richiama il documento)",
                         xml: FiscalXML.receipt(FiscalReceipt(
                            lines: [esempio],
                            payments: [.init(method: .contanti, amount: Money(cents: 1000))],
                            reference: .init(documentNumber: "0042", date: Date()))))
                XMLBlock(titolo: "Incasso in buoni pasto",
                         xml: FiscalXML.receipt(FiscalReceipt(
                            lines: [esempio],
                            payments: [.init(method: .buonoPasto, amount: Money(cents: 1000))])))
            } header: {
                Text("2 · XML da confrontare col manuale")
            } footer: {
                Text("Questi NON vengono inviati: emetterebbero documenti fiscali veri. Confrontali con il manuale della RT del locale; se un comando non corrisponde, il punto da correggere è scritto nel titolo del blocco.")
            }
        }
        .navigationTitle("Diagnostica RT")
        .task {
            if let configurations = try? await devices.active() {
                rows = configurations
            }
        }
    }

    private var registratore: DeviceConfiguration? {
        rows.first { $0.kind == "fiscal_register" }
    }

    private func interroga() async {
        inCorso = true; defer { inCorso = false }
        errore = nil
        let registry = await HardwareComposer.buildRegistry(from: rows)
        guard let rt = try? await registry.fiscal() else {
            errore = String(localized: "Nessun registratore fiscale configurato in Hardware.")
            return
        }
        do { esito = try await rt.transmissionReport() }
        catch let e as HardwareIssue { errore = e.displayMessage }
        catch { errore = String(describing: error) }
    }
}

/// Un blocco di XML monospaziato e selezionabile: chi diagnostica deve poterlo
/// copiare e incollare in una segnalazione.
private struct XMLBlock: View {
    let titolo: String
    let xml: String

    var body: some View {
        DisclosureGroup(titolo) {
            Text(xml)
                .font(.caption2.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
