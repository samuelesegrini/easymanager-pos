public import Foundation

/// Un importo mandato al POS, annotato prima di mandarlo (`00041`).
///
/// Finché è aperto il conto è fermo per tutte le postazioni: il cliente può aver
/// già pagato.
public struct PosAttempt: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let orderId: UUID
    public let amountCents: Int
    /// Il terminale, come lo identifica il driver.
    public let terminal: String
    public let status: PosAttemptStatus
    /// Il riferimento, se il terminale ha approvato.
    public let reference: String?
    public let detail: String?
    public let startedAt: Date

    public init(id: UUID, orderId: UUID, amountCents: Int, terminal: String,
                status: PosAttemptStatus, reference: String?, detail: String?, startedAt: Date) {
        self.id = id
        self.orderId = orderId
        self.amountCents = amountCents
        self.terminal = terminal
        self.status = status
        self.reference = reference
        self.detail = detail
        self.startedAt = startedAt
    }
}

/// Com'è finito, o a che punto è, un ``PosAttempt``.
public enum PosAttemptStatus: String, Codable, Sendable, CaseIterable {
    case inCorso = "in_corso"
    case incerto, approvato, negato, annullato
    /// Il terminale non ha mai ricevuto l'importo.
    case nonInviato = "non_inviato"
    /// Una persona ha verificato che il cliente non ha pagato.
    case nonPagato = "non_pagato"

    /// Non se ne conosce ancora l'esito.
    public var isOpen: Bool { self == .inCorso || self == .incerto }
}
