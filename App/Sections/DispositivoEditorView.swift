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
                NavigationLink {
                    SceltaModelloView(genere: model.genere, scelto: model.modello?.id) { model.scegli($0) }
                } label: {
                    LabeledContent("Modello", value: model.modello?.titolo ?? model.driver)
                }
            } header: {
                Text("Dispositivo")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if let nota = model.modello?.nota { Text(nota) }
                    if model.sperimentale {
                        Text("Modello sperimentale: il collegamento segue documenti pubblici e non è ancora stato provato su un apparecchio vero. Fai una prova prima del servizio.")
                    }
                }
            }

            if model.vuoleIndirizzo { collegamento }
            if model.vuoleLettore { lettore }

            if model.vuoleCarta {
                Section {
                    Stepper("Caratteri per riga: \(model.colonne)", value: $model.colonne, in: 24...64)
                    Toggle("Senza accenti", isOn: $model.senzaAccenti)
                } header: {
                    Text("Carta")
                } footer: {
                    Text("Se le righe vanno a capo a metà, abbassa i caratteri: 48 o 42 su carta da 80 mm, 32 su carta da 58. Se al posto degli accenti escono simboli strani, accendi «Senza accenti».")
                }
            }

            if model.vuoleMatricola {
                Section {
                    TextField("Matricola", text: $model.matricola)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                } footer: {
                    Text("Gli undici caratteri stampati in fondo a ogni scontrino. È l'accesso alla RT: senza, molte rifiutano tutto e i resi non si fanno.")
                }
            }

            if model.vuoleCodiceCarta {
                Section {
                    LabeledContent("Codice della carta") {
                        TextField("5", text: $model.codiceCarta)
                            .multilineTextAlignment(.trailing)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                    }
                } footer: {
                    Text("Il numero con cui questa RT registra il pagamento elettronico: lo dice il tecnico. Senza, gli scontrini pagati con carta si rifiutano invece di uscire come contanti.")
                }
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

            if model.protocollo17 {
                Section {
                    LabeledContent("Codice terminale (TID)") {
                        TextField("12345678", text: $model.terminale)
                            .multilineTextAlignment(.trailing)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                    }
                    LabeledContent("Numero della cassa") {
                        TextField("1", text: $model.cassa)
                            .multilineTextAlignment(.trailing)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                    }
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
                RicercaDispositiviView(bluetooth: model.bluetooth) { trovato in
                    model.host = trovato.indirizzo
                    if model.nome.isEmpty { model.nome = trovato.nome }
                }
            }
        }
        .alert("Accendere una RT mai provata?", isPresented: $model.chiedeConferma) {
            Button("Accendi") { Task { await model.salva(confermata: true) } }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("Questo modello non è ancora stato provato su un apparecchio vero. Prima del servizio batti uno scontrino da pochi centesimi e una chiusura, e controlla la carta e il totale trasmesso.")
        }
        .toolbar {
            if model.nuovo {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
            }
        }
        .onChange(of: model.chiusa) { _, chiusa in if chiusa { dismiss() } }
        .navigationTitle(model.nuovo ? "Nuovo dispositivo" : (dispositivo?.name ?? ""))
    }

    private var collegamento: some View {
        Section {
            TextField(model.bluetooth ? "Nome Bluetooth" : "Indirizzo", text: $model.host)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                #if os(iOS)
                .keyboardType(model.bluetooth ? .default : .URL)
                #endif
            if model.vuoleReparto {
                Button(model.bluetooth ? "Cerca in Bluetooth" : "Cerca in rete", systemImage: "magnifyingglass") {
                    cerca = true
                }
            }
        } header: {
            Text(model.bluetooth ? "Bluetooth" : "Rete")
        } footer: {
            if model.bluetooth {
                Text("Il nome con cui la stampante si annuncia, uguale per tutti gli iPad. Se ne hai due dello stesso modello, cambia il nome a una: l'app non le distinguerebbe.")
            } else {
                Text("L'IP sulla rete del locale, con la porta se non è quella di default: `192.168.1.50` o `192.168.1.50:8043`. Conviene fissarlo sul router, o dopo un riavvio cambia da sé.")
            }
        }
    }

    private var lettore: some View {
        Section {
            if !model.lettori.isEmpty {
                Picker("Lettore", selection: $model.host) {
                    Text("Scegli").tag("")
                    if !model.host.isEmpty, !model.lettori.contains(where: { $0.id == model.host }) {
                        Text("Lettore non trovato").tag(model.host)
                    }
                    ForEach(model.lettori) { Text($0.name).tag($0.id) }
                }
            } else if !model.host.isEmpty {
                LabeledContent("Lettore", value: String(localized: "Già scelto"))
            }
            Button("Cerca i lettori", systemImage: "magnifyingglass") { Task { await model.cercaLettori() } }
                .disabled(model.inCorso)
            if model.driver == "sumup" {
                TextField("Codice sul Solo", text: $model.codiceLettore)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                if !model.codiceLettore.isEmpty {
                    Button("Abbina il lettore", systemImage: "link") { Task { await model.abbinaLettore() } }
                        .disabled(model.inCorso)
                }
            }
        } header: {
            Text("Lettore")
        } footer: {
            if model.driver == "sumup" {
                Text("Un Solo nuovo si abbina una volta: sul lettore apri Connessioni ▸ API ▸ Connetti e scrivi qui il codice che mostra.")
            }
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
