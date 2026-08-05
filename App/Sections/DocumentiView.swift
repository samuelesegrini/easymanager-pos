import SwiftUI
import EMCore
import EMHardwareKit

/// I documenti emessi dal registratore telematico: oggi, ultima settimana,
/// ultimo mese — e com'è andato l'invio all'Agenzia delle Entrate.
///
/// Il badge rosso è la ragione per cui questa schermata esiste: una RT che non
/// trasmette è un problema di cui, senza un posto dove guardare, ci si accorge
/// settimane dopo.
struct DocumentiView: View {
    /// L'ampiezza dello sguardo: oggi per il servizio, la settimana per il
    /// controllo, il mese per il commercialista.
    enum Periodo: String, CaseIterable, Identifiable {
        case oggi, settimana, mese
        var id: Self { self }
        var titolo: String {
            switch self {
            case .oggi: String(localized: "Oggi")
            case .settimana: String(localized: "Settimana")
            case .mese: String(localized: "Mese")
            }
        }
    }

    /// L'intervallo di giornate fiscali coperto da un periodo.
    ///
    /// `nonisolated` e con l'istante passato da fuori: così è una funzione pura,
    /// provabile senza montare la view e senza dipendere da che ora è.
    /// - Parameters:
    ///   - periodo: Quanto indietro guardare.
    ///   - now: L'istante di riferimento.
    /// - Returns: La prima e l'ultima giornata da includere.
    nonisolated static func intervallo(_ periodo: Periodo, from now: Date) -> (Date, Date) {
        let cal = Calendar.current
        let fine = cal.startOfDay(for: now)
        let giorniIndietro: Int = switch periodo {
        case .oggi: 0
        case .settimana: 6
        case .mese: 29
        }
        return (cal.date(byAdding: .day, value: -giorniIndietro, to: fine) ?? fine, fine)
    }

    /// Il simbolo di un esito. Tre simboli diversi di proposito: «non lo so» non
    /// deve somigliare a «è andata bene».
    nonisolated static func simbolo(_ stato: TransmissionStatus) -> String {
        switch stato {
        case .ok: "checkmark.circle.fill"
        case .errore: "exclamationmark.triangle.fill"
        case .sconosciuto: "questionmark.circle"
        }
    }

    nonisolated static func colore(_ stato: TransmissionStatus) -> Color {
        switch stato {
        case .ok: .green
        case .errore: .red
        case .sconosciuto: .secondary
        }
    }

    let client: SupabaseClient
    let staff: Staff

    @State private var periodo: Periodo = .oggi
    @State private var documenti: [FiscalDocument] = []
    @State private var loading = false
    @State private var avviso: String?

    private var inErrore: Int {
        documenti.filter { $0.transmissionStatus == .errore }.count
    }

    var body: some View {
        List {
            if inErrore > 0 {
                Section {
                    Label("\(inErrore) documenti non trasmessi all'Agenzia delle Entrate",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
            Section {
                ForEach(documenti) { doc in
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
            if let avviso {
                Section { Text(avviso).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .overlay {
            if documenti.isEmpty && !loading {
                ContentUnavailableView("Nessun documento", systemImage: "doc.text",
                    description: Text("In questo periodo la cassa non ha emesso niente."))
            }
        }
        .navigationTitle("Documenti")
        .navigationDestination(for: FiscalDocument.self) { doc in
            ResoView(client: client, documento: doc, staffId: staff.id)
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Periodo", selection: $periodo) {
                    ForEach(Periodo.allCases) { Text($0.titolo).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Verifica invio", systemImage: "antenna.radiowaves.left.and.right") {
                    Task { await verificaInvio() }
                }
                .disabled(loading)
            }
        }
        .task(id: periodo) { await carica() }
    }

    private func carica() async {
        loading = true; defer { loading = false }
        let (da, a) = Self.intervallo(periodo, from: Date())
        documenti = (try? await CheckoutRepository(client: client)
            .fiscalDocuments(from: da, to: a)) ?? []
    }

    /// Chiede alla RT com'è andato l'ultimo invio e lo timbra sui documenti di
    /// oggi.
    ///
    /// La trasmissione dei corrispettivi è per giornata, non per scontrino:
    /// l'esito che la RT riporta vale per la giornata in corso, ed è per questo
    /// che si timbra un giorno intero e non un documento solo.
    private func verificaInvio() async {
        loading = true; defer { loading = false }
        guard let rows = try? await DeviceRepository(client: client).devices() else {
            avviso = String(localized: "Dispositivi non raggiungibili.")
            return
        }
        let registry = await HardwareComposer.buildRegistry(from: rows)
        guard let rt = try? await registry.fiscalRegister() else {
            avviso = String(localized: "Nessun registratore fiscale configurato in Hardware.")
            return
        }
        do {
            let esito = try await rt.transmissionReport()
            let stato = TransmissionStatus(rawValue: esito.transmission.rawValue) ?? .sconosciuto
            let quanti = try await CheckoutRepository(client: client).setTransmissionStatus(
                date: Date(), status: stato, detail: esito.transmissionDetail,
                raw: esito.rawResponse)
            avviso = stato == .sconosciuto
                ? String(localized: "La RT non ha riportato un esito interpretabile: \(quanti) documenti restano da verificare.")
                : String(localized: "\(quanti) documenti verificati.")
            await carica()
        } catch let e as HardwareError {
            avviso = e.displayMessage
        } catch {
            avviso = String(describing: error)
        }
    }
}

/// Una riga del registro: tipo e numero, giornata, esito di trasmissione, totale.
private struct RigaDocumento: View {
    let documento: FiscalDocument

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: DocumentiView.simbolo(documento.transmissionStatus))
                .foregroundStyle(DocumentiView.colore(documento.transmissionStatus))
                .accessibilityLabel(Text(documento.transmissionStatus.rawValue))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(documento.kind.rawValue.capitalized) \(documento.docNumber ?? "—")")
                    .font(.headline)
                Text(documento.docDate, format: .dateTime.day().month().year())
                    .font(.caption).foregroundStyle(.secondary)
                if let dettaglio = documento.transmissionDetail,
                   documento.transmissionStatus == .errore {
                    Text(dettaglio).font(.caption).foregroundStyle(.red)
                }
            }
            Spacer()
            // Un reso è denaro che esce: si legge come tale.
            Text("\(documento.kind == .reso ? "−" : "")€ \(Money(cents: documento.totalCents).formatted())")
                .monospacedDigit()
                .foregroundStyle(documento.kind == .reso ? .red : .primary)
        }
    }
}
