import SwiftUI
import EMCore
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
    /// Perché un listino non è salvabile.
    enum Problema: Equatable { case nomeMancante, fasciaIncompleta, giorniVuoti }

    /// Controlla un listino prima del salvataggio.
    ///
    /// `nonisolated` per necessità, non per gusto: `View` è `@MainActor` e un
    /// membro statico che ne eredita l'isolamento fa cadere il controllo
    /// dinamico dell'esecutore nei test, che non montano la view.
    /// - Parameter list: Il listino in lavorazione.
    /// - Returns: Il ``Problema`` trovato, o `nil` se il listino è valido.
    nonisolated static func validate(_ list: PriceList) -> Problema? {
        if list.name.trimmingCharacters(in: .whitespaces).isEmpty { return .nomeMancante }
        if (list.activeFrom == nil) != (list.activeTo == nil) { return .fasciaIncompleta }
        if let giorni = list.weekdays,
           giorni.isEmpty || giorni.contains(where: { !(1...7).contains($0) }) {
            return .giorniVuoti
        }
        return nil
    }

    /// Quando vale un listino, in una riga: `"delivery"`, `"12:00-15:00"`,
    /// `"lun mar"`, o `"sempre"` quando non ha nessun limite.
    nonisolated static func descrizione(_ l: PriceList) -> String {
        var pezzi: [String] = []
        if let canale = l.channel { pezzi.append(canale.rawValue) }
        if let da = l.activeFrom, let a = l.activeTo {
            pezzi.append("\(da.prefix(5))-\(a.prefix(5))")
        }
        if let giorni = l.weekdays, !giorni.isEmpty {
            let nomi = ["lun", "mar", "mer", "gio", "ven", "sab", "dom"]
            pezzi.append(giorni.sorted()
                .compactMap { (1...7).contains($0) ? nomi[$0 - 1] : nil }
                .joined(separator: " "))
        }
        if l.isDefault { pezzi.append(String(localized: "predefinito")) }
        return pezzi.isEmpty ? String(localized: "sempre") : pezzi.joined(separator: " · ")
    }

    let client: SupabaseClient

    @State private var listini: [PriceList] = []
    @State private var piatti: [MenuItem] = []
    @State private var avviso: String?
    @State private var caricamento = false

    var body: some View {
        List {
            Section {
                ForEach(listini) { listino in
                    NavigationLink(value: listino) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(listino.name).font(.headline)
                            Text(Self.descrizione(listino))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { indici in
                    let daTogliere = indici.map { listini[$0].id }
                    Task { await elimina(daTogliere) }
                }
            } footer: {
                Text("Il listino di un canale vince sempre; poi conta la fascia oraria, poi il predefinito. Un ordine congela il suo listino all'apertura.")
            }

            if let avviso {
                Section { EMNotice(EMNoticeState(.errore, avviso)) }
            }
        }
        .overlay {
            if listini.isEmpty && !caricamento {
                ContentUnavailableView(
                    "Nessun listino", systemImage: "eurosign.arrow.circlepath",
                    description: Text("Senza listini si vende ai prezzi di menù, ovunque e a ogni ora."))
            }
        }
        .navigationTitle("Listini")
        .navigationDestination(for: PriceList.self) { listino in
            PrezziListinoView(client: client, listino: listino, piatti: piatti)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Nuovo", systemImage: "plus") { Task { await crea() } }
            }
        }
        .task { await carica() }
    }

    private func carica() async {
        caricamento = true
        defer { caricamento = false }
        let menu = MenuRepository(client: client)
        listini = (try? await menu.priceLists()) ?? []
        piatti = (try? await menu.items()) ?? []
    }

    private func crea() async {
        await salva(PriceList(id: UUID(), name: String(localized: "Nuovo listino")))
    }

    private func salva(_ listino: PriceList) async {
        if let problema = Self.validate(listino) {
            avviso = messaggio(problema)
            return
        }
        do {
            _ = try await MenuRepository(client: client).savePriceList(listino)
            avviso = nil
            await carica()
        } catch {
            avviso = String(localized: "Salvataggio rifiutato: i listini li tocca solo la postazione admin.")
        }
    }

    private func elimina(_ ids: [UUID]) async {
        do {
            for id in ids {
                try await MenuRepository(client: client).deletePriceList(id: id)
            }
            avviso = nil
            await carica()
        } catch {
            // Un listino citato da un ordine non si cancella: quell'ordine non
            // saprebbe più dire con quali prezzi è nato.
            avviso = String(localized: "Questo listino è usato da ordini esistenti e non si può cancellare.")
            await carica()
        }
    }

    private func messaggio(_ p: Problema) -> String {
        switch p {
        case .nomeMancante:
            String(localized: "Il listino ha bisogno di un nome.")
        case .fasciaIncompleta:
            String(localized: "La fascia oraria vuole inizio e fine, o nessuno dei due.")
        case .giorniVuoti:
            String(localized: "I giorni vanno da 1 (lunedì) a 7 (domenica), e almeno uno va scelto.")
        }
    }
}

/// I prezzi dentro un listino: un piatto per riga, il prezzo di menù come
/// riferimento e un campo per l'override. Svuotare il campo toglie l'override e
/// il piatto torna al prezzo di menù.
struct PrezziListinoView: View {
    let client: SupabaseClient
    let listino: PriceList
    let piatti: [MenuItem]

    @State private var prezzi: [UUID: Int] = [:]
    @State private var digitato: [UUID: String] = [:]
    @State private var avviso: String?

    var body: some View {
        List {
            Section {
                ForEach(piatti) { piatto in
                    RigaPrezzoListino(
                        piatto: piatto,
                        testo: Binding(
                            get: {
                                digitato[piatto.id]
                                    ?? prezzi[piatto.id].map { Money(cents: $0).formatted() }
                                    ?? ""
                            },
                            set: { digitato[piatto.id] = $0 }),
                        onCommit: { await conferma(piatto) })
                }
            } footer: {
                Text("Vuoto = prezzo di menù. Il prezzo si applica agli ordini aperti da qui in avanti: quelli già seduti tengono il loro.")
            }
            if let avviso {
                Section { EMNotice(EMNoticeState(.errore, avviso)) }
            }
        }
        .navigationTitle(listino.name)
        .task {
            prezzi = (try? await MenuRepository(client: client)
                .priceOverrides(listId: listino.id)) ?? [:]
        }
    }

    /// Salva (o toglie) l'override di un piatto.
    ///
    /// Un campo svuotato toglie l'override; un testo che non è un importo valido
    /// non salva niente e lo dice — `Money(euroText:)` conosce i separatori
    /// della lingua e rifiuta il resto, perché un prezzo non si indovina.
    private func conferma(_ piatto: MenuItem) async {
        let repo = MenuRepository(client: client)
        let testo = (digitato[piatto.id] ?? "").trimmingCharacters(in: .whitespaces)
        do {
            if testo.isEmpty {
                try await repo.removeListPrice(listId: listino.id, itemId: piatto.id)
                prezzi[piatto.id] = nil
            } else if let importo = Money(euroText: testo) {
                try await repo.setListPrice(listId: listino.id, itemId: piatto.id,
                                            cents: importo.cents)
                prezzi[piatto.id] = importo.cents
            } else {
                avviso = String(localized: "«\(testo)» non è un importo: il prezzo non è stato salvato.")
                return
            }
            digitato[piatto.id] = nil
            avviso = nil
        } catch {
            avviso = String(localized: "Prezzo non salvato: i listini li tocca solo la postazione admin.")
        }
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
