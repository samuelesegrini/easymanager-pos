import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney

/// I listini del locale: si creano, si datano (fascia oraria, giorni, canale) e
/// si riempiono di prezzi.
///
/// Vive nella sezione Menù del ruolo admin, accanto al coperto delle sale:
/// scrive su `price_lists` e `price_list_items`, che hanno la policy
/// `admin_write_*`. Da un'altra postazione il server risponde `42501` e il
/// salvataggio si ferma con un avviso, senza chiudere la scheda.
///
/// Quale listino valga in un dato momento non si decide qui: è
/// `resolve_price_list` sul database. Questa schermata configura i dati su cui
/// quella regola lavora.
struct ListiniView: View {
    let menu: any MenuAdminData

    @State private var model: ListiniModel

    init(menu: any MenuAdminData) {
        self.menu = menu
        _model = State(wrappedValue: ListiniModel(menu: menu))
    }

    var body: some View {
        List {
            Section {
                ForEach(model.listini) { listino in
                    NavigationLink(value: listino) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(listino.name).font(.headline)
                            Text(ListiniModel.descrizione(listino))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { indici in
                    let daTogliere = indici.map { model.listini[$0].id }
                    Task { await model.elimina(daTogliere) }
                }
            } footer: {
                Text("Il listino di un canale vince sempre; poi conta la fascia oraria, poi il predefinito. Un ordine congela il suo listino all'apertura.")
            }

            if let avviso = model.avviso {
                Section { EMNotice(EMNoticeState(.errore, avviso)) }
            }
        }
        .overlay {
            if model.listini.isEmpty && !model.caricamento {
                ContentUnavailableView(
                    "Nessun listino", systemImage: "eurosign.arrow.circlepath",
                    description: Text("Senza listini si vende ai prezzi di menù, ovunque e a ogni ora."))
            }
        }
        .navigationTitle("Listini")
        .navigationDestination(for: PriceList.self) { listino in
            PrezziListinoView(menu: menu, listino: listino, piatti: model.piatti)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Nuovo", systemImage: "plus") { Task { await model.crea() } }
            }
        }
        .task { await model.carica() }
    }
}

/// I prezzi dentro un listino: un piatto per riga, il prezzo di menù come
/// riferimento e un campo per l'override. Svuotare il campo toglie l'override e
/// il piatto torna al prezzo di menù.
struct PrezziListinoView: View {
    let menu: any MenuAdminData
    let listino: PriceList
    let piatti: [MenuItem]

    @State private var model: PrezziListinoModel

    init(menu: any MenuAdminData, listino: PriceList, piatti: [MenuItem]) {
        self.menu = menu
        self.listino = listino
        self.piatti = piatti
        _model = State(wrappedValue: PrezziListinoModel(menu: menu, listinoID: listino.id))
    }

    var body: some View {
        List {
            Section {
                ForEach(piatti) { piatto in
                    RigaPrezzoListino(
                        piatto: piatto,
                        testo: Binding(
                            get: { model.testo(perPiatto: piatto.id) },
                            set: { model.digitato[piatto.id] = $0 }),
                        onCommit: { await model.conferma(piattoID: piatto.id) })
                }
            } footer: {
                Text("Vuoto = prezzo di menù. Il prezzo si applica agli ordini aperti da qui in avanti: quelli già seduti tengono il loro.")
            }
            if let avviso = model.avviso {
                Section { EMNotice(EMNoticeState(.errore, avviso)) }
            }
        }
        .navigationTitle(listino.name)
        .task { await model.carica() }
    }
}

/// Una riga di prezzo: nome del piatto, prezzo di menù, campo dell'override.
private struct RigaPrezzoListino: View {
    let piatto: MenuItem
    @Binding var testo: String
    let onCommit: () async -> Void

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                EMMoneyText(cents: piatto.priceCents)
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                TextField("—", text: $testo)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
                    .monospacedDigit()
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                // Il tastierino decimale di iOS non ha il tasto Invio, quindi
                // `onSubmit` non scatterebbe mai: senza questo bottone il campo
                // sembrerebbe funzionare senza salvare niente. Stessa scelta
                // della riga del coperto in CopertoSaleView.
                Button {
                    Task { await onCommit() }
                } label: {
                    Label(String(localized: "Salva"), systemImage: "checkmark.circle.fill")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
            }
        } label: {
            Text(piatto.name)
        }
    }
}
