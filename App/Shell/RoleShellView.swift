import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMInventoryUI
import EMKitchenDisplayUI
import EMLoyaltyUI
import EMReservationsUI

/// Le sezioni di lavoro di una postazione, secondo il suo ruolo.
///
/// Guidano lo shell adattivo: in basso come tab su iPhone, di lato come sidebar
/// su iPad (``TabView`` con `.sidebarAdaptable`). Aggiungere una sezione = un
/// `case` qui e una riga in ``forRole(_:)``.
/// Il valore grezzo è l'identificativo stabile usato nei deep link
/// (`easymanager://<raw>`) e nel ripristino di scena: è un contratto verso
/// l'esterno, non cambiarlo alla leggera o i link già in giro puntano nel vuoto.
enum RoleSection: String, Hashable, Identifiable, CaseIterable {
    // ruolo sala
    case sala = "sala"
    case comandeAperte = "comande"
    // ruolo admin
    case hardware = "hardware"
    case menu = "menu"
    case personale = "personale"
    case magazzino = "magazzino"
    case integrazioni = "integrazioni"
    case registro = "registro"
    // ruolo cassa (e admin): il report del titolare. Il valore grezzo resta
    // "incasso", il nome della sezione che sostituisce: e' un contratto dei
    // deep link.
    case incasso = "incasso"
    case conti = "conti"
    case primaNota = "prima-nota"
    case agenda = "agenda"
    case clienti = "clienti"
    case documenti = "documenti"
    // ruolo cucina
    case cucina = "cucina"
    // ricerca menù (sala e admin)
    case cerca = "cerca"

    var id: Self { self }

    var title: String {
        switch self {
        case .sala: "Sala"
        case .comandeAperte: "Comande"
        case .hardware: "Hardware"
        case .menu: "Menù"
        case .personale: "Personale"
        case .magazzino: "Magazzino"
        case .integrazioni: "Integrazioni"
        case .registro: "Registro"
        case .incasso: "Report"
        case .conti: "Conti"
        case .primaNota: "Prima nota"
        case .agenda: "Agenda"
        case .clienti: "Clienti"
        case .documenti: "Documenti"
        case .cucina: "Cucina"
        case .cerca: "Cerca"
        }
    }

    var icon: String {
        switch self {
        case .sala: "square.grid.2x2"
        case .comandeAperte: "list.bullet.rectangle"
        case .hardware: "printer"
        case .menu: "fork.knife"
        case .personale: "person.2"
        case .magazzino: "shippingbox"
        case .integrazioni: "antenna.radiowaves.left.and.right"
        case .registro: "list.bullet.clipboard"
        case .incasso: "chart.bar.xaxis"
        case .conti: "creditcard"
        case .primaNota: "banknote"
        case .agenda: "calendar"
        case .clienti: "person.text.rectangle"
        case .documenti: "doc.text.magnifyingglass"
        case .cucina: "flame"
        case .cerca: "magnifyingglass"
        }
    }

    /// Il ruolo del tab: la ricerca ne ha uno di sistema, così iOS e iPadOS la
    /// presentano al posto giusto (in fondo alla sidebar, con il campo di ricerca).
    var tabRole: TabRole? { self == .cerca ? .search : nil }

    /// Le sezioni disponibili per un ruolo, nell'ordine in cui compaiono.
    static func forRole(_ role: StationRole) -> [RoleSection] {
        switch role {
        case .sala: [.sala, .comandeAperte, .cerca]
        case .admin: [.hardware, .menu, .personale, .magazzino, .incasso, .primaNota, .registro, .agenda, .clienti, .documenti, .integrazioni, .cerca]
        case .cassa: [.incasso, .conti, .primaNota, .comandeAperte, .documenti, .agenda, .clienti]
        case .cucina: [.cucina]
        }
    }

    /// Lo sfondo della schermata, da continuare dietro agli avvisi dello shell:
    /// sala e cucina sono griglie su fondo pieno, le altre elenchi raggruppati.
    var sfondo: Color {
        switch self {
        case .sala, .cucina: Color(.systemBackground)
        default: Color(.systemGroupedBackground)
        }
    }

