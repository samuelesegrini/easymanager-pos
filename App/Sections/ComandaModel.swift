import Foundation
import Observation
import EMCoreDomain
import EMOrderTaking

/// La comanda di un tavolo aperto: cosa è già partito, quale portata si chiama,
/// cosa si toglie, dove si sposta.
///
/// Le regole le tiene il server (00039, 00046): permesso, motivo, magazzino, conto già
/// incassato. Qui si decide che cosa chiedere, che cosa dire quando dice di no,
/// e quale reparto va avvisato su carta.
@Observable
@MainActor
final class ComandaModel {
    /// Una riga del conto con le scelte del suo menù composto.
    struct Voce: Identifiable, Equatable {
        let riga: EMCoreDomain.OrderLine
        let scelte: [EMCoreDomain.OrderLine]
        var id: UUID { riga.id }
    }

    /// Le voci di una portata, e se aspetta ancora la chiamata della sala.
    struct Portata: Identifiable, Equatable {
        let numero: Int
        let voci: [Voce]
        var inAttesa: Bool { voci.contains { $0.riga.held == true } }
        var id: Int { numero }
    }

    private(set) var tavolo: TableStatus
    private(set) var voci: [Voce] = []
    /// I tavoli di sala dove il conto può andare, compresi quelli occupati.
    private(set) var destinazioni: [TableStatus] = []
    private(set) var inCorso = false
    private(set) var caricata = false
    var avviso: String?
    var conferma: String?

    let puoStornare: Bool
    private let staff: Staff
    private let register: any RegisterData
    private let floor: any FloorAdminData
    private let inCoda: @Sendable () async -> Int?
    private let carta: CartaReparto
    private let now: @Sendable () -> Date

    /// - Parameter inCoda: quante comande aspettano la rete su questa
    ///   postazione; `nil` se la coda non si legge.
    init(
        tavolo: TableStatus,
        staff: Staff,
        register: any RegisterData,
        floor: any FloorAdminData,
        inCoda: @escaping @Sendable () async -> Int?,
        carta: CartaReparto,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.tavolo = tavolo
        self.staff = staff
        self.register = register
        self.floor = floor
        self.inCoda = inCoda
        self.carta = carta
        self.now = now
        puoStornare = staff.permissions.contains("annulla_conto")
    }

    var totaleRigheCents: Int {
        voci.reduce(0) { $0 + $1.riga.unitPriceCents * $1.riga.quantity }
    }

    var portate: [Portata] {
        Dictionary(grouping: voci, by: \.riga.course)
            .map { Portata(numero: $0.key, voci: $0.value) }
            .sorted { $0.numero < $1.numero }
    }

    /// La portata che la sala può chiamare adesso: la prima che aspetta.
    var prossimaPortata: Int? { portate.first(where: \.inAttesa)?.numero }

