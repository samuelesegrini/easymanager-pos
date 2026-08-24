import SwiftUI
import EMCore
import EMCoreDomain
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
    let item: MenuItem

    @State private var model: RicettaModel
    @State private var aggiungendo = false

    init(recipes: any RecipeData, item: MenuItem) {
        self.item = item
        _model = State(initialValue: RicettaModel(data: recipes, menuItemID: item.id))
    }


    var body: some View {
        List {
            if let costoPiatto = model.costoPiatto {
                Section("Costo") { RigaCostoPiatto(costo: costoPiatto) }
            }

            Section {
                ForEach(model.righe) { riga in
                    RigaIngrediente(riga: riga,
                                    prodotto: model.prodotto(perRiga: riga),
                                    costo: model.costo(perProdotto: riga.productId))
                }
                .onDelete { indici in
                    Task { await model.elimina(indici) }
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
            if model.righe.isEmpty && !model.caricamento {
                ContentUnavailableView(
                    "Nessuna ricetta",
                    systemImage: "list.bullet.clipboard",
                    description: Text("Finché il piatto non ha una ricetta, venderlo non muove il magazzino."))
            }
        }
        .emNotice($model.avviso)
        .navigationTitle(item.name)
        .toolbar { RefreshButton(isLoading: model.caricamento) { Task { await model.carica() } } }
        .sheet(isPresented: $aggiungendo) {
            AggiungiIngredienteSheet(prodotti: model.prodottiDisponibili) { productId, quantity in
                Task { await model.salva(productID: productId, quantity: quantity) }
            }
        }
        .task { await model.carica() }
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
