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

    @State private var cerca = false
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
                Picker("Modello", selection: $model.driver) {
                    ForEach(model.driverProposti, id: \.self) { Text(modello($0)).tag($0) }
                }
            } header: {
                Text("Dispositivo")
            } footer: {
                Text("I modelli «sperimentali» seguono documenti pubblici e non sono ancora stati provati su un apparecchio vero: fai una prova prima del servizio.")
            }

            Section {
                TextField("Indirizzo", text: $model.host)
                    .textInputAutocapitalization(.never)
                    #if os(iOS)
                    .keyboardType(.URL)
                    #endif
                if model.vuoleReparto {
                    Button("Cerca in rete", systemImage: "magnifyingglass") { cerca = true }
                }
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
                    Text("Quale reparto stampa qui: `cucina`, `bar`, `pizzeria`. Deve essere scritto come sui piatti del menù, o le comande non arrivano.")
                }
            }

            if model.vuoleReparto || model.puoAprireCassetto {
                Section {
                    if model.vuoleReparto {
                        Toggle("Stampa i preconti", isOn: $model.stampaPreconti)
                    }
                    if model.puoAprireCassetto {
                        Toggle("Apre il cassetto", isOn: $model.apreCassetto)
                    }
                } footer: {
                    if model.vuoleReparto {
                        Text("Una stampante che fa solo i preconti può restare senza reparto. Il cassetto dei contanti è collegato col cavetto a una stampante o al registratore.")
                    } else {
                        Text("Attivalo se il cassetto dei contanti è collegato col cavetto al registratore.")
                    }
                }
            }

            if model.ePOS {
                Section {
                    TextField("Codice terminale (TID)", text: $model.terminale)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                    TextField("Numero della cassa", text: $model.cassa)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                    Picker("Controllo LRC", selection: $model.lrc) {
                        Text("Standard").tag("std")
                        Text("Con STX").tag("stx")
                        Text("Senza ETX").tag("noext")
                        Text("Con STX, senza ETX").tag("stx_noext")
                    }
                } header: {
                    Text("Protocollo 17")
                } footer: {
                    Text("Il TID sono le otto cifre sullo scontrino del POS. Il collegamento alla cassa (ECR17, «integrazione cassa») va attivato sul terminale da chi lo fornisce. Se il POS non risponde mai, prova un altro controllo LRC.")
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
        .sheet(isPresented: $cerca) {
            NavigationStack {
                RicercaDispositiviView { trovato in
                    model.host = trovato.indirizzo
                    if model.nome.isEmpty { model.nome = trovato.nome }
                }
            }
        }
        .onChange(of: model.chiusa) { _, chiusa in if chiusa { dismiss() } }
        .navigationTitle(model.nuovo ? "Nuovo dispositivo" : (dispositivo?.name ?? ""))
    }

    private func modello(_ driver: String) -> String {
        switch driver {
        case "epson_epos": String(localized: "Epson TM (ePOS)")
        case "epson_fiscal": String(localized: "Epson RT")
        case "rch_printf": String(localized: "RCH (sperimentale)")
        case "ecr17": String(localized: "Protocollo 17 (sperimentale)")
        default: driver
        }
    }

    private func etichetta(_ genere: String) -> String {
        switch genere {
        case "receipt_printer": String(localized: "Stampante")
        case "fiscal_register": String(localized: "Registratore fiscale")
        case "payment_terminal": String(localized: "POS")
        default: genere
        }
    }
}
