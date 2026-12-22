import Foundation
import EMCore
import EMCoreDomain

// MARK: - Prima nota

/// La prima nota posseduta dall'app: fondo, movimenti, quadratura, cassetto.
///
/// Solo da una postazione cassa o admin: alle altre il database risponde no.
protocol PrimaNotaData: Sendable {
    /// La cassa aperta; `nil` se è chiusa.
    func sessione() async throws(AdminDataFailure) -> CashSession?
    /// Quanto dovrebbe esserci; `nil` se la cassa è chiusa.
    func totali() async throws(AdminDataFailure) -> CashSessionTotals?
    func movimenti(sessionID: UUID) async throws(AdminDataFailure) -> [CashMovement]
    /// Le ultime sessioni, dalla più recente.
    func recenti() async throws(AdminDataFailure) -> [CashSession]
    func apri(fondoCents: Int) async throws(AdminDataFailure)
    func registra(
        _ tipo: CashMovement.Kind, cents: Int, motivo: String
    ) async throws(AdminDataFailure)
    func chiudi(sessionID: UUID, conteggio: CashCount) async throws(AdminDataFailure)
    /// Scrive nel registro delle azioni chi ha aperto il cassetto.
    func annotaCassetto(motivo: String?) async throws(AdminDataFailure)
}

struct EMCorePrimaNotaData: PrimaNotaData {
    let cassa: CashRegister

    func sessione() async throws(AdminDataFailure) -> CashSession? {
        try await admin { try await cassa.openSession() }
    }

    func totali() async throws(AdminDataFailure) -> CashSessionTotals? {
        try await admin { try await cassa.totals() }
    }

    func movimenti(sessionID: UUID) async throws(AdminDataFailure) -> [CashMovement] {
        try await admin { try await cassa.movements(sessionId: sessionID) }
    }

    func recenti() async throws(AdminDataFailure) -> [CashSession] {
        try await admin { try await cassa.recentSessions() }
    }

    func apri(fondoCents: Int) async throws(AdminDataFailure) {
        _ = try await admin { try await cassa.open(floatCents: fondoCents) }
    }

    func registra(
        _ tipo: CashMovement.Kind, cents: Int, motivo: String
    ) async throws(AdminDataFailure) {
        _ = try await admin {
            try await cassa.recordMovement(kind: tipo, amountCents: cents, reason: motivo)
        }
    }

    func chiudi(sessionID: UUID, conteggio: CashCount) async throws(AdminDataFailure) {
        _ = try await admin { try await cassa.close(sessionId: sessionID, count: conteggio) }
    }

    func annotaCassetto(motivo: String?) async throws(AdminDataFailure) {
        try await admin { try await cassa.logDrawerOpening(reason: motivo) }
    }
}

// MARK: - Preconto

/// Quello che serve per portare il preconto al tavolo.
protocol PrecontoData: Sendable {
    func conto(orderID: UUID) async throws(AdminDataFailure) -> OrderBill
    /// Segna sulla mappa che il tavolo ha chiesto il conto.
    func segnaChiesto(orderID: UUID) async throws(AdminDataFailure)
    func impostazioni() async throws(AdminDataFailure) -> VenueSettings
    /// Solo l'admin.
    func salva(_ impostazioni: VenueSettings) async throws(AdminDataFailure)
}

struct EMCorePrecontoData: PrecontoData {
    let orders: Orders
    let venue: Venue

    func conto(orderID: UUID) async throws(AdminDataFailure) -> OrderBill {
        try await admin { try await orders.bill(orderID: orderID) }
    }

    func segnaChiesto(orderID: UUID) async throws(AdminDataFailure) {
        _ = try await admin { try await orders.requestBill(orderId: orderID) }
    }

    func impostazioni() async throws(AdminDataFailure) -> VenueSettings {
        try await admin { try await venue.settings() }
    }

    func salva(_ impostazioni: VenueSettings) async throws(AdminDataFailure) {
        try await admin { try await venue.save(impostazioni) }
    }
}

// MARK: - Da regolarizzare

/// Le vendite che non hanno ancora un documento commerciale.
protocol RegolarizzazioneData: Sendable {
    /// Quelle chiuse con il registratore fermo, dalla più vecchia.
    func inEmergenza() async throws(AdminDataFailure) -> [FiscalDocument]
    /// I conti incassati di cui non risulta nessun documento.
    func senzaDocumento(from: Date, to: Date) async throws(AdminDataFailure) -> [UnfiscalizedOrder]
    func regolarizza(documentID: UUID, riferimento: String) async throws(AdminDataFailure)
}

struct EMCoreRegolarizzazioneData: RegolarizzazioneData {
    let ledger: CheckoutLedger

    func inEmergenza() async throws(AdminDataFailure) -> [FiscalDocument] {
        try await admin { try await ledger.documentsToRegularize() }
    }

    func senzaDocumento(from: Date, to: Date) async throws(AdminDataFailure) -> [UnfiscalizedOrder] {
        try await admin { try await ledger.unfiscalizedOrders(from: from, to: to) }
    }

    func regolarizza(documentID: UUID, riferimento: String) async throws(AdminDataFailure) {
        try await admin { try await ledger.regularize(documentId: documentID, reference: riferimento) }
    }
}

#if DEBUG
/// Una cassa aperta a metà serata, per le preview e i test.
///
/// Classe con un lock: aprire, muovere e chiudere si devono vedere dopo.
final class PreviewPrimaNotaData: PrimaNotaData, @unchecked Sendable {
    private let lock = NSLock()
    private var aperta: CashSession?
    private var mosse: [CashMovement] = []
    private var chiuse: [CashSession] = []
    private var cassetto: [String?] = []
    private var attesi: CashSessionTotals
    let failure: AdminDataFailure?

