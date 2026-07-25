import SwiftUI
import EMCore
import KitchenDisplay

/// Le sezioni di lavoro di una postazione, secondo il suo ruolo.
///
/// Guidano lo shell adattivo: in basso come tab su iPhone, di lato come sidebar
/// su iPad (``TabView`` con `.sidebarAdaptable`). Aggiungere una sezione = un
/// `case` qui e una riga in ``forRole(_:)``.
enum RoleSection: Hashable, Identifiable, CaseIterable {
    case sala, comandeAperte           // ruolo sala
    case hardware, menu, personale     // ruolo admin
    case incasso                       // ruolo cassa
    case cucina                        // ruolo cucina

    var id: Self { self }

    var title: String {
        switch self {
        case .sala: "Sala"
        case .comandeAperte: "Comande"
        case .hardware: "Hardware"
        case .menu: "Menù"
        case .personale: "Personale"
        case .incasso: "Incasso"
        case .cucina: "Cucina"
        }
    }

    var icon: String {
        switch self {
        case .sala: "square.grid.2x2"
        case .comandeAperte: "list.bullet.rectangle"
        case .hardware: "printer"
        case .menu: "fork.knife"
        case .personale: "person.2"
        case .incasso: "eurosign.circle"
        case .cucina: "flame"
        }
    }

    /// Le sezioni disponibili per un ruolo, nell'ordine in cui compaiono.
    static func forRole(_ role: StationRole) -> [RoleSection] {
        switch role {
        case .sala: [.sala, .comandeAperte]
        case .admin: [.hardware, .menu, .personale]
        case .cassa: [.incasso]
        case .cucina: [.cucina]
        }
    }
}

/// Lo shell operativo di una postazione: un ``TabView`` adattivo che presenta le
/// sezioni del ruolo — tab in basso su iPhone, sidebar su iPad — con Liquid Glass.
///
/// Ogni sezione vive nel proprio ``NavigationStack`` (così i push interni, come
/// sala → presa comande, restano isolati) e condivide il menu operatore in
/// toolbar, con nome, postazione e blocco turno.
struct RoleShellView: View {
    let model: AppModel
    let station: Station
    let staff: Staff

    @State private var selection: RoleSection

    init(model: AppModel, station: Station, staff: Staff) {
        self.model = model
        self.station = station
        self.staff = staff
        _selection = State(initialValue: RoleSection.forRole(station.role).first ?? .sala)
    }

    var body: some View {
        TabView(selection: $selection) {
            ForEach(RoleSection.forRole(station.role)) { section in
                Tab(section.title, systemImage: section.icon, value: section) {
                    NavigationStack {
                        content(for: section)
                            .toolbar { OperatorMenu(model: model, station: station, staff: staff) }
                    }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .onOpenURL { url in
            // Deep link (widget, Siri, futuri universal link): salta alla sezione,
            // ma solo se è tra quelle del ruolo di questa postazione.
            guard case .section(let target)? = Deeplink(url: url),
                  RoleSection.forRole(station.role).contains(target)
            else { return }
            selection = target
        }
    }

    @ViewBuilder
    private func content(for section: RoleSection) -> some View {
        switch section {
        case .sala: SalaHomeView(client: model.client, staff: staff)
        case .comandeAperte: ComandeAperteView(client: model.client)
        case .hardware: HardwareAdminView(client: model.client)
        case .menu: MenuListView(client: model.client)
        case .personale: PersonaleView(client: model.client)
        case .incasso: IncassoView(client: model.client)
        case .cucina:
            KitchenBoardView(client: model.client, department: station.department ?? "cucina")
        }
    }

}

/// Un segnaposto onesto per le sezioni non ancora costruite: dice che arriva,
/// senza fingere una schermata vuota rotta.
struct ComingSoonView: View {
    let title: String
    var body: some View {
        ContentUnavailableView("In arrivo", systemImage: "hammer",
                               description: Text("La sezione \(title) arriva a breve."))
            .navigationTitle(title)
    }
}

#if DEBUG
#Preview("Shell — sala") {
    RoleShellView(model: .preview(.needsSetup), station: .previewSala, staff: .previewMario)
}

#Preview("Shell — admin") {
    RoleShellView(model: .preview(.needsSetup), station: .previewAdmin, staff: .previewMario)
}
#endif
