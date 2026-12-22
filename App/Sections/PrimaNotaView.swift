import SwiftUI
import EMCoreDomain
import EMDesignSystem

/// La cassa del giorno: il fondo, quello che entra e quello che esce, la conta.
struct PrimaNotaView: View {
    @State private var model: PrimaNotaModel
    @State private var fondo = ""
    @State private var movimento: CashMovement.Kind?
    @State private var quadratura = false

    init(data: any PrimaNotaData, workforce: any WorkforceAdminData, devices: any HardwareAdminData) {
        _model = State(wrappedValue: PrimaNotaModel(data: data, workforce: workforce, devices: devices))
    }

    var body: some View {
        List {
            if let avviso = model.avviso { Section { EMNotice(avviso) } }
            if let sessione = model.sessione, let totali = model.totali {
                aperta(sessione, totali)
            } else if model.caricata {
                chiusa
            }
            if !model.chiuse.isEmpty {
                Section("Quadrature") {
                    ForEach(model.chiuse) { sessione in
                        RigaQuadratura(sessione: sessione, contataDa: model.nome(sessione.closedBy))
                    }
                }
            }
        }
        .navigationTitle("Prima nota")
        .toolbar {
            RefreshButton(isLoading: model.inCorso) { Task { await model.carica() } }
            if model.haCassetto {
                ToolbarItem(placement: .primaryAction) {
                    Button("Apri il cassetto", systemImage: "tray.and.arrow.up") {
                        Task { await model.apriCassetto() }
                    }
                    .disabled(model.inCorso)
                }
            }
        }
        .sheet(item: $movimento) { tipo in
            NavigationStack { MovimentoView(tipo: tipo, model: model) }
        }
        .sheet(isPresented: $quadratura) {
            NavigationStack { QuadraturaView(model: model) }
        }
        .task { await model.carica() }
    }

    private var chiusa: some View {
        Section {
            TextField("Fondo cassa", text: $fondo).emImporto()
            EMButton("Apri la cassa") {
                guard let cents = PrimaNotaModel.cents(fondo) else { return }
                Task { if await model.apri(fondoCents: cents) { fondo = "" } }
            }
            .disabled(model.inCorso || PrimaNotaModel.cents(fondo) == nil)
        } header: {
            Text("La cassa è chiusa")
        } footer: {
            Text("Conta il contante che lasci nel cassetto per i resti. Si può incassare anche a cassa chiusa, ma quegli incassi non entrano in nessuna quadratura.")
        }
    }

    @ViewBuilder
    private func aperta(_ sessione: CashSession, _ totali: CashSessionTotals) -> some View {
        Section {
            riga("Fondo", totali.floatCents)
            riga("Incassi in contanti", totali.cashCents)
            if totali.cashRefundsCents > 0 { riga("Rimborsi in contanti", -totali.cashRefundsCents) }
            if totali.depositsCents > 0 { riga("Versamenti", totali.depositsCents) }
            if totali.withdrawalsCents > 0 { riga("Prelievi", -totali.withdrawalsCents) }
            LabeledContent("Dovrebbero esserci") {
                EMMoneyText(cents: totali.expectedCashCents, stile: .totale)
            }
        } header: {
            Text("Nel cassetto")
        } footer: {
            if let nome = model.nome(sessione.openedBy) {
                Text("Aperta alle \(sessione.openedAt, format: .dateTime.hour().minute()) da \(nome).")
            } else {
                Text("Aperta alle \(sessione.openedAt, format: .dateTime.hour().minute()).")
            }
        }
        Section {
            riga("Sul POS", totali.expectedPosCents)
            riga("Sugli scontrini", totali.expectedFiscalCents)
            if totali.emergencyCents > 0 { riga("Da regolarizzare", totali.emergencyCents) }
        } header: {
            Text("Il resto")
        } footer: {
            if totali.emergencyCents > 0 {
                Text("Le vendite da regolarizzare non sono nella chiusura Z: è normale che la Z dica meno del venduto.")
            }
        }
        if totali.pendingCardPayments > 0 {
            Section {
                EMNotice(EMNoticeState(.avviso, String(localized: "Pagamenti con carta da verificare: \(totali.pendingCardPayments). Finché restano aperti la cassa non si chiude.")))
            }
        }
        Section {
            Button("Versamento", systemImage: "plus.circle") { movimento = .versamento }
            Button("Prelievo", systemImage: "minus.circle") { movimento = .prelievo }
            Button("Conta e chiudi la cassa", systemImage: "checkmark.seal") { quadratura = true }
                .disabled(totali.pendingCardPayments > 0)
        }
        .disabled(model.inCorso)
        if !model.movimenti.isEmpty {
            Section("Movimenti") {
                ForEach(model.movimenti) { mossa in
                    LabeledContent {
                        EMMoneyText(cents: mossa.kind == .prelievo ? -mossa.amountCents : mossa.amountCents)
                    } label: {
                        Text(mossa.reason)
                        Text("\(mossa.createdAt, format: .dateTime.hour().minute()) · \(model.nome(mossa.staffId) ?? "—")")
                    }
                }
            }
        }
    }

