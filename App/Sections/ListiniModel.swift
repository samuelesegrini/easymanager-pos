import Foundation
import Observation
import EMCore
import EMCoreDomain
import EMMoney

/// I listini del locale, come stato che si può guidare.
///
/// Le due regole pure — cos'è un listino valido, e come si racconta in una riga
/// — erano già uscite dalla vista, ma solo loro: creare, salvare, cancellare e
/// rileggere erano rimasti funzioni private di uno `struct View`, e con loro
/// tutto ciò che si può sbagliare davvero, come cancellare un listino che un
/// ordine sta ancora citando.
@Observable
@MainActor
final class ListiniModel {
    /// Perché un listino non è salvabile.
    enum Problema: Equatable { case nomeMancante, fasciaIncompleta, giorniVuoti }

    private(set) var listini: [PriceList] = []
    private(set) var piatti: [MenuItem] = []
    private(set) var caricamento = false
    var avviso: String?

    private let menu: any MenuAdminData

    init(menu: any MenuAdminData) {
        self.menu = menu
    }

    /// Controlla un listino prima del salvataggio.
    ///
    /// `nonisolated` per necessità, non per gusto: un membro statico che eredita
    /// l'isolamento fa cadere il controllo dinamico dell'esecutore nei test.
    /// - Parameter list: Il listino in lavorazione.
    /// - Returns: Il ``Problema`` trovato, o `nil` se il listino è valido.
    nonisolated static func validate(_ list: PriceList) -> Problema? {
        if list.name.trimmingCharacters(in: .whitespaces).isEmpty { return .nomeMancante }
        if (list.activeFrom == nil) != (list.activeTo == nil) { return .fasciaIncompleta }
        if let giorni = list.weekdays,
           giorni.isEmpty || giorni.contains(where: { !(1...7).contains($0) }) {
            return .giorniVuoti
        }
        return nil
    }

    /// Quando vale un listino, in una riga: `"delivery"`, `"12:00-15:00"`,
    /// `"lun mar"`, o `"sempre"` quando non ha nessun limite.
    nonisolated static func descrizione(_ l: PriceList) -> String {
        var pezzi: [String] = []
        if let canale = l.channel { pezzi.append(canale.rawValue) }
        if let da = l.activeFrom, let a = l.activeTo {
            pezzi.append("\(da.prefix(5))-\(a.prefix(5))")
        }
        if let giorni = l.weekdays, !giorni.isEmpty {
            let nomi = ["lun", "mar", "mer", "gio", "ven", "sab", "dom"]
            pezzi.append(giorni.sorted()
                .compactMap { (1...7).contains($0) ? nomi[$0 - 1] : nil }
                .joined(separator: " "))
        }
        if l.isDefault { pezzi.append(String(localized: "predefinito")) }
        return pezzi.isEmpty ? String(localized: "sempre") : pezzi.joined(separator: " · ")
    }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        let catalog = (try? await menu.catalog()) ?? MenuAdminCatalog()
        listini = catalog.priceLists
        piatti = catalog.items
    }

    func crea() async {
        await salva(PriceList(id: UUID(), name: String(localized: "Nuovo listino")))
    }

    func salva(_ listino: PriceList) async {
        if let problema = Self.validate(listino) {
            avviso = Self.messaggio(problema)
            return
        }
        do {
            _ = try await menu.savePriceList(listino)
            avviso = nil
            await carica()
        } catch {
            avviso = String(localized: """
                Salvataggio rifiutato: i listini li tocca solo la postazione admin.
                """)
        }
    }

    func elimina(_ ids: [UUID]) async {
        do {
            for id in ids {
                try await menu.deletePriceList(id: id)
            }
            avviso = nil
            await carica()
        } catch {
            // Un listino citato da un ordine non si cancella: quell'ordine non
            // saprebbe più dire con quali prezzi è nato.
            avviso = String(localized: """
                Questo listino è usato da ordini esistenti e non si può cancellare.
                """)
            await carica()
        }
    }

    private nonisolated static func messaggio(_ p: Problema) -> String {
        switch p {
        case .nomeMancante:
            String(localized: "Il listino ha bisogno di un nome.")
        case .fasciaIncompleta:
            String(localized: "La fascia oraria vuole inizio e fine, o nessuno dei due.")
        case .giorniVuoti:
            String(localized: "I giorni vanno da 1 (lunedì) a 7 (domenica), e almeno uno va scelto.")
        }
    }
}

/// I prezzi dentro un listino, come stato che si può guidare.
///
/// Qui si decide cosa vuol dire un campo: vuoto toglie l'override, un testo che
/// non è un importo non salva niente e lo dice. Sono decisioni sul prezzo, e
/// l'unico modo di eseguirle era disegnare la schermata.
@Observable
@MainActor
final class PrezziListinoModel {
    private(set) var prezzi: [UUID: Int] = [:]
    var digitato: [UUID: String] = [:]
    var avviso: String?

    private let menu: any MenuAdminData
    private let listinoID: UUID

    init(menu: any MenuAdminData, listinoID: UUID) {
        self.menu = menu
        self.listinoID = listinoID
    }

    /// Il testo da mostrare nel campo di un piatto: quel che si sta digitando,
    /// altrimenti l'override salvato, altrimenti vuoto (cioè prezzo di menù).
    func testo(perPiatto id: UUID) -> String {
        digitato[id] ?? prezzi[id].map { Money(cents: $0).formatted() } ?? ""
    }

    func carica() async {
        prezzi = (try? await menu.listPrices(listID: listinoID)) ?? [:]
    }

    /// Salva (o toglie) l'override di un piatto.
    ///
    /// Un campo svuotato toglie l'override; un testo che non è un importo valido
    /// non salva niente e lo dice — `Money(euroText:)` conosce i separatori
    /// della lingua e rifiuta il resto, perché un prezzo non si indovina.
    func conferma(piattoID: UUID) async {
        let testo = (digitato[piattoID] ?? "").trimmingCharacters(in: .whitespaces)
        do {
            if testo.isEmpty {
                try await menu.removeListPrice(listID: listinoID, itemID: piattoID)
                prezzi[piattoID] = nil
            } else if let importo = Money(euroText: testo) {
                try await menu.setListPrice(
                    listID: listinoID, itemID: piattoID, cents: importo.cents
                )
                prezzi[piattoID] = importo.cents
            } else {
                avviso = String(localized: "«\(testo)» non è un importo: il prezzo non è stato salvato.")
                return
            }
            digitato[piattoID] = nil
            avviso = nil
        } catch {
            avviso = String(localized: """
                Prezzo non salvato: i listini li tocca solo la postazione admin.
                """)
        }
    }
}