    /// La sezione da aprire, dato quanto ripristinato dalla scena e il ruolo della
    /// postazione. Ciò che non è ripristinabile — mai salvato, o salvato quando la
    /// postazione aveva un altro ruolo — decade sulla prima sezione del ruolo.
    static func restored(_ stored: String, role: StationRole) -> RoleSection {
        let available = forRole(role)
        guard let section = RoleSection(rawValue: stored), available.contains(section)
        else { return available.first ?? .sala }
        return section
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

    /// La sezione aperta, ricordata per scena: riaprendo l'app (o la finestra su
    /// iPad) si ritrova la sezione di prima, non sempre la prima della lista.
    /// Tenuta come stringa perché è ciò che il ripristino di scena sa persistere.
    @SceneStorage("shell.section") private var storedSection = ""
    /// Il pannello del suono, alzato dal menu operatore.
    @State private var feedbackAperto = false

    private var sections: [RoleSection] { RoleSection.forRole(station.role) }

    /// L'unica fonte di verità della selezione: legge dal ripristino di scena e ci
    /// riscrive. Una sezione ripristinata che non appartiene al ruolo di questa
    /// postazione (postazione riconfigurata) decade sulla prima disponibile.
    private var selection: Binding<RoleSection> {
        Binding(
            get: { RoleSection.restored(storedSection, role: station.role) },
            set: { storedSection = $0.rawValue }
        )
    }

    var body: some View {
        // Gli avvisi stanno sopra la TabView e non dentro: su iPad la barra delle
        // sezioni ignora un safeAreaInset, e un avviso che resta per tutto il
        // servizio coprirebbe la barra e il menu operatore.
        VStack(spacing: 0) {
            AvvisiDelloShell(model: model)
                .background(selection.wrappedValue.sfondo)
            sezioni
        }
        // Le impostazioni di avviso della postazione valgono per tutto lo shell:
        // una sola iniezione, e ogni .emFeedback dentro le rispetta.
        .environment(\.emFeedbackSettings,
                     EMFeedbackSettings(soundEnabled: station.soundEnabled,
                                        hapticsEnabled: station.hapticsEnabled,
                                        volume: station.soundVolume))
        .sheet(isPresented: $feedbackAperto) {
            NavigationStack { FeedbackPostazioneView(model: model, station: station) }
        }
        .alert("Comande in coda", isPresented: Binding(
            get: { !model.avvisiCoda.isEmpty },
            set: { if !$0 { model.dimenticaAvvisiCoda() } }
        )) {
            Button("Ho capito", role: .cancel) {}
        } message: {
            Text(model.avvisiCoda.joined(separator: "\n"))
        }
        .onOpenURL { url in
            // Deep link (widget, Siri, futuri universal link): salta alla sezione,
            // ma solo se è tra quelle del ruolo di questa postazione.
            guard case .section(let target)? = Deeplink(url: url),
                  sections.contains(target)
            else { return }
            selection.wrappedValue = target
        }
    }

    private var sezioni: some View {
        TabView(selection: selection) {
            ForEach(sections) { section in
                Tab(section.title, systemImage: section.icon,
                    value: section, role: section.tabRole) {
                    NavigationStack {
                        content(for: section)
                            .toolbar { OperatorMenu(model: model, station: station, staff: staff,
                                                    feedbackAperto: $feedbackAperto) }
                    }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }

    @ViewBuilder
    private func content(for section: RoleSection) -> some View {
        let data = model.data
        switch section {
        case .sala: SalaHomeView(
            floorPlan: data.floorPlan,
            orderTaking: data.orderTaking,
            delivery: model.orderDelivery,
            hardware: data.hardware,
            checkout: data.checkout,
            preconto: data.preconto,
            register: data.register,
            servizio: data.servizio,
            tables: data.floor,
            staff: staff,
            repairDelivery: { await model.repairOrderDelivery() }
        )
        case .comandeAperte: ComandeAperteView(
            tables: data.floor,
            register: data.register,
            delivery: model.orderDelivery,
            hardware: data.hardware,
            preconto: data.preconto,
            staff: staff
        )
        case .primaNota: PrimaNotaView(data: data.primaNota, workforce: data.staff,
                                       devices: data.hardware)
        case .hardware: HardwareAdminView(devices: data.hardware, preconto: data.preconto)
        case .menu: MenuListView(menu: data.menuAdmin, tables: data.floor, recipes: data.recipes,
                                         preconto: data.preconto)
        case .personale: PersonaleView(workforce: data.staff)
        case .magazzino:
            MagazzinoView(data: data.inventory, staffID: staff.id,
                          scanner: CameraScanDevice.isAvailable ? CameraScanDevice() : nil)
        case .incasso: ReportView(data: data.reports)
        case .conti: ContiView(
            floor: data.floor,
            devices: data.hardware,
            register: data.register,
            checkout: data.checkout,
            orderTaking: data.orderTaking,
            delivery: model.orderDelivery,
            primaNota: data.primaNota,
            preconto: data.preconto,
            staff: staff,
            repairDelivery: { await model.repairOrderDelivery() }
        )
        case .agenda:
            AgendaView(data: data.reservations, staffID: staff.id)
                .modifier(CapienzaButton(data: data.reservationCapacity,
                                         visibile: station.role == .admin))
                .modifier(ServizioButtons(servizio: data.servizio, floor: data.floor,
                                          preconto: data.preconto, staffID: staff.id,
                                          durate: station.role == .admin))
        case .clienti:
            ClientiView(data: data.loyalty,
                        scanner: CameraScanDevice.isAvailable ? CameraScanDevice() : nil,
                        managesPersonalData: staff.permissions.contains("titolare"),
                        showsProfiles: true)
                // Un tap su un cliente con debito porta ai suoi conti sospesi, e
                // da lì al checkout. Il legame fra EMLoyalty ed EMCheckout lo fa
                // qui l'app, che è l'unico compositore (spec §4).
                .navigationDestination(for: UUID.self) { customerId in
                    SospesiDiClienteView(register: data.register, devices: data.hardware,
                                         checkout: data.checkout, primaNota: data.primaNota,
                                         customerId: customerId, staff: staff)
                }
        case .documenti: DocumentiView(fiscalLedger: data.fiscalDocuments,
                                       checkout: data.checkout,
                                       devices: data.hardware,
                                       regolarizzazione: data.regolarizzazione,
                                       primaNota: data.primaNota, staff: staff)
        case .integrazioni: IntegrazioniView(integrations: data.integrationLog, menu: data.menuAdmin)
        case .registro: RegistroView(data: data.actionLog)
        case .cucina:
            KitchenBoardView(data: data.kitchen,
                             department: station.department ?? "cucina")
        case .cerca: MenuSearchView(menu: data.menuAdmin)
        }
    } 

}

/// Quello che chi lavora deve sapere qualunque schermata abbia aperta. Senza
/// niente da dire non occupa spazio.
private struct AvvisiDelloShell: View {
    let model: AppModel
    @Environment(\.verticalSizeClass) private var altezza

    var body: some View {
        if altezza == .compact {
            // Con l'iPhone in orizzontale tre avvisi uno sopra l'altro coprivano
            // il pulsante della comanda: qui stanno in fila, alti come uno solo.
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    avvisi.containerRelativeFrame(.horizontal) { larghezza, _ in larghezza * 0.9 }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .fixedSize(horizontal: false, vertical: true)
        } else {
            // Lo spazio sta sotto ogni avviso e non fra l'uno e l'altro: l'ultimo non
            // deve toccare la schermata, e senza avvisi non deve restarne.
            VStack(spacing: 0) { avvisi }
                .padding(.horizontal)
        }
    }

    @ViewBuilder
    private var avvisi: some View {
        if let richiesta = model.requiredVersion {
            AvvisoVersione(richiesta: richiesta)
                .padding(.bottom, 8)
        }
        if model.isOffline {
            EMNotice(EMNoticeState(.avviso, String(localized: "Senza rete: le comande partono appena torna. Incassi, storni e sconti aspettano.")))
                .padding(.bottom, 8)
        }
        OrderDeliveryLifecycleBanner(model: model)
    }
}

private struct OrderDeliveryLifecycleBanner: View {
    let model: AppModel

    var body: some View {
        switch model.orderDeliveryState {
        case .unknown:
            EmptyView()
        case .ready(let pending) where pending == 0 && model.orderDeliveryIncidents.isEmpty:
            EmptyView()
        case .ready(let pending):
            banner(
                text: model.orderDeliveryIncidents.isEmpty
                    ? (pending == 1 ? "1 comanda attende la consegna" : "\(pending) comande attendono la consegna")
                    : "\(model.orderDeliveryIncidents.count) elementi della coda richiedono verifica",
                systemImage: "arrow.triangle.2.circlepath"
            )
        case .failed:
            banner(
                text: "Stato della coda comande non verificabile",
                systemImage: "exclamationmark.triangle"
            )
        }
    }

    private func banner(text: String, systemImage: String) -> some View {
        HStack(spacing: 12) {
            Label(text, systemImage: systemImage)
            Spacer()
            Button("Riprova") { Task { await model.repairOrderDelivery() } }
            if !model.orderDeliveryIncidents.isEmpty {
                Button("Conferma") { model.acknowledgeOrderDeliveryIncidents() }
            }
        }
        .font(.callout.bold())
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .padding(.bottom, 8)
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
