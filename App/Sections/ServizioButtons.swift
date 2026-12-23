import SwiftUI

/// Lista d'attesa, foglio del servizio e durate, dall'agenda: chi accoglie alla
/// porta spesso sta alla cassa, non in sala.
struct ServizioButtons: ViewModifier {
    let servizio: any ServizioData
    let preconto: any PrecontoData
    /// Le durate le cambia solo l'admin.
    let durate: Bool
    @State private var attesa: ListaAttesaModel
    @State private var aperto: Foglio?

    private enum Foglio: Identifiable {
        case attesa, servizio, durate
        var id: Self { self }
    }

    init(
        servizio: any ServizioData, floor: any FloorAdminData, preconto: any PrecontoData,
        staffID: UUID?, durate: Bool
    ) {
        self.servizio = servizio
        self.preconto = preconto
        self.durate = durate
        _attesa = State(initialValue: ListaAttesaModel(data: servizio, floor: floor, staffID: staffID))
    }

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItemGroup(placement: .secondaryAction) {
                    Button("Lista d'attesa", systemImage: "person.line.dotted.person") { aperto = .attesa }
                    Button("Foglio del servizio", systemImage: "doc.plaintext") { aperto = .servizio }
                    if durate {
                        Button("Durata dei tavoli", systemImage: "timer") { aperto = .durate }
                    }
                }
            }
            .sheet(item: $aperto) { foglio in
                switch foglio {
                case .attesa: ListaAttesaView(model: attesa)
                case .servizio: FoglioServizioView(data: servizio, preconto: preconto)
                case .durate: DurateView(data: servizio)
                }
            }
    }
}
