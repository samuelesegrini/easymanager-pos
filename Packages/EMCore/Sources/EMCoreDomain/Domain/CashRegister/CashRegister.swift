public import Foundation

package protocol CashRegisterBackend: Sendable {
    func openSession() async throws(EMCoreError) -> CashSession?
    func recentSessions(limit: Int) async throws(EMCoreError) -> [CashSession]
    func movements(sessionId: UUID) async throws(EMCoreError) -> [CashMovement]
    func totals() async throws(EMCoreError) -> CashSessionTotals?
    func open(floatCents: Int) async throws(EMCoreError) -> UUID
    func recordMovement(
        kind: CashMovement.Kind, amountCents: Int, reason: String
    ) async throws(EMCoreError) -> UUID
    func close(sessionId: UUID, count: CashCount) async throws(EMCoreError) -> CashSessionTotals
    func logDrawerOpening(reason: String?) async throws(EMCoreError)
}

/// La prima nota: fondo, versamenti, prelievi e quadratura serale.
///
/// Solo per le postazioni cassa e admin: il confine è nel database, che alle
/// altre risponde `42501` o non mostra righe.
public struct CashRegister: Sendable {
    private let backend: any CashRegisterBackend

    package init(backend: any CashRegisterBackend) {
        self.backend = backend
    }

    /// La sessione aperta; `nil` se la cassa è chiusa.
    public func openSession() async throws(EMCoreError) -> CashSession? {
        try await backend.openSession()
    }

    /// Le ultime sessioni, dalla più recente.
    public func recentSessions(limit: Int = 30) async throws(EMCoreError) -> [CashSession] {
        try await backend.recentSessions(limit: limit)
    }

    public func movements(sessionId: UUID) async throws(EMCoreError) -> [CashMovement] {
        try await backend.movements(sessionId: sessionId)
    }

    /// I numeri attesi della sessione aperta; `nil` se la cassa è chiusa.
    public func totals() async throws(EMCoreError) -> CashSessionTotals? {
        try await backend.totals()
    }

    /// Apre la cassa. Fallisce con ``EMCoreError/conflict(_:)`` se è già aperta.
    @discardableResult
    public func open(floatCents: Int) async throws(EMCoreError) -> UUID {
        try await backend.open(floatCents: floatCents)
    }

    @discardableResult
    public func recordMovement(
        kind: CashMovement.Kind, amountCents: Int, reason: String
    ) async throws(EMCoreError) -> UUID {
        try await backend.recordMovement(kind: kind, amountCents: amountCents, reason: reason)
    }

    /// Chiude la cassa con quello che si è contato e restituisce l'atteso.
    ///
    /// Con un pagamento con carta ancora da verificare il database rifiuta
    /// (`55006`): il totale del POS sarebbe sbagliato di quella cifra.
    @discardableResult
    public func close(
        sessionId: UUID, count: CashCount
    ) async throws(EMCoreError) -> CashSessionTotals {
        try await backend.close(sessionId: sessionId, count: count)
    }

    /// Scrive nel registro delle azioni che il cassetto è stato aperto.
    public func logDrawerOpening(reason: String?) async throws(EMCoreError) {
        try await backend.logDrawerOpening(reason: reason)
    }
}
