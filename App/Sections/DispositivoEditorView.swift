import SwiftUI
import EMCore
import EMDesignSystem

/// La scheda di un dispositivo: che cos'è, dove sta in rete, che reparto serve.
///
/// Prima non c'era: `HardwareAdminView` mostrava i dispositivi, ne verificava la
/// raggiungibilità e ci stampava sopra, ma non ne aggiungeva. Una stampante
/// nuova, un cambio di IP dopo un riavvio del router, una RT tornata
/// dall'assistenza — tutto passava da una query SQL.
struct DispositivoEditorView: View {
    let client: SupabaseClient
    /// `nil` per aggiungere un dispositivo nuovo.
    let dispositivo: DeviceRow?

    @State private var nome: String
    @State private var genere: String
    @State private var driver: String
    @State private var host: String
    @State private var reparto: String
    @State private var attivo: Bool
    @State private var avviso: EMNoticeState?
    @State private var inCorso = false
    @Environment(\.dismiss) private var dismiss

    /// I generi che lo schema accetta (`devices.kind`, migrazione `00002`).
    private static let generi = ["receipt_printer", "fiscal_register", "payment_terminal"]

    private var repo: DeviceRepository { DeviceRepository(client: client) }
    private var nuovo: Bool { dispositivo == nil }

    /// Solo le stampanti di comanda hanno un reparto: è quello che indirizza la
    /// comanda alla macchina giusta. Una RT e un POS servono tutto il locale.
    private var vuoleReparto: Bool { genere == "receipt_printer" }

    init(client: SupabaseClient, dispositivo: DeviceRow?) {
        self.client = client
        self.dispositivo = dispositivo
        _nome = State(initialValue: dispositivo?.name ?? "")
        _genere = State(initialValue: dispositivo?.kind ?? "receipt_printer")
        _driver = State(initialValue: dispositivo?.driver ?? "epson_epos")
        _host = State(initialValue: dispositivo?.host ?? "")
        _reparto = State(initialValue: dispositivo?.department ?? "")
        _attivo = State(initialValue: dispositivo?.active ?? true)
    }

    var body: some View {
        Form {
            Section {
                TextField("Nome", text: $nome)
                Picker("Genere", selection: $genere) {
                    ForEach(Self.generi, id: \.self) { Text(etichetta($0)).tag($0) }
                }
                TextField("Driver", text: $driver)
                    .textInputAutocapitalization(.never)
            } header: {
                Text("Dispositivo")
            } footer: {
                Text("Il driver è il pacchetto che lo pilota: oggi l'unico è **epson_epos**.")
            }

            Section {
                TextField("Indirizzo", text: $host)
                    .textInputAutocapitalization(.never)
                    #if os(iOS)
                    .keyboardType(.URL)
                    #endif
            } header: {
                Text("Rete")
            } footer: {
                Text("L'IP sulla rete del locale, con la porta se non è quella di default: `192.168.1.50` o `192.168.1.50:8043`. Conviene fissarlo sul router, o dopo un riavvio cambia da sé.")
            }

            if vuoleReparto {
                Section {
                    TextField("Reparto", text: $reparto)
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Reparto")
                } footer: {
                    Text("Quale reparto stampa qui: `cucina`, `bar`, `pizzeria`. Deve essere scritto come sui piatti del menù, o le comande non arrivano.")
                }
            }

            if !nuovo {
                Section {
                    Toggle("In servizio", isOn: $attivo)
                } footer: {
                    Text("Un dispositivo dismesso resta a database — la diagnostica passata continua ad avere senso — ma l'app non lo carica più.")
                }
            }

            if let avviso {
                Section { EMNotice(avviso) }
            }

            Section {
                EMButton(inCorso ? "Attendere…" : "Salva") { Task { await salva() } }
                    .disabled(inCorso || !valido)
            }
        }
        .navigationTitle(nuovo ? "Nuovo dispositivo" : (dispositivo?.name ?? ""))
    }

    private var valido: Bool {
        !nome.trimmingCharacters(in: .whitespaces).isEmpty
            && !host.trimmingCharacters(in: .whitespaces).isEmpty
            && !driver.trimmingCharacters(in: .whitespaces).isEmpty
            && (!vuoleReparto || !reparto.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    private func etichetta(_ genere: String) -> String {
        switch genere {
        case "receipt_printer": String(localized: "Stampante di comanda")
        case "fiscal_register": String(localized: "Registratore fiscale")
        case "payment_terminal": String(localized: "POS")
        default: genere
        }
    }

    private func salva() async {
        inCorso = true; defer { inCorso = false }
        do {
            try await repo.save(DeviceRow(
                id: dispositivo?.id ?? UUID(),
                name: nome.trimmingCharacters(in: .whitespaces),
                kind: genere,
                driver: driver.trimmingCharacters(in: .whitespaces),
                host: host.trimmingCharacters(in: .whitespaces),
                department: vuoleReparto
                    ? reparto.trimmingCharacters(in: .whitespaces) : nil,
                active: attivo))
            dismiss()
        } catch {
            // L'indice unico su un solo registratore fiscale attivo è la difesa
            // che conta: due RT accese insieme spaccherebbero i corrispettivi su
            // due dispositivi. L'errore di Postgres è illeggibile, quindi si
            // dice cosa è successo.
            avviso = EMNoticeState(.errore, genere == "fiscal_register" && attivo
                ? String(localized: "C'è già un registratore fiscale in servizio. Mettine uno fuori servizio prima di accendere questo: due RT insieme spaccherebbero i corrispettivi su due dispositivi.")
                : error.localizedDescription)
        }
    }
}
