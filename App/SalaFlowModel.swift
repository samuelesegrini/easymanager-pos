import Foundation
import Observation
import EMCore
import EMHardwareKit
import OrderTaking

@Observable
@MainActor
final class SalaFlowModel {
    struct Dependencies: Sendable {
        let loadMenu: @Sendable () async throws -> ([MenuCategory], [MenuItem])
        let loadDevices: @Sendable () async throws -> [DeviceRow]
        let makeSubmissionService: @Sendable ([DeviceRow]) async -> OrderSubmissionService
        let now: @Sendable () -> Date
        let timeZone: @Sendable () -> TimeZone

        init(
            loadMenu: @escaping @Sendable () async throws -> ([MenuCategory], [MenuItem]),
            loadDevices: @escaping @Sendable () async throws -> [DeviceRow],
            makeSubmissionService: @escaping @Sendable ([DeviceRow]) async -> OrderSubmissionService,
            now: @escaping @Sendable () -> Date,
            timeZone: @escaping @Sendable () -> TimeZone
        ) {
            self.loadMenu = loadMenu
            self.loadDevices = loadDevices
            self.makeSubmissionService = makeSubmissionService
            self.now = now
            self.timeZone = timeZone
        }

        static func live(
            menu: MenuRepository,
            devices: DeviceRepository,
            orders: OrderRepository,
            buildRegistry: @escaping @Sendable ([DeviceRow]) async -> HardwareRegistry
        ) -> Self {
            Self(
                loadMenu: {
                    async let categories = menu.categories()
                    async let items = menu.items()
                    return try await (categories, items)
                },
                loadDevices: { try await devices.devices() },
                makeSubmissionService: { rows in
                    let registry = await buildRegistry(rows)
                    return OrderSubmissionService(dependencies: .live(
                        orders: orders,
                        registry: registry
                    ))
                },
                now: Date.init,
                timeZone: { .current }
            )
        }
    }

    private(set) var categories: [MenuCategory] = []
    private(set) var items: [MenuItem] = []
    private(set) var devices: [DeviceRow] = []
    private(set) var sending = false
    var lastError: String?
    var lastMessage: String?

    let staff: Staff
    private let dependencies: Dependencies

    init(staff: Staff, dependencies: Dependencies) {
        self.staff = staff
        self.dependencies = dependencies
    }

    func load() async {
        do {
            async let loadedMenu = dependencies.loadMenu()
            async let loadedDevices = dependencies.loadDevices()
            let (menu, devices) = try await (loadedMenu, loadedDevices)
            categories = menu.0
            items = menu.1
            self.devices = devices
            lastError = nil
        } catch {
            lastError = "Dati sala non caricati: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func send(draft: OrderDraft, table: TableStatus) async -> Bool {
        guard !sending, !draft.isEmpty else { return false }
        sending = true
        lastError = nil
        lastMessage = nil
        defer { sending = false }

        let service = await dependencies.makeSubmissionService(devices)
        do {
            let outcome = try await service.send(
                draft: draft,
                tableId: table.tableId,
                tableName: table.name,
                covers: table.covers ?? table.seats,
                waiterId: staff.id,
                waiterName: staff.name,
                time: Self.hhmm(dependencies.now(), timeZone: dependencies.timeZone())
            )
            let hasRemainingDraft = !draft.isEmpty
            if outcome.printFailures.isEmpty {
                lastMessage = hasRemainingDraft
                    ? "Comanda salvata. Restano righe da inviare."
                    : "Comanda inviata."
            } else {
                lastError = "Comanda salvata, ma stampa fallita — "
                    + outcome.printFailures
                        .map { "\($0.department): \($0.message)" }
                        .joined(separator: "; ")
                    + (hasRemainingDraft ? ". Restano righe da inviare." : "")
            }
            return true
        } catch {
            lastError = "Comanda NON inviata: \(error.localizedDescription)"
            return false
        }
    }

    nonisolated static func hhmm(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