    private func riga(_ titolo: LocalizedStringKey, _ cents: Int) -> some View {
        LabeledContent(titolo) { EMMoneyText(cents: cents) }
    }
}

extension View {
    /// Un campo che riceve un importo: tastiera con la virgola, dove c'è.
    func emImporto() -> some View {
        #if os(iOS)
        keyboardType(.decimalPad)
        #else
        self
        #endif
    }
}

/// Una quadratura già firmata: quanto mancava o avanzava, e chi ha contato.
private struct RigaQuadratura: View {
    let sessione: CashSession
    let contataDa: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(sessione.openedAt, format: .dateTime.weekday().day().month()).font(.headline)
                Spacer()
                if let zeta = sessione.zNumber {
                    Text("Z \(zeta)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Differenza(titolo: "Contante", cents: sessione.cashDifferenceCents)
            Differenza(titolo: "POS", cents: sessione.posDifferenceCents)
            Differenza(titolo: "Chiusura Z", cents: sessione.fiscalDifferenceCents)
            if let nota = sessione.note { Text(nota).font(.footnote) }
            if let chiusa = sessione.closedAt {
                Group {
                    if let contataDa {
                        Text("Contata da \(contataDa) alle \(chiusa, format: .dateTime.hour().minute())")
                    } else {
                        Text("Contata alle \(chiusa, format: .dateTime.hour().minute())")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Contato meno atteso, detto a parole: un numero rosso da solo non dice in che
/// verso.
private struct Differenza: View {
    let titolo: LocalizedStringKey
    /// `nil` se non si è contato.
    let cents: Int?

    var body: some View {
        LabeledContent(titolo) {
            if let cents {
                if cents == 0 {
                    Text("Torna")
                } else {
                    HStack(spacing: 4) {
                        Text(cents < 0 ? "Mancano" : "Avanzano")
                        EMMoneyText(cents: abs(cents))
                    }
                    .foregroundStyle(EMPalette.accento(.urgenza))
                }
            } else {
                Text("Non contato").foregroundStyle(.secondary)
            }
        }
    }
}

private struct MovimentoView: View {
    let tipo: CashMovement.Kind
    let model: PrimaNotaModel
    @State private var importo = ""
    @State private var motivo = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                TextField("Importo", text: $importo).emImporto()
                TextField("Motivo", text: $motivo)
            } footer: {
                Text(tipo == .versamento
                     ? "Denaro messo nel cassetto che non è una vendita: altri spiccioli, un anticipo reso."
                     : "Denaro tolto dal cassetto: il fornitore pagato in contanti, l'incasso portato in banca.")
            }
            if let avviso = model.avviso, avviso.kind == .errore { Section { EMNotice(avviso) } }
        }
        .navigationTitle(tipo == .versamento ? "Versamento" : "Prelievo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Registra") {
                    guard let cents = PrimaNotaModel.cents(importo) else { return }
                    Task { if await model.registra(tipo, cents: cents, motivo: motivo) { dismiss() } }
                }
                .disabled(model.inCorso || (PrimaNotaModel.cents(importo) ?? 0) == 0
                          || motivo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}

/// La conta di fine serata: contante, totale del POS, chiusura Z.
private struct QuadraturaView: View {
    let model: PrimaNotaModel
    @State private var contante = ""
    @State private var pos = ""
    @State private var fiscale = ""
    @State private var numeroZ = ""
    @State private var nota = ""
    @State private var conferma = false
    @Environment(\.dismiss) private var dismiss

    /// Un campo facoltativo lasciato vuoto va bene; uno scritto male no.
    private func valido(_ testo: String) -> Bool {
        testo.isEmpty || PrimaNotaModel.cents(testo) != nil
    }

    private var completo: Bool {
        PrimaNotaModel.cents(contante) != nil && valido(pos) && valido(fiscale)
    }

    var body: some View {
        Form {
            campo("Contante contato", $contante, atteso: model.totali?.expectedCashCents,
                  nota: "Tutto quello che c'è nel cassetto, fondo compreso.")
            campo("Totale del POS", $pos, atteso: model.totali?.expectedPosCents,
                  nota: "Dalla chiusura contabile del terminale. Vuoto se non lo controlli.")
            campo("Totale della chiusura Z", $fiscale, atteso: model.totali?.expectedFiscalCents,
                  nota: "Il totale giornaliero stampato dal registratore, meno i resi.")
            Section {
                TextField("Numero della chiusura Z", text: $numeroZ)
                TextField("Nota", text: $nota, axis: .vertical)
            }
            if let avviso = model.avviso, avviso.kind == .errore { Section { EMNotice(avviso) } }
        }
        .navigationTitle("Quadratura")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Chiudi la cassa") { conferma = true }
                    .disabled(model.inCorso || !completo)
            }
        }
        .confirmationDialog("Chiudere la cassa con questi numeri?", isPresented: $conferma,
                            titleVisibility: .visible) {
            Button("Chiudi la cassa") { Task { await chiudi() } }
        } message: {
            Text("La quadratura resta salvata così, con il nome di chi ha contato, e non si modifica.")
        }
    }

    private func campo(_ titolo: LocalizedStringKey, _ testo: Binding<String>, atteso: Int?,
                       nota: LocalizedStringKey) -> some View {
        Section {
            TextField(titolo, text: testo).emImporto()
            if let atteso {
                LabeledContent("Atteso") { EMMoneyText(cents: atteso) }
                if let contato = PrimaNotaModel.cents(testo.wrappedValue) {
                    Differenza(titolo: "Differenza", cents: contato - atteso)
                }
            }
        } header: {
            Text(titolo)
        } footer: {
            Text(nota)
        }
    }

    private func chiudi() async {
        guard let contati = PrimaNotaModel.cents(contante) else { return }
        let conteggio = CashCount(
            cashCents: contati,
            posCents: PrimaNotaModel.cents(pos),
            fiscalCents: PrimaNotaModel.cents(fiscale),
            zNumber: numeroZ.isEmpty ? nil : numeroZ,
            note: nota.isEmpty ? nil : nota
        )
        if await model.chiudi(conteggio) { dismiss() }
    }
}

#if DEBUG
#Preview("Prima nota — aperta") {
    NavigationStack {
        PrimaNotaView(data: PreviewPrimaNotaData(), workforce: PreviewWorkforceAdminData(),
                      devices: PreviewHardwareAdminData())
    }
}

#Preview("Prima nota — chiusa") {
    NavigationStack {
        PrimaNotaView(data: PreviewPrimaNotaData(aperta: nil), workforce: PreviewWorkforceAdminData(),
                      devices: PreviewHardwareAdminData())
    }
}
#endif
