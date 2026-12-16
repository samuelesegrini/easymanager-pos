import SwiftUI
import EMCoreDomain
import EMDesignSystem

/// La pianta di una sala: i tavoli disegnati dove stanno, da trascinare.
///
/// La pianta si scala per stare nello schermo: un iPad mini e un iPad Pro
/// vedono la stessa sala, e le posizioni salvate restano nelle unità di
/// `tables.pos_x/pos_y`, non in punti dello schermo.
struct MappaSalaView: View {
    @State private var model: MappaSalaModel
    /// Il tavolo che il dito sta portando, e di quanto l'ha già spostato.
    @State private var trascinato: UUID?
    @State private var spostamento: CGSize = .zero
    @Environment(\.dismiss) private var dismiss

    /// Il lato di un tavolo sulla pianta, nelle unità salvate.
    private static let lato = 80.0

    init(tables: any FloorAdminData, sala: Room, tavoli: [TableStatus]) {
        _model = State(wrappedValue: MappaSalaModel(tables: tables, sala: sala, tavoli: tavoli))
    }

    var body: some View {
        GeometryReader { geo in
            let estensione = model.estensione
            let scala = min(geo.size.width / (estensione.x + Self.lato),
                            geo.size.height / (estensione.y + Self.lato), 1.5)
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    griglia(scala: scala, estensione: estensione)
                    ForEach(model.tavoli) { tavolo in
                        tessera(tavolo, scala: scala)
                    }
                }
                .frame(width: (estensione.x + Self.lato) * scala,
                       height: (estensione.y + Self.lato) * scala,
                       alignment: .topLeading)
                .padding()
            }
        }
        .overlay {
            if model.tavoli.isEmpty {
                ContentUnavailableView("Nessun tavolo", systemImage: "square.dashed",
                    description: Text("Aggiungi i tavoli dalla lista della sala, poi tornali a sistemare qui."))
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let avviso = model.avviso {
                EMNotice(avviso).padding()
            }
        }
        .navigationTitle(model.sala.name)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Annulla spostamenti") { model.annulla() }
                    .disabled(!model.haModifiche || model.inCorso)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(model.inCorso ? "Salvataggio…" : "Salva") {
                    Task { await model.salva() }
                }
                .disabled(!model.haModifiche || model.inCorso)
            }
        }
        .interactiveDismissDisabled(model.haModifiche)
    }

    private func tessera(_ tavolo: TableStatus, scala: Double) -> some View {
        let punto = model.posizione(tavolo)
        let inMano = trascinato == tavolo.tableId
        let lato = Self.lato * scala
        return ZStack {
            forma(tavolo.shape)
                // Un tavolo spostato e non ancora salvato si distingue da
                // quelli fermi: è il promemoria di premere «Salva».
                .fill(EMPalette.fondo(model.modificati.contains(tavolo.tableId) ? .corso : .quiete))
            forma(tavolo.shape)
                .stroke(inMano ? AnyShapeStyle(EMPalette.accento(.corso)) : AnyShapeStyle(Color.secondary),
                        lineWidth: inMano ? 3 : 1)
            VStack(spacing: 2) {
                Text(tavolo.name).font(.headline)
                Text("\(tavolo.seats) posti").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(width: tavolo.shape == "rect" ? lato * 1.5 : lato, height: lato)
        .offset(x: punto.x * scala + (inMano ? spostamento.width : 0),
                y: punto.y * scala + (inMano ? spostamento.height : 0))
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { valore in
                    trascinato = tavolo.tableId
                    spostamento = valore.translation
                }
                .onEnded { valore in
                    model.sposta(tavolo, a: .init(
                        x: punto.x + valore.translation.width / scala,
                        y: punto.y + valore.translation.height / scala))
                    trascinato = nil
                    spostamento = .zero
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Tavolo \(tavolo.name), \(tavolo.seats) posti")
        .accessibilityValue("sinistra \(Int(punto.x)), alto \(Int(punto.y))")
        .accessibilityAdjustableAction { direzione in
            // Con VoiceOver il trascinamento non c'è: si sposta di un passo
            // in orizzontale, che basta a riordinare una fila.
            let passo = direzione == .increment ? MappaSalaModel.passo : -MappaSalaModel.passo
            model.sposta(tavolo, a: .init(x: punto.x + passo, y: punto.y))
        }
    }

    private func forma(_ shape: String) -> AnyShape {
        switch shape {
        case "round": AnyShape(Circle())
        default: AnyShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    /// La griglia a cui i tavoli si agganciano, una linea ogni cinque passi.
    private func griglia(scala: Double, estensione: MappaSalaModel.Punto) -> some View {
        Canvas { contesto, dimensione in
            let passo = MappaSalaModel.passo * 5 * scala
            guard passo > 2 else { return }
            var linee = Path()
            var x = 0.0
            while x <= dimensione.width {
                linee.move(to: CGPoint(x: x, y: 0))
                linee.addLine(to: CGPoint(x: x, y: dimensione.height))
                x += passo
            }
            var y = 0.0
            while y <= dimensione.height {
                linee.move(to: CGPoint(x: 0, y: y))
                linee.addLine(to: CGPoint(x: dimensione.width, y: y))
                y += passo
            }
            contesto.stroke(linee, with: .color(.secondary.opacity(0.15)), lineWidth: 0.5)
        }
        .frame(width: (estensione.x + Self.lato) * scala, height: (estensione.y + Self.lato) * scala)
        .accessibilityHidden(true)
    }
}
