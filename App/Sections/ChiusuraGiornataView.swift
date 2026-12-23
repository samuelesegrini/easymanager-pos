import SwiftUI
import EMCoreDomain
import EMDesignSystem
import EMFiscalIT
import EMHardwareKit

/// La fine della giornata fiscale: il rapporto X per il cambio turno e la
/// chiusura giornaliera, che è un obbligo di legge.
///
/// La chiusura non si annulla: per questo passa da una conferma che dice cosa
/// succede, e non da un tocco solo.
struct ChiusuraGiornataView: View {
    @State private var model: ChiusuraGiornataModel
    @State private var confermaChiusura = false
    @State private var confermaPannello = false

    init(devices: any HardwareAdminData, documenti: any FiscalDocumentData) {
        _model = State(wrappedValue: ChiusuraGiornataModel(devices: devices, documenti: documenti))
    }

    var body: some View {
        List {
            if model.caricato && model.capacita.isEmpty && model.errore == nil {
                Section {
                    EMNotice(EMNoticeState(.avviso, String(
                        localized: "Nessun registratore fiscale configurato in Hardware.")))
                }
            }

            Section {
                EMButton(model.inCorso == .rapportoX ? "Stampa in corso…" : "Stampa il rapporto X") {
                    Task { await model.rapportoX() }
                }
                .disabled(model.inCorso != nil || !model.puoStampareX)
            } header: {
                Text("Rapporto X")
            } footer: {
                if model.caricato && model.puoChiudere && !model.puoStampareX {
                    Text("Il driver di questo registratore non sa stampare il rapporto X: si fa dal pannello della RT.")
                } else {
                    Text("La lettura dei totali a metà giornata, per il cambio turno. Non chiude niente.")
                }
            }

            Section {
                EMButton(model.inCorso == .chiusura ? "Chiusura in corso…" : "Chiudi la giornata",
                         role: .destructive) {
                    confermaChiusura = true
                }
                .disabled(model.inCorso != nil || !model.puoChiudere)
                if let ultima = model.ultimaChiusura {
                    LabeledContent("Chiusa alle") {
                        Text(ultima, format: .dateTime.hour().minute())
                    }
                }
            } header: {
                Text("Chiusura giornaliera (Z)")
            } footer: {
                Text("Chiude la giornata sulla RT e avvia l'invio dei corrispettivi all'Agenzia delle Entrate. Dopo la chiusura non si battono più scontrini su questa giornata.")
            }

            if model.annotazioneInSospeso || !model.capacita.isEmpty {
                Section {
                    EMButton(model.annotazioneInSospeso ? "Annota la chiusura" : "Ho già chiuso dalla RT") {
                        if model.annotazioneInSospeso {
                            Task { await model.annotaChiusura() }
                        } else {
                            confermaPannello = true
                        }
                    }
                    .disabled(model.inCorso != nil)
                } footer: {
                    Text("Se la giornata è stata chiusa dal pannello del registratore, o il rapporto Z è uscito e l'app ha dato errore. Non manda niente alla RT: serve a «Verifica invio» per sapere quali documenti sono partiti.")
                }
            }

            if let messaggio = model.messaggio {
                Section { EMNotice(EMNoticeState(.conferma, messaggio)) }
            }
            if let errore = model.errore {
                Section { EMNotice(EMNoticeState(.errore, errore)) }
            }
        }
        .navigationTitle("Chiusura giornata")
        .confirmationDialog("Chiudere la giornata fiscale?",
                            isPresented: $confermaChiusura,
                            titleVisibility: .visible) {
            Button("Chiudi la giornata", role: .destructive) {
                Task { await model.chiusura() }
            }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("La RT stampa il rapporto Z e trasmette i corrispettivi. Non si annulla.")
        }
        .confirmationDialog("Il rapporto Z è uscito dalla RT?",
                            isPresented: $confermaPannello,
                            titleVisibility: .visible) {
            Button("Sì, annota la chiusura") {
                Task { await model.annotaChiusura() }
            }
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("I documenti battuti fino a questo momento risulteranno chiusi.")
        }
        .emFeedback(.confermato, trigger: model.messaggio)
        .emFeedback(.errore, trigger: model.errore)
        .task { await model.carica() }
    }
}
