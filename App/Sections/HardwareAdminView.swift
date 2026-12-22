import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney

struct HardwareAdminView: View {
    let devices: any HardwareAdminData
    let preconto: any PrecontoData

    @State private var model: HardwareAdminModel
    @State private var nuovo = false

    init(devices: any HardwareAdminData, preconto: any PrecontoData, rows: [DeviceConfiguration] = [],
         health: [String: HardwareStatus] = [:], message: String? = nil) {
        self.devices = devices
        self.preconto = preconto
        _model = State(wrappedValue: HardwareAdminModel(
            devices: devices, dispositivi: rows, stato: health, avviso: message
        ))
    }

    var body: some View {
        List {
            Section("Dispositivi") {
                ForEach(model.dispositivi) { row in
                    NavigationLink {
                        DispositivoEditorView(devices: devices, dispositivo: row)
                    } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.name).font(.headline)
                        Text("\(row.driver) · \(row.host)" + (row.department.map { " · \($0)" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary)
                        if let state = model.stato(di: row) {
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
                EMButton(model.inCorso ? "Attendere…" : "Verifica stato") {
                    Task { await model.verificaStato() }
                }.disabled(model.inCorso)

                ForEach(model.stampanti.filter(\.active)) { row in
                    if let department = HardwareAdminModel.destinazione(row) {
                        EMButton("Stampa di prova — \(row.name)") {
                            Task { await model.provaDiStampa(reparto: department, nome: row.name) }
                        }.disabled(model.inCorso)
                    }
                }
            }
            Section {
                NavigationLink {
                    ImpostazioniPrecontoView(data: preconto)
                } label: {
                    Label("Testi del preconto", systemImage: "text.below.photo")
                }
            } footer: {
                if !model.stampanti.contains(where: { $0.active && $0.printsBill }) {
                    Text("Nessuna stampante fa i preconti: aprine una e attiva «Stampa i preconti».")
                }
            }
            if model.haRegistratoreFiscale {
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
            if let message = model.avviso {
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
            if !aperto { Task { await model.ricarica() } }
        }
        .onAppear { Metrics.report(.hardwareAdmin) }
        .onDisappear { Metrics.report(.home) }
        .task { await model.ricarica() }
    }
}

#if DEBUG
// I moduli di preview puntano a un endpoint irraggiungibile: la `.task` fallisce in
// silenzio e non sovrascrive le righe iniettate qui.
#Preview("Dispositivi + salute") {
    NavigationStack {
        HardwareAdminView(
            devices: AppData.preview.hardware, preconto: AppData.preview.preconto,
            rows: DeviceConfiguration.previewList,
            health: ["cucina": .ready, "bar": .unavailable(.notReachable(endpoint: "192.168.1.51"))])
    }
}

// Nessun dispositivo configurato: la lista resta vuota, non deve sembrare rotta.
#Preview("Nessun dispositivo") {
    NavigationStack {
        HardwareAdminView(devices: AppData.preview.hardware, preconto: AppData.preview.preconto)
    }
}

#Preview("Esito stampa di prova") {
    NavigationStack {
        HardwareAdminView(
            devices: AppData.preview.hardware, preconto: AppData.preview.preconto,
            rows: DeviceConfiguration.previewList,
            message: "Stampa inviata a Stampante Cucina.")
    }
}
#endif
