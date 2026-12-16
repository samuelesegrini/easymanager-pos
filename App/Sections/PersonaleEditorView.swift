import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem

/// La scheda di una persona: nome, permessi, PIN, e se è ancora in forza.
///
/// Prima questa schermata non esisteva e `PersonaleView` lo diceva da sé —
/// «sola lettura: qui si vede chi è in forza, non si modifica». Il risultato
/// era che **assumere un cameriere richiedeva una query SQL**, e licenziarlo —
/// cioè togliergli il PIN con cui entra in cassa — pure.
struct PersonaleEditorView: View {
    let workforce: any WorkforceAdminData
    /// `nil` per assumere qualcuno di nuovo.
    let persona: Staff?

    @State private var model: PersonaleEditorModel
    @Environment(\.dismiss) private var dismiss

    /// I permessi che il locale può assegnare.
    ///
    /// Dalla migrazione `00036` il server li applica tutti tranne `cameriere`
    /// e `cuoco`, che descrivono il mestiere. Lo dice il footer, perché un
    /// permesso che sembra proteggere e non protegge è peggio di nessun permesso.
    static let assegnabili = [
        "titolare", "cassiere", "sconto", "annulla_conto", "reso", "prezzo_libero",
        "cameriere", "cuoco",
    ]


    init(workforce: any WorkforceAdminData, persona: Staff?) {
        self.workforce = workforce
        self.persona = persona
        _model = State(wrappedValue: PersonaleEditorModel(
            workforce: workforce, persona: persona
        ))
    }

    var body: some View {
        Form {
            Section {
                TextField("Nome", text: $model.nome)
                if !model.nuova {
                    Toggle("In forza", isOn: $model.attivo)
                }
            } header: {
                Text("Persona")
            } footer: {
                if !model.nuova {
                    Text("Chi non è più in forza resta a database — le comande e gli incassi lo citano — ma sparisce dalle scelte e il suo PIN non apre più niente.")
                }
            }

            Section {
                ForEach(Self.assegnabili, id: \.self) { permesso in
                    Toggle(Self.etichetta(permesso), isOn: Binding(
                        get: { model.permessi.contains(permesso) },
                        set: { acceso in
                            if acceso { model.permessi.insert(permesso) }
                            else { model.permessi.remove(permesso) }
                        }
                    ))
                }
            } header: {
                Text("Permessi")
            } footer: {
                Text("**Titolare** può tutto. **Cassiere** incassa, registra mance e riscatta punti; **sconto**, **annulla conto** e **reso** sbloccano quelle tre azioni; **prezzo libero** autorizza la deroga al listino. Cameriere e cuoco descrivono il mestiere e non sbloccano niente. Ogni azione sensibile finisce nel registro con il nome di chi l'ha fatta.")
            }

            Section {
                SecureField("PIN (almeno 4 cifre)", text: $model.pin)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                SecureField("Ripeti il PIN", text: $model.pinDiConferma)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
            } header: {
                Text(model.nuova ? "PIN" : "Cambia PIN")
            } footer: {
                Text(model.nuova
                     ? "Serve per entrare in turno."
                     : "Lascialo vuoto per non cambiarlo.")
            }

            if let avviso = model.avviso {
                Section { EMNotice(avviso) }
            }

            Section {
                EMButton(model.inCorso ? "Attendere…" : (model.nuova ? "Assumi" : "Salva")) {
                    Task { await model.salva() }
                }
                .disabled(model.inCorso || !model.valido)
            }
        }
        .navigationTitle(model.titolo)
        .onChange(of: model.chiusa) { _, chiusa in if chiusa { dismiss() } }
    }

    static func etichetta(_ permesso: String) -> String {
        switch permesso {
        case "prezzo_libero": String(localized: "Prezzo libero")
        case "annulla_conto": String(localized: "Annulla conto")
        default: permesso.capitalized
        }
    }
}
