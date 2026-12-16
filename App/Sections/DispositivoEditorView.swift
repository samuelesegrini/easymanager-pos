import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem

/// La scheda di un dispositivo: che cos'è, dove sta in rete, che reparto serve.
///
/// Prima non c'era: `HardwareAdminView` mostrava i dispositivi, ne verificava la
/// raggiungibilità e ci stampava sopra, ma non ne aggiungeva. Una stampante
/// nuova, un cambio di IP dopo un riavvio del router, una RT tornata
/// dall'assistenza — tutto passava da una query SQL.
struct DispositivoEditorView: View {
    let devices: any HardwareAdminData
    /// `nil` per aggiungere un dispositivo nuovo.
    let dispositivo: DeviceConfiguration?

    @State private var model: DispositivoEditorModel
    @Environment(\.dismiss) private var dismiss

    init(devices: any HardwareAdminData, dispositivo: DeviceConfiguration?) {
        self.devices = devices
        self.dispositivo = dispositivo
        _model = State(wrappedValue: DispositivoEditorModel(
            devices: devices, dispositivo: dispositivo
        ))
    }

    var body: some View {
        Form {
            Section {
                TextField("Nome", text: $model.nome)
                Picker("Genere", selection: $model.genere) {
                    ForEach(DispositivoEditorModel.generi, id: \.self) { Text(etichetta($0)).tag($0) }
                }
                TextField("Driver", text: $model.driver)
                    .textInputAutocapitalization(.never)
            } header: {
                Text("Dispositivo")
            } footer: {
                Text("Il driver è il pacchetto che lo pilota: **epson_epos** per le stampanti, **epson_fiscal** o **rch_printf** per il registratore telematico.")
            }

            Section {
                TextField("Indirizzo", text: $model.host)
                    .textInputAutocapitalization(.never)
                    #if os(iOS)
                    .keyboardType(.URL)
                    #endif
            } header: {
                Text("Rete")
            } footer: {
                Text("L'IP sulla rete del locale, con la porta se non è quella di default: `192.168.1.50` o `192.168.1.50:8043`. Conviene fissarlo sul router, o dopo un riavvio cambia da sé.")
            }

            if model.vuoleReparto {
                Section {
                    TextField("Reparto", text: $model.reparto)
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Reparto")
                } footer: {
                    Text("Quale model.reparto stampa qui: `cucina`, `bar`, `pizzeria`. Deve essere scritto come sui piatti del menù, o le comande non arrivano.")
                }
            }

            if !model.nuovo {
                Section {
                    Toggle("In servizio", isOn: $model.attivo)
                } footer: {
                    Text("Un dispositivo dismesso resta a database — la diagnostica passata continua ad avere senso — ma l'app non lo carica più.")
                }
            }

            if let avviso = model.avviso {
                Section { EMNotice(avviso) }
            }

            Section {
                EMButton(model.inCorso ? "Attendere…" : "Salva") { Task { await model.salva() } }
                    .disabled(model.inCorso || !model.valido)
            }
        }
        .onChange(of: model.chiusa) { _, chiusa in if chiusa { dismiss() } }
        .navigationTitle(model.nuovo ? "Nuovo dispositivo" : (dispositivo?.name ?? ""))
    }

    private func etichetta(_ genere: String) -> String {
        switch genere {
        case "receipt_printer": String(localized: "Stampante di comanda")
        case "fiscal_register": String(localized: "Registratore fiscale")
        case "payment_terminal": String(localized: "POS")
        default: genere
        }
    }
}
