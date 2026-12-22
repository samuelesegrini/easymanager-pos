import SwiftUI
import EMCore
import EMCoreDomain
import EMCheckout
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney

/// I documenti emessi dal registratore telematico: oggi, ultima settimana,
/// ultimo mese — e com'è andato l'invio all'Agenzia delle Entrate.
///
/// Il badge rosso è la ragione per cui questa schermata esiste: una RT che non
/// trasmette è un problema di cui, senza un posto dove guardare, ci si accorge
/// settimane dopo.
struct DocumentiView: View {
    /// L'ampiezza dello sguardo: oggi per il servizio, la settimana per il
    /// controllo, il mese per il commercialista.
    let fiscalLedger: any FiscalDocumentData
    let checkout: CheckoutStores
    let devices: any HardwareAdminData
    let register: any RegisterData
    let regolarizzazione: any RegolarizzazioneData
    let primaNota: any PrimaNotaData
    let staff: Staff

    @State private var model: DocumentiModel

    init(
        fiscalLedger: any FiscalDocumentData,
        checkout: CheckoutStores,
        devices: any HardwareAdminData,
        register: any RegisterData,
        regolarizzazione: any RegolarizzazioneData,
        primaNota: any PrimaNotaData,
        staff: Staff
    ) {
        self.fiscalLedger = fiscalLedger
        self.checkout = checkout
        self.devices = devices
        self.register = register
        self.regolarizzazione = regolarizzazione
        self.primaNota = primaNota
        self.staff = staff
        _model = State(wrappedValue: DocumentiModel(
            fiscalLedger: fiscalLedger, devices: devices
        ))
    }

    var body: some View {
        List {
            if model.inErrore > 0 {
                Section {
                    EMNotice(EMNoticeState(.errore, String(
                        localized: "\(model.inErrore) documenti non trasmessi all'Agenzia delle Entrate")))
                }
            }
            Section {
                NavigationLink {
                    DaRegolarizzareView(data: regolarizzazione, checkout: checkout, devices: devices,
                                        primaNota: primaNota, staff: staff)
                } label: {
                    Label("Vendite da regolarizzare", systemImage: "exclamationmark.arrow.circlepath")
                }
            }
            Section {
                ForEach(model.documenti) { doc in
                    RigaDocumento(documento: doc)
                        .swipeActions {
                            // Solo da uno scontrino: un reso di un reso non
                            // esiste, e un preconto non è un documento fiscale.
                            if doc.kind == .scontrino {
                                NavigationLink(value: doc) {
                                    Label("Reso", systemImage: "arrow.uturn.left")
                                }
                            }
                        }
                }
            }
            if let avviso = model.avviso {
                Section { Text(avviso).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .overlay {
            if model.documenti.isEmpty && !model.caricamento {
                ContentUnavailableView("Nessun documento", systemImage: "doc.text",
                    description: Text("In questo periodo la cassa non ha emesso niente."))
            }
        }
        .navigationTitle("Documenti")
        .navigationDestination(for: EMCoreDomain.FiscalDocument.self) { doc in
            ResoView(checkout: checkout, devices: devices, register: register,
                     documento: doc, staffId: staff.id)
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Periodo", selection: $model.periodo) {
                    ForEach(DocumentiModel.Periodo.allCases) { Text($0.titolo).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            ToolbarItem(placement: .primaryAction) {
                // La chiusura sta qui perché è il posto dove poi si controlla
                // se l'invio dei corrispettivi è andato.
                NavigationLink {
                    ChiusuraGiornataView(devices: devices)
                } label: {
                    Label("Chiusura giornata", systemImage: "lock.doc")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Verifica invio", systemImage: "antenna.radiowaves.left.and.right") {
                    Task { await model.verificaInvio() }
                }
                .disabled(model.caricamento)
            }
        }
        .task(id: model.periodo) { await model.carica() }
    }
}

/// Una riga del registro: tipo e numero, giornata, esito di trasmissione, totale.
private struct RigaDocumento: View {
    let documento: EMCoreDomain.FiscalDocument

    var body: some View {
        HStack(spacing: 12) {
            EMStatusBadge(EMStatus(transmission: documento.transmissionStatus),
                          size: .compatto)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(documento.kind.etichetta) \(documento.docNumber ?? "—")")
                    .font(.headline)
                Text(documento.docDate, format: .dateTime.day().month().year())
                    .font(.caption).foregroundStyle(.secondary)
                if let dettaglio = documento.transmissionDetail,
                   documento.transmissionStatus == .errore {
                    Text(dettaglio).font(.caption).foregroundStyle(EMPalette.accento(.urgenza))
                }
            }
            Spacer()
            // Un reso è denaro che esce: si legge come tale.
            EMMoneyText(cents: documento.kind == .reso
                        ? -documento.totalCents : documento.totalCents)
        }
    }
}