    func carica() async {
        guard let orderID = tavolo.orderId else { return }
        do {
            let righe = try await register.lines(orderID: orderID)
            let scelte = Dictionary(grouping: righe.filter { $0.parentLineId != nil }) { $0.parentLineId }
            voci = righe.filter { $0.parentLineId == nil }
                .sorted { ($0.course, $0.createdAt, $0.itemName) < ($1.course, $1.createdAt, $1.itemName) }
                .map { Voce(riga: $0, scelte: scelte[$0.id] ?? []) }
            caricata = true
        } catch {
            avviso = String(localized: "Righe non caricate: \(error.displayMessage)")
        }
        if let tavoli = try? await floor.openTables() {
            destinazioni = tavoli
                .filter { !$0.isCounter && $0.tableId != tavolo.tableId }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// Toglie dei pezzi da una riga e avvisa i reparti che li stavano facendo.
    @discardableResult
    func storna(_ voce: Voce, quantita: Int, motivo: String) async -> Bool {
        let motivo = motivo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !motivo.isEmpty, (1...voce.riga.quantity).contains(quantita) else { return false }
        guard await inizia() else { return false }
        defer { inCorso = false }

        do {
            try await register.voidLine(voce.riga.id, quantity: quantita, reason: motivo)
        } catch {
            avviso = Self.rifiuto(error, altrimenti: String(localized: """
                Storno rifiutato: il conto è già incassato (serve un reso), lo sconto supera \
                quello che resta, oppure la riga è cambiata.
                """))
            await carica()
            return false
        }
        let mancati = await carta.stampa(cartaStorno(voce, quantita: quantita))
        conferma = String(localized: "Stornato: \(quantita)x \(voce.riga.itemName).")
        avvisaReparti(mancati)
        await carica()
        return true
    }

    /// «Via i secondi»: la portata parte, e i reparti che la cucinano lo leggono
    /// anche su carta.
    @discardableResult
    func chiama(portata: Int) async -> Bool {
        guard let orderID = tavolo.orderId else { return false }
        guard await inizia() else { return false }
        defer { inCorso = false }

        let partite: [EMCoreDomain.OrderLine]
        do {
            partite = try await register.fireCourse(orderID: orderID, course: portata)
        } catch {
            avviso = Self.rifiuto(error, altrimenti: String(
                localized: "Portata non chiamata: il conto non è più aperto."))
            await carica()
            return false
        }
        if partite.isEmpty {
            // Il server ha già fatto partire tutto: la carta è uscita da chi ha
            // chiamato per primo, e una seconda farebbe cucinare due volte.
            conferma = String(localized: "Portata già chiamata da un'altra postazione.")
        } else {
            let mancati = await carta.stampa(cartaChiamata(portata, partite))
            conferma = String(localized: "Chiamata: \(Self.nome(portata: portata)).")
            avvisaReparti(mancati)
        }
        await carica()
        return true
    }

    nonisolated static func nome(portata: Int) -> String {
        portata == 3
            ? String(localized: "Dessert")
            : String(localized: "\(portata)ª portata")
    }

    /// Porta il conto su un altro tavolo. Se è occupato i due conti diventano
    /// uno: la vista lo ha già chiesto, e il server rifiuta se nel frattempo
    /// quel tavolo è cambiato.
    @discardableResult
    func sposta(su destinazione: TableStatus) async -> Bool {
        guard let orderID = tavolo.orderId else { return false }
        guard await inizia() else { return false }
        defer { inCorso = false }

        do {
            _ = try await register.moveOrder(
                orderID, toTable: destinazione.tableId, merging: destinazione.occupied)
        } catch {
            avviso = Self.rifiuto(error, altrimenti: destinazione.occupied
                ? String(localized: """
                    Conti non uniti: se questo ha già incassi o uno sconto non si può unire, \
                    oppure uno dei due tavoli è cambiato.
                    """)
                : String(localized: "Conto non spostato: uno dei due tavoli è cambiato."))
            await carica()
            return false
        }
        let mancati = await carta.stampa(cartaSpostamento(a: destinazione))
        conferma = destinazione.occupied
            ? String(localized: "Tavolo \(tavolo.name) unito al tavolo \(destinazione.name).")
            : String(localized: "Tavolo \(tavolo.name) spostato al tavolo \(destinazione.name).")
        avvisaReparti(mancati)
        return true
    }

    /// Con una comanda ancora in coda il conto non si tocca: una volta spostato
    /// il tavolo, quella comanda finirebbe su un conto nuovo o verrebbe
    /// rifiutata.
    private func inizia() async -> Bool {
        guard !inCorso else { return false }
        inCorso = true
        avviso = nil
        conferma = nil
        guard await inCoda() == 0 else {
            avviso = String(localized: """
                Ci sono comande in attesa della rete: chiamate, storni e spostamenti si fanno \
                quando sono partite.
                """)
            inCorso = false
            return false
        }
        return true
    }

    private func avvisaReparti(_ mancati: [String]) {
        guard !mancati.isEmpty else { return }
        avviso = String(localized: "Fatto, ma non è uscita la carta: avvisa a voce \(mancati.joined(separator: ", ")).")
    }

    private static func rifiuto(_ error: AdminDataFailure, altrimenti: String) -> String {
        switch error {
        // Il permesso e il turno hanno già il loro messaggio.
        case .rejected("forbidden"): error.displayMessage
        case .rejected: altrimenti
        default: error.displayMessage
        }
    }

    // MARK: - La carta

    private var firma: String {
        "\(staff.name) · \(SalaFlowModel.hhmm(now(), timeZone: .current))"
    }

    /// Un biglietto per reparto. Chi ha già servito il piatto non ha niente da
    /// fermare; le scelte di un menù seguono in proporzione.
    private func cartaStorno(_ voce: Voce, quantita: Int) -> [OrderPrintTicket] {
        let tolte = ([voce.riga] + voce.scelte).filter { $0.status != .servita }
        return Dictionary(grouping: tolte, by: \.department)
            .sorted { $0.key < $1.key }
            .map { department, righe in
                OrderPrintTicket(
                    department: department,
                    title: "STORNO TAVOLO \(tavolo.name)",
                    subtitle: firma,
                    lines: righe.map {
                        .init(text: $0.itemName,
                              quantity: $0.quantity * quantita / voce.riga.quantity,
                              emphasis: .big)
                    }
                )
            }
    }

    private func cartaChiamata(
        _ portata: Int, _ partite: [EMCoreDomain.OrderLine]
    ) -> [OrderPrintTicket] {
        Dictionary(grouping: partite, by: \.department)
            .sorted { $0.key < $1.key }
            .map { department, righe in
                OrderPrintTicket(
                    department: department,
                    title: "VIA \(OrderPrintBuilder.courseTitle(portata)) TAVOLO \(tavolo.name)",
                    subtitle: firma,
                    lines: righe.sorted { ($0.course, $0.itemName) < ($1.course, $1.itemName) }
                        .flatMap { riga in
                            [OrderPrintTicket.Line(
                                text: riga.itemName, quantity: riga.quantity, emphasis: .big)]
                                + riga.variants.map { .init(text: $0.name, indented: true) }
                                + (riga.note.map { [.init(text: $0, indented: true)] } ?? [])
                        }
                )
            }
    }

    private func cartaSpostamento(a destinazione: TableStatus) -> [OrderPrintTicket] {
        let inLavorazione = voci.flatMap { [$0.riga] + $0.scelte }.filter { $0.status != .servita }
        return Set(inLavorazione.map(\.department)).sorted().map { department in
            OrderPrintTicket(
                department: department,
                title: "TAVOLO \(tavolo.name) ORA \(destinazione.name)",
                subtitle: firma,
                lines: [.init(text: "Portare al tavolo \(destinazione.name)", emphasis: .big)]
            )
        }
    }
}
