import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney

struct HardwareAdminView: View {
    let devices: any HardwareAdminData

    @State private var rows: [DeviceConfiguration]
    @State private var health: [String: HardwareStatus]
    @State private var message: String?
    @State private var busy = false
    @State private var nuovo = false

    init(devices: any HardwareAdminData, rows: [DeviceConfiguration] = [],
         health: [String: HardwareStatus] = [:], message: String? = nil) {
        self.devices = devices
        _rows = State(initialValue: rows)
        _health = State(initialValue: health)
        _message = State(initialValue: message)
    }

    var body: some View {
        List {
            Section("Dispositivi") {
                ForEach(rows) { row in
                    NavigationLink {
                        DispositivoEditorView(devices: devices, dispositivo: row)
                    } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.name).font(.headline)
                        Text("\(row.driver) · \(row.host)" + (row.department.map { " · \($0)" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary)
                        if let department = row.department, let state = health[department] {
                            switch state {
                            default:
                                // Un vocabolario solo: lo stato del dispositivo
                                // porta simbolo ed etichetta con se'.
                                let stato = EMStatus(device: state)
                                Label(stato.label, systemImage: stato.symbol)
                                    .font(.caption)
                                    .foregroundStyle(EMPalette.accento(stato.role))
                            }
                        }
                    }
                    }
                    .emTapTarget(.riga, allargaInLarghezza: true)
                }
            }
            Section {
                EMButton(busy ? "Attendere…" : "Verifica stato") {
                    Task { await refreshHealth() }
                }.disabled(busy)

                ForEach(rows.filter { $0.kind == "receipt_printer" }) { row in
                    if let department = row.department {
                        EMButton("Stampa di prova — \(row.name)") {
                            Task { await testPrint(department: department, name: row.name) }
                        }.disabled(busy)
                    }
                }
            }
            if rows.contains(where: { $0.kind == "fiscal_register" }) {
                Section {
                    NavigationLink {
                        DiagnosticaFiscaleView(devices: devices)
                    } label: {
                        Label("Diagnostica RT", systemImage: "stethoscope")
                    }
                } footer: {
                    Text("Cosa mandiamo alla RT e cosa risponde. Da guardare prima del go-live: quattro comandi fiscali vengono dal manuale e non sono mai stati provati su questo dispositivo.")
                }
            }
            if let message {
                Section { Text(message) }
            }
        }
        .navigationTitle("Hardware")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Aggiungi", systemImage: "plus") { nuovo = true }
            }
        }
        .sheet(isPresented: $nuovo) {
            NavigationStack { DispositivoEditorView(devices: devices, dispositivo: nil) }
        }
        // Al rientro dalla scheda l'elenco si rilegge: senza, un dispositivo
        // appena aggiunto non comparirebbe finche' non si riapre la sezione.
        .onChange(of: nuovo) { _, aperto in
            if !aperto { Task { await ricarica() } }
        }
        .onAppear { Metrics.report(.hardwareAdmin) }
        .onDisappear { Metrics.report(.home) }
        .task { await ricarica() }
    }

    /// Ricarica **tutti** i dispositivi, dismessi compresi: chi amministra deve
    /// poter rimettere in servizio una stampante messa da parte.
    ///
    /// Se la lettura fallisce si tiene la lista attuale: azzerarla a ogni errore
    /// di rete toglierebbe dallo schermo i dispositivi già noti.
    private func ricarica() async {
        if let configurations = try? await devices.all() {
            rows = configurations
        }
    }

    private func refreshHealth() async {
        busy = true; defer { busy = false }
        // Prima era `allHealth()`, che interrogava solo le stampanti e — per
        // via del dispatch statico di `checkHealth()` — rispondeva «ok» senza
        // mandare un pacchetto. Lo snapshot interroga *tutti* i dispositivi, in
        // parallelo, e riporta quello che hanno detto davvero.
        let snapshot = await HardwareComposer.buildRegistry(from: rows).diagnosticSnapshot()
        health = Dictionary(
            snapshot.entries.compactMap { entry in entry.key.map { ($0, entry.status) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func testPrint(department: String, name: String) async {
        busy = true; defer { busy = false }
        do {
            let registry = await HardwareComposer.buildRegistry(from: rows)
            // Attraverso l'hub, non prendendo il driver e usandolo: l'accessore
            // restituisce il driver *fuori* dalla corsia seriale, e una prova di
            // stampa lanciata mentre parte una comanda intreccerebbe le due.
            try await registry.print(PrintDocument(
                title: "PROVA DI STAMPA",
                subtitle: name,
                lines: [.init(text: "Se leggi questo, la stampante e' collegata.")]),
                department: department)
            message = "Stampa inviata a \(name)."
        } catch let error as HardwareIssue {
            message = error.displayMessage
        } catch {
            message = error.messaggioPerOperatore
        }
    }
}

#if DEBUG
// I moduli di preview puntano a un endpoint irraggiungibile: la `.task` fallisce in
// silenzio e non sovrascrive le righe iniettate qui.
#Preview("Dispositivi + salute") {
    NavigationStack {
        HardwareAdminView(
            devices: AppData.preview.hardware,
            rows: DeviceConfiguration.previewList,
            health: ["cucina": .ready, "bar": .unavailable(.notReachable(endpoint: "192.168.1.51"))])
    }
}

// Nessun dispositivo configurato: la lista resta vuota, non deve sembrare rotta.
#Preview("Nessun dispositivo") {
    NavigationStack {
        HardwareAdminView(devices: AppData.preview.hardware)
    }
}

#Preview("Esito stampa di prova") {
    NavigationStack {
        HardwareAdminView(
            devices: AppData.preview.hardware,
            rows: DeviceConfiguration.previewList,
            message: "Stampa inviata a Stampante Cucina.")
    }
}
#endif
