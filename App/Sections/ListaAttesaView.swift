import SwiftUI
import EMCoreDomain
import EMDesignSystem

/// La lista d'attesa: chi aspetta, da quanto, e che tavolo dargli.
struct ListaAttesaView: View {
    let model: ListaAttesaModel
    /// Chiamata quando un gruppo si è seduto; la sala apre la sua comanda.
    var seduto: (TavoloServito) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                if let avviso = model.avviso {
                    Section { EMNotice(EMNoticeState(.errore, avviso)) }
                }
                if !model.gruppi.isEmpty {
                    Section("In attesa") {
                        ForEach(model.gruppi) { riga($0) }
                    }
                }
                Section("Nuovo gruppo") {
                    TextField("Nome", text: $model.nome)
                        .textContentType(.name)
                    Stepper(value: $model.coperti, in: 1...99) {
                        LabeledContent("Coperti") {
                            Text(model.coperti, format: .number).monospacedDigit()
                        }
                    }
                    TextField("Telefono (facoltativo)", text: $model.telefono)
                        .keyboardType(.phonePad)
                    TextField("Nota (facoltativa)", text: $model.nota)
                    Button("Metti in lista", systemImage: "plus") {
                        Task { await model.aggiungi() }
                    }
                    .disabled(!model.puoAggiungere)
                }
            }
            .navigationTitle("Lista d'attesa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { dismiss() }
                }
            }
            .refreshable { await model.carica() }
            // I tavoli si liberano mentre la lista è aperta.
            .task {
                await model.carica()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(20))
                    await model.carica(inSilenzio: true)
                }
            }
        }
    }

    private func riga(_ gruppo: WaitlistEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(gruppo.name).font(.headline)
                Text("\(gruppo.covers) coperti").foregroundStyle(.secondary)
                Spacer()
                Text(gruppo.createdAt, style: .relative)
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            if let telefono = gruppo.phone {
                Text(telefono).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if let nota = gruppo.note {
                Text(nota).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                TimelineView(.everyMinute) { tempo in
                    Text(ListaAttesaModel.proposta(gruppo, ora: tempo.date))
                }
                Spacer()
                if gruppo.tableFree, let tavolo = gruppo.tableId, let nome = gruppo.tableName {
                    Button("Accomoda") { accomoda(gruppo, tavolo: tavolo, nome: nome) }
                        .buttonStyle(.borderedProminent)
                }
                Menu {
                    ForEach(model.alternative(per: gruppo)) { tavolo in
                        Button("Tavolo \(tavolo.name), \(tavolo.seats) posti") {
                            accomoda(gruppo, tavolo: tavolo.tableId, nome: tavolo.name)
                        }
                    }
                    Button("Ha rinunciato", systemImage: "xmark", role: .destructive) {
                        Task { await model.rinuncia(gruppo) }
                    }
                } label: {
                    Label("Altro", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                }
                .emTapTarget(.riga)
            }
            .disabled(model.inCorso)
        }
        .buttonStyle(.borderless)
    }

    private func accomoda(_ gruppo: WaitlistEntry, tavolo: UUID, nome: String) {
        Task {
            guard let servito = await model.accomoda(gruppo, tavolo: tavolo, nome: nome) else { return }
            seduto(servito)
        }
    }
}

#if DEBUG
#Preview("Lista d'attesa") {
    ListaAttesaView(model: ListaAttesaModel(
        data: PreviewServizioData(), floor: PreviewFloorAdminData(), staffID: nil))
}
#endif