    init(
        aperta: CashSession? = CashSession(id: UUID(), openedAt: Date(), openedBy: nil, floatCents: 10_000),
        attesi: CashSessionTotals = CashSessionTotals(
            floatCents: 10_000, cashCents: 25_000, expectedCashCents: 35_000,
            expectedPosCents: 48_000, expectedFiscalCents: 73_000),
        failure: AdminDataFailure? = nil
    ) {
        self.aperta = aperta
        self.attesi = attesi
        self.failure = failure
    }

    /// I motivi delle aperture del cassetto annotate finora.
    var apertureCassetto: [String?] { lock.withLock { cassetto } }

    func sessione() async throws(AdminDataFailure) -> CashSession? {
        if let failure { throw failure }
        return lock.withLock { aperta }
    }

    func totali() async throws(AdminDataFailure) -> CashSessionTotals? {
        if let failure { throw failure }
        return lock.withLock { aperta == nil ? nil : attesi }
    }

    func movimenti(sessionID: UUID) async throws(AdminDataFailure) -> [CashMovement] {
        if let failure { throw failure }
        return lock.withLock { mosse.filter { $0.sessionId == sessionID } }
    }

    func recenti() async throws(AdminDataFailure) -> [CashSession] {
        if let failure { throw failure }
        return lock.withLock { chiuse }
    }

    func apri(fondoCents: Int) async throws(AdminDataFailure) {
        if let failure { throw failure }
        lock.withLock {
            aperta = CashSession(id: UUID(), openedAt: Date(), openedBy: nil, floatCents: fondoCents)
        }
    }

    func registra(
        _ tipo: CashMovement.Kind, cents: Int, motivo: String
    ) async throws(AdminDataFailure) {
        if let failure { throw failure }
        lock.withLock {
            guard let aperta else { return }
            mosse.insert(CashMovement(id: UUID(), sessionId: aperta.id, kind: tipo, amountCents: cents,
                                      reason: motivo, staffId: nil, createdAt: Date()), at: 0)
        }
    }

    func chiudi(sessionID: UUID, conteggio: CashCount) async throws(AdminDataFailure) {
        if let failure { throw failure }
        lock.withLock {
            guard let sessione = aperta else { return }
            chiuse.insert(CashSession(
                id: sessione.id, openedAt: sessione.openedAt, openedBy: nil,
                floatCents: sessione.floatCents, closedAt: Date(),
                expectedCashCents: attesi.expectedCashCents, countedCashCents: conteggio.cashCents,
                expectedPosCents: attesi.expectedPosCents, countedPosCents: conteggio.posCents,
                expectedFiscalCents: attesi.expectedFiscalCents,
                countedFiscalCents: conteggio.fiscalCents,
                zNumber: conteggio.zNumber, note: conteggio.note), at: 0)
            aperta = nil
        }
    }

    func annotaCassetto(motivo: String?) async throws(AdminDataFailure) {
        if let failure { throw failure }
        lock.withLock { cassetto.append(motivo) }
    }
}

final class PreviewPrecontoData: PrecontoData, @unchecked Sendable {
    private let lock = NSLock()
    private var chiesti: [UUID] = []
    private var salvate: VenueSettings
    let bill: OrderBill?
    let failure: AdminDataFailure?

    init(
        bill: OrderBill? = nil,
        impostazioni: VenueSettings = VenueSettings(name: "Da Mario", billFooter: "Grazie!"),
        failure: AdminDataFailure? = nil
    ) {
        self.bill = bill
        salvate = impostazioni
        self.failure = failure
    }

    /// I conti segnati come «chiesti» finora.
    var contiChiesti: [UUID] { lock.withLock { chiesti } }

    func conto(orderID: UUID) async throws(AdminDataFailure) -> OrderBill {
        if let failure { throw failure }
        guard let bill else { throw .notFound("order") }
        return bill
    }

    func segnaChiesto(orderID: UUID) async throws(AdminDataFailure) {
        if let failure { throw failure }
        lock.withLock { chiesti.append(orderID) }
    }

    func impostazioni() async throws(AdminDataFailure) -> VenueSettings {
        if let failure { throw failure }
        return lock.withLock { salvate }
    }

    func salva(_ impostazioni: VenueSettings) async throws(AdminDataFailure) {
        if let failure { throw failure }
        lock.withLock { salvate = impostazioni }
    }
}

final class PreviewRegolarizzazioneData: RegolarizzazioneData, @unchecked Sendable {
    private let lock = NSLock()
    private var documenti: [FiscalDocument]
    let conti: [UnfiscalizedOrder]
    let failure: AdminDataFailure?

    init(
        documenti: [FiscalDocument] = [],
        conti: [UnfiscalizedOrder] = [],
        failure: AdminDataFailure? = nil
    ) {
        self.documenti = documenti
        self.conti = conti
        self.failure = failure
    }

    func inEmergenza() async throws(AdminDataFailure) -> [FiscalDocument] {
        if let failure { throw failure }
        return lock.withLock { documenti }
    }

    func senzaDocumento(from: Date, to: Date) async throws(AdminDataFailure) -> [UnfiscalizedOrder] {
        if let failure { throw failure }
        return conti
    }

    func regolarizza(documentID: UUID, riferimento: String) async throws(AdminDataFailure) {
        if let failure { throw failure }
        lock.withLock { documenti.removeAll { $0.id == documentID } }
    }
}
#endif
