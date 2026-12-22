import Foundation
import EMCoreDomain
import EMFloorPlan
import EMOrderTaking

// Le tre letture senza cui la sala non lavora: menù, tavoli, persone. Ognuna
// avvolge quella vera, tiene l'ultima copia riuscita e la usa **solo** quando il
// server non è raggiungibile: un rifiuto o una sessione scaduta restano errori.

/// Il menù, con l'ultima copia letta quando la rete non c'è.
struct CachedOrderCatalog: OrderCatalogData {
    let base: any OrderCatalogData
    let cache: any LocalCache

    /// `OrderCatalogSnapshot` non è `Codable` nel kit; i suoi elementi sì.
    private struct Copy: Codable {
        let categories: [EMOrderTaking.MenuCategory]
        let menuItems: [EMOrderTaking.MenuItem]
        let departments: [String]
        let priceLists: [EMOrderTaking.PriceList]
        let comboGroups: [EMOrderTaking.ComboGroup]
        let comboOptions: [EMOrderTaking.ComboOption]
    }

    func snapshot() async throws(OrderTakingDataFailure) -> OrderCatalogSnapshot {
        do {
            let fresh = try await base.snapshot()
            cache.write(Copy(categories: fresh.categories, menuItems: fresh.menuItems,
                             departments: fresh.departments, priceLists: fresh.priceLists,
                             comboGroups: fresh.comboGroups, comboOptions: fresh.comboOptions),
                        for: "menu")
            return fresh
        } catch {
            guard error == .unavailable, let copy = cache.read(Copy.self, for: "menu") else {
                throw error
            }
            return OrderCatalogSnapshot(
                categories: copy.categories, menuItems: copy.menuItems,
                departments: copy.departments, priceLists: copy.priceLists,
                comboGroups: copy.comboGroups, comboOptions: copy.comboOptions)
        }
    }

    func priceOverrides(listID: UUID) async throws(OrderTakingDataFailure) -> [UUID: Int] {
        let key = "listino-\(listID.uuidString)"
        do {
            let fresh = try await base.priceOverrides(listID: listID)
            cache.write(fresh, for: key)
            return fresh
        } catch {
            guard error == .unavailable, let copy = cache.read([UUID: Int].self, for: key) else {
                throw error
            }
            return copy
        }
    }
}

/// I tavoli, con l'ultima copia vista quando la rete non c'è.
///
/// La copia arriva come `.stale`: la mappa la disegna e dice che non è
/// aggiornata, invece di restare vuota.
struct CachedFloorPlan: FloorPlanData {
    let base: any FloorPlanData
    let cache: any LocalCache

    private struct Copy: Codable {
        let rooms: [EMFloorPlan.Room]
        let tables: [EMFloorPlan.FloorTable]
    }

    func updates() -> AsyncStream<FloorPlanUpdate> {
        let source = base.updates()
        let cache = cache
        return AsyncStream { continuation in
            let task = Task {
                for await update in source {
                    switch update {
                    case .current(let snapshot):
                        cache.write(Copy(rooms: snapshot.rooms, tables: snapshot.tables),
                                    for: "tavoli")
                        continuation.yield(update)
                    case .stale(nil, .unavailable):
                        let copy = cache.read(Copy.self, for: "tavoli")
                        continuation.yield(.stale(
                            copy.map { FloorPlanSnapshot(rooms: $0.rooms, tables: $0.tables) },
                            .unavailable))
                    case .stale:
                        continuation.yield(update)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Le persone, con l'ultima copia letta quando la rete non c'è: senza elenco
/// la schermata di sblocco non ha nessuno da scegliere.
struct CachedWorkforce: WorkforceAdminData {
    let base: any WorkforceAdminData
    let cache: any LocalCache

    func all() async throws(AdminDataFailure) -> [Staff] { try await base.all() }

    func active() async throws(AdminDataFailure) -> [Staff] {
        do {
            let fresh = try await base.active()
            cache.write(fresh, for: "personale")
            return fresh
        } catch {
            guard case .unavailable = error,
                  let copy = cache.read([Staff].self, for: "personale")
            else { throw error }
            return copy
        }
    }

    func save(_ edit: StaffEdit) async throws(AdminDataFailure) { try await base.save(edit) }
}
