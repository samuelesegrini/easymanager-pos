import Foundation
import Observation
import EMCoreDomain

/// Il diario delle integrazioni, come stato che si può guidare: cosa è
/// arrivato, cosa è fallito, cosa resta da mappare e cosa si può riprovare.
///
/// Fino alla 0.2 era di sola lettura (audit §A6): un piatto nuovo sul portale
/// faceva perdere ordini già pagati, e l'unico rimedio era scrivere la mappa in
/// SQL. Ora il piatto si mappa da qui, e l'ordine fallito si riprova.
@Observable
@MainActor
final class IntegrazioniModel {
    private(set) var eventi: [IntegrationEvent] = []
    private(set) var daMappare: [ExternalItemToMap] = []
    private(set) var piatti: [MenuItem] = []
    private(set) var caricamento = false
    /// Gli eventi con una riprova in corso.
    private(set) var inRiprova: Set<UUID> = []
    var avviso: String?

    private let data: any IntegrationLogData
    private let menu: any MenuAdminData

    init(data: any IntegrationLogData, menu: any MenuAdminData) {
        self.data = data
        self.menu = menu
    }

    var falliti: [IntegrationEvent] { eventi.filter(\.isFailed) }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        // Se la lettura fallisce si tiene l'elenco attuale: azzerarlo a ogni
        // avviso di rete toglierebbe dagli occhi gli errori che si guardano.
        if let recenti = try? await data.recent(limit: 50) { eventi = recenti }
        if let codici = try? await data.itemsToMap() { daMappare = codici }
        if piatti.isEmpty, let catalogo = try? await menu.catalog() {
            piatti = catalogo.items.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        }
    }

    /// Lega un codice del portale a un piatto, e riprova gli ordini che lo
    /// aspettavano.
    func mappa(_ codice: ExternalItemToMap, a piatto: MenuItem) async {
        do {
            try await data.map(codice, to: piatto.id)
        } catch {
            avviso = error.displayMessage
            return
        }
        let inAttesa = falliti.filter { $0.source == codice.source && $0.error?.contains(codice.externalRef) == true }
        var entrati = 0
        for evento in inAttesa {
            if await riprova(evento, ricarica: false) { entrati += 1 }
        }
        avviso = entrati > 0
            ? String(localized: "\(codice.externalRef) è \(piatto.name): \(entrati) ordini sono entrati.")
            : String(localized: "\(codice.externalRef) è \(piatto.name).")
        await carica()
    }

    /// Riprova un evento fallito. Restituisce se è entrato.
    @discardableResult
    func riprova(_ evento: IntegrationEvent, ricarica: Bool = true) async -> Bool {
        inRiprova.insert(evento.id)
        defer { inRiprova.remove(evento.id) }
        let esito: RetryOutcome
        do {
            esito = try await data.retry(eventID: evento.id)
        } catch {
            avviso = error.displayMessage
            return false
        }
        if ricarica {
            avviso = esito.ok
                ? String(localized: "Evento \(evento.externalId) importato.")
                : String(localized: "Ancora non entra: \(esito.error ?? "")")
            await carica()
        }
        return esito.ok
    }
}
