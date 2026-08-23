import SwiftUI
import EMCore
import EMDesignSystem

/// La ricetta di un piatto: quali prodotti consuma e quanto.
///
/// È il volante che mancava. Il motore c'è dal Piano 6 — `recipe_items` e il
/// trigger `apply_recipe_scarico`, che alla comanda scarica il magazzino da sé —
/// ma nessuna schermata scriveva quella tabella, quindi in un'installazione vera
/// lo scarico automatico **non si accendeva mai**. Il magazzino funzionava solo
/// se qualcuno registrava a mano ogni consumo, cioè come un quaderno con lo
/// scanner.
///
/// Sta nella scheda del piatto perché è lì che l'admin è già quando pensa a quel
/// piatto, e perché la ricetta è del piatto, non del magazzino.
struct RicettaView: View {
    let recipes: any RecipeData
    let item: MenuItem

    @State private var righe: [RecipeItem] = []
    @State private var prodotti: [ProductStock] = []
    @State private var costi: [ProductCost] = []
    @State private var costoPiatto: DishCost?
    @State private var avviso: EMNoticeState?
    @State private var aggiungendo = false
    @State private var caricamento = false


    var body: some View {
        List {
            if let costoPiatto {
                Section("Costo") { RigaCostoPiatto(costo: costoPiatto) }
            }

            Section {
                ForEach(righe) { riga in
                    RigaIngrediente(riga: riga,
                                    prodotto: prodotti.first { $0.id == riga.productId },
                                    costo: costi.first { $0.productId == riga.productId })
                }
                .onDelete { indici in
                    Task { await elimina(indici) }
                }
                Button("Aggiungi ingrediente", systemImage: "plus") { aggiungendo = true }
                    .emTapTarget(.riga, allargaInLarghezza: true)
            } header: {
                Text("Ingredienti")
            } footer: {
                Text("Le quantità sono per **una** unità del piatto. Quando la comanda parte, il magazzino si scarica da sé.")
            }
        }
        .overlay {
            if righe.isEmpty && !caricamento {
                ContentUnavailableView(
                    "Nessuna ricetta",
                    systemImage: "list.bullet.clipboard",
                    description: Text("Finché il piatto non ha una ricetta, venderlo non muove il magazzino."))
            }
        }
        .emNotice($avviso)
        .navigationTitle(item.name)
        .toolbar { RefreshButton(isLoading: caricamento) { Task { await carica() } } }
        .sheet(isPresented: $aggiungendo) {
            AggiungiIngredienteSheet(
                prodotti: prodotti.filter { p in !righe.contains { $0.productId == p.id } }
            ) { productId, quantity in
                Task { await salva(productId: productId, quantity: quantity) }
            }
        }
        .task { await carica() }
    }

    private func carica() async {
        caricamento = true; defer { caricamento = false }
        do {
            // Una lettura sola: righe, prodotti, costi e costo del piatto
            // devono raccontare la stessa ricetta, non quattro istanti diversi.
            let scheda = try await recipes.sheet(menuItemID: item.id)
            righe = scheda.items
            prodotti = scheda.products
            costi = scheda.costs
            costoPiatto = scheda.dishCost
            avviso = nil
        } catch {
            avviso = EMNoticeState(.errore, error.localizedDescription)
        }
    }

    private func salva(productId: UUID, quantity: Double) async {
        do {
            try await recipes.saveItem(menuItemID: item.id, productID: productId,
                                       quantity: quantity)
            await carica()
        } catch {
            avviso = EMNoticeState(.errore, error.localizedDescription)
        }
    }

    private func elimina(_ indici: IndexSet) async {
        do {
            for indice in indici { try await recipes.deleteItem(id: righe[indice].id) }
            await carica()
        } catch {
            avviso = EMNoticeState(.errore, error.localizedDescription)
        }
    }
}

/// Il costo del piatto, e **quanto se ne sa**.
///
/// Se manca il prezzo di un ingrediente lo dice invece di arrotondarlo via: una
/// percentuale calcolata su dati parziali è peggio di nessuna percentuale,
/// perché sui food cost si prendono decisioni.
private struct RigaCostoPiatto: View {
    let costo: DishCost

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("Ingredienti") {
                if let cents = costo.costoCents {
                    EMMoneyText(cents: cents)
                } else {
                    Text("—").foregroundStyle(.secondary)
                }
            }
            LabeledContent("Prezzo di vendita") {
                EMMoneyText(cents: costo.priceCents)
            }
            if let incidenza = costo.incidenzaPercentuale {
                LabeledContent("Incidenza") {
                    Text(incidenza / 100, format: .percent.precision(.fractionLength(1)))
                        .monospacedDigit()
                }
            } else {
                let mancanti = costo.ingredienti - costo.ingredientiConPrezzo
                EMNotice(EMNoticeState(.avviso, String(
                    localized: "\(mancanti) ingredienti su \(costo.ingredienti) non hanno un prezzo: il costo qui sopra è un minimo, non il food cost.")))
            }
        }
    }
}

private struct RigaIngrediente: View {
    let riga: RecipeItem
    let prodotto: ProductStock?
    let costo: ProductCost?

    var body: some View {
        LabeledContent {
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(riga.quantity.formatted()) \(prodotto?.unit ?? "")")
                    .monospacedDigit()
                if let unitario = costo?.costoUnitarioCents {
                    EMMoneyText(cents: Int((Double(unitario) * riga.quantity).rounded()))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("senza prezzo")
                        .font(.caption2)
                        .foregroundStyle(EMPalette.accento(.attesa))
                }
            }
        } label: {
            Text(prodotto?.name ?? String(localized: "Prodotto rimosso"))
        }
    }
}

/// Sceglie il prodotto e quanto ne serve per una unità di piatto.
private struct AggiungiIngredienteSheet: View {
    let prodotti: [ProductStock]
    let onSave: (UUID, Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selezionato: UUID?
    @State private var quantita = 0.1

    var body: some View {
        NavigationStack {
            Form {
                Section("Prodotto") {
                    Picker("Prodotto", selection: $selezionato) {
                        Text("Scegli…").tag(UUID?.none)
                        ForEach(prodotti) { p in
                            Text(p.name).tag(UUID?.some(p.id))
                        }
                    }
                }
                if let unita = prodotti.first(where: { $0.id == selezionato })?.unit {
                    Section {
                        Stepper("\(quantita.formatted()) \(unita)",
                                value: $quantita, in: 0.001...999, step: 0.1)
                    } footer: {
                        Text("Quanto serve per **una** unità del piatto.")
                    }
                }
            }
            .navigationTitle("Ingrediente")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Aggiungi") {
                        if let selezionato { onSave(selezionato, quantita) }
                        dismiss()
                    }
                    .disabled(selezionato == nil)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla", role: .cancel) { dismiss() }
                }
            }
        }
    }
}
