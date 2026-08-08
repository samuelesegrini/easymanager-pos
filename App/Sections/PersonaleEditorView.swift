import SwiftUI
import EMCore
import EMDesignSystem

/// La scheda di una persona: nome, permessi, PIN, e se è ancora in forza.
///
/// Prima questa schermata non esisteva e `PersonaleView` lo diceva da sé —
/// «sola lettura: qui si vede chi è in forza, non si modifica». Il risultato
/// era che **assumere un cameriere richiedeva una query SQL**, e licenziarlo —
/// cioè togliergli il PIN con cui entra in cassa — pure.
struct PersonaleEditorView: View {
    let client: SupabaseClient
    /// `nil` per assumere qualcuno di nuovo.
    let persona: Staff?

    @State private var nome: String
    @State private var permessi: Set<String>
    @State private var attivo: Bool
    @State private var pin = ""
    @State private var pinDiConferma = ""
    @State private var avviso: EMNoticeState?
    @State private var inCorso = false
    @Environment(\.dismiss) private var dismiss

    /// I permessi che il locale può assegnare.
    ///
    /// Uno solo è applicato dal server oggi (`prezzo_libero`, che autorizza la
    /// deroga al listino): gli altri descrivono il mestiere e basta. È scritto
    /// nel footer della sezione invece che nascosto, perché un permesso che
    /// sembra proteggere e non protegge è peggio di nessun permesso.
    private static let assegnabili = [
        "titolare", "cassiere", "cameriere", "cuoco", "prezzo_libero",
    ]

    private var repo: StaffRepository { StaffRepository(client: client) }
    private var nuova: Bool { persona == nil }

    init(client: SupabaseClient, persona: Staff?) {
        self.client = client
        self.persona = persona
        _nome = State(initialValue: persona?.name ?? "")
        _permessi = State(initialValue: Set(persona?.permissions ?? []))
        _attivo = State(initialValue: persona?.active ?? true)
    }

    var body: some View {
        Form {
            Section {
                TextField("Nome", text: $nome)
                if !nuova {
                    Toggle("In forza", isOn: $attivo)
                }
            } header: {
                Text("Persona")
            } footer: {
                if !nuova {
                    Text("Chi non è più in forza resta a database — le comande e gli incassi lo citano — ma sparisce dalle scelte e il suo PIN non apre più niente.")
                }
            }

            Section {
                ForEach(Self.assegnabili, id: \.self) { permesso in
                    Toggle(etichetta(permesso), isOn: Binding(
                        get: { permessi.contains(permesso) },
                        set: { acceso in
                            if acceso { permessi.insert(permesso) }
                            else { permessi.remove(permesso) }
                        }
                    ))
                }
            } header: {
                Text("Permessi")
            } footer: {
                Text("Oggi il server applica solo **prezzo libero**, che autorizza la deroga al listino. Gli altri descrivono il mestiere e non impediscono niente.")
            }

            Section {
                SecureField("PIN (almeno 4 cifre)", text: $pin)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                SecureField("Ripeti il PIN", text: $pinDiConferma)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
            } header: {
                Text(nuova ? "PIN" : "Cambia PIN")
            } footer: {
                Text(nuova
                     ? "Serve per entrare in turno."
                     : "Lascialo vuoto per non cambiarlo.")
            }

            if let avviso {
                Section { EMNotice(avviso) }
            }

            Section {
                EMButton(inCorso ? "Attendere…" : (nuova ? "Assumi" : "Salva")) {
                    Task { await salva() }
                }
                .disabled(inCorso || !valido)
            }
        }
        .navigationTitle(nuova ? "Nuova persona" : (persona?.name ?? ""))
    }

    private var valido: Bool {
        guard !nome.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if nuova { return pinValido }
        return pin.isEmpty || pinValido
    }

    /// Le stesse due regole del server (`00029`), qui solo per disabilitare il
    /// pulsante invece di far arrivare l'errore dopo il viaggio.
    private var pinValido: Bool {
        pin.count >= 4 && pin.allSatisfy(\.isNumber) && pin == pinDiConferma
    }

    private func etichetta(_ permesso: String) -> String {
        permesso == "prezzo_libero"
            ? String(localized: "Prezzo libero")
            : permesso.capitalized
    }

    private func salva() async {
        inCorso = true; defer { inCorso = false }
        do {
            if let persona {
                try await repo.updateStaff(id: persona.id,
                                           name: nome.trimmingCharacters(in: .whitespaces),
                                           permissions: Array(permessi).sorted(),
                                           active: attivo)
                if !pin.isEmpty { try await repo.setPin(staffId: persona.id, pin: pin) }
            } else {
                try await repo.createStaff(name: nome.trimmingCharacters(in: .whitespaces),
                                           pin: pin,
                                           permissions: Array(permessi).sorted())
            }
            dismiss()
        } catch {
            avviso = EMNoticeState(.errore, error.localizedDescription)
        }
    }
}
