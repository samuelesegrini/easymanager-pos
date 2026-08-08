import SwiftUI
import EMCore
import EMDesignSystem

/// Le regole punti del locale: quanto si spende per un punto, quanto vale un
/// punto in sconto.
///
/// La migrazione `00010` diceva già che «il titolare le cambia **senza una
/// release**», ma la scrittura non esisteva da nessuna parte: la promessa del
/// commento non era mantenuta, e per passare da un punto ogni euro a uno ogni
/// due serviva comunque qualcuno con l'accesso al database.
public struct RegolePuntiView: View {
    let client: SupabaseClient

    @State private var centesimiPerPunto = 100
    @State private var valorePunto = 5
    @State private var avviso: EMNoticeState?
    @State private var inCorso = false
    @State private var caricamento = false

    public init(client: SupabaseClient) { self.client = client }

    private var repo: LoyaltyRepository { LoyaltyRepository(client: client) }

    public var body: some View {
        Form {
            Section {
                Stepper(value: $centesimiPerPunto, in: 1...10000, step: 50) {
                    HStack {
                        Text("Un punto ogni", bundle: .module)
                        Spacer()
                        EMMoneyText(cents: centesimiPerPunto)
                    }
                }
            } header: {
                Text("Come si maturano", bundle: .module)
            } footer: {
                Text("Quanto deve spendere il cliente per guadagnare un punto.", bundle: .module)
            }

            Section {
                Stepper(value: $valorePunto, in: 1...1000, step: 1) {
                    HStack {
                        Text("Un punto vale", bundle: .module)
                        Spacer()
                        EMMoneyText(cents: valorePunto)
                    }
                }
            } header: {
                Text("Quanto valgono", bundle: .module)
            } footer: {
                Text("Quanto sconto fa un punto quando il cliente lo riscatta.", bundle: .module)
            }

            Section {
                LabeledContent {
                    Text(ritorno, format: .percent.precision(.fractionLength(1)))
                        .monospacedDigit()
                } label: {
                    Text("Ritorno per il cliente", bundle: .module)
                }
            } footer: {
                // Il numero che conta davvero e che nessuna delle due manopole
                // mostra da sola: quanto della spesa torna indietro in sconti.
                Text("Quanta parte di quello che spende gli torna indietro. È il costo del programma fedeltà, e non si legge da nessuna delle due righe qui sopra.", bundle: .module)
            }

            if let avviso { Section { EMNotice(avviso) } }

            Section {
                EMButton(inCorso ? String(localized: "Attendere…", bundle: .module)
                                 : String(localized: "Salva", bundle: .module)) {
                    Task { await salva() }
                }
                .disabled(inCorso || caricamento)
            }
        }
        .navigationTitle(Text("Regole punti", bundle: .module))
        .task { await carica() }
    }

    /// Quanto della spesa torna al cliente in sconti.
    private var ritorno: Double {
        centesimiPerPunto > 0 ? Double(valorePunto) / Double(centesimiPerPunto) : 0
    }

    private func carica() async {
        caricamento = true; defer { caricamento = false }
        if let regole = try? await repo.settings() {
            centesimiPerPunto = regole.centsPerPoint
            valorePunto = regole.pointValueCents
        }
    }

    private func salva() async {
        inCorso = true; defer { inCorso = false }
        do {
            try await repo.saveSettings(centsPerPoint: centesimiPerPunto,
                                        pointValueCents: valorePunto)
            avviso = EMNoticeState(.conferma,
                                   String(localized: "Regole salvate", bundle: .module))
        } catch {
            avviso = EMNoticeState(.errore, error.localizedDescription)
        }
    }
}
