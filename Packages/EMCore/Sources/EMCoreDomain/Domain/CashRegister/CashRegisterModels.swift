public import Foundation

/// Una giornata di cassa: dall'apertura con il fondo alla quadratura
/// (`cash_sessions`, migrazione `00044`).
///
/// I numeri attesi si congelano alla chiusura: una quadratura firmata non cambia
/// se il giorno dopo si corregge un conto della sera prima.
public struct CashSession: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let openedAt: Date
    public let openedBy: UUID?
    /// Il contante messo nel cassetto all'apertura.
    public let floatCents: Int
    /// `nil` finché la cassa è aperta.
    public let closedAt: Date?
    /// Chi ha contato.
    public let closedBy: UUID?
    public let expectedCashCents: Int?
    public let countedCashCents: Int?
    public let expectedPosCents: Int?
    public let countedPosCents: Int?
    public let expectedFiscalCents: Int?
    public let countedFiscalCents: Int?
    /// Il numero della chiusura Z con cui si è confrontato il fiscale.
    public let zNumber: String?
    public let note: String?

    public init(id: UUID, openedAt: Date, openedBy: UUID?, floatCents: Int,
                closedAt: Date? = nil, closedBy: UUID? = nil,
                expectedCashCents: Int? = nil, countedCashCents: Int? = nil,
                expectedPosCents: Int? = nil, countedPosCents: Int? = nil,
                expectedFiscalCents: Int? = nil, countedFiscalCents: Int? = nil,
                zNumber: String? = nil, note: String? = nil) {
        self.id = id
        self.openedAt = openedAt
        self.openedBy = openedBy
        self.floatCents = floatCents
        self.closedAt = closedAt
        self.closedBy = closedBy
        self.expectedCashCents = expectedCashCents
        self.countedCashCents = countedCashCents
        self.expectedPosCents = expectedPosCents
        self.countedPosCents = countedPosCents
        self.expectedFiscalCents = expectedFiscalCents
        self.countedFiscalCents = countedFiscalCents
        self.zNumber = zNumber
        self.note = note
    }

    /// Contato meno atteso: negativo se manca denaro. `nil` se non si è contato.
    public var cashDifferenceCents: Int? { Self.difference(countedCashCents, expectedCashCents) }
    public var posDifferenceCents: Int? { Self.difference(countedPosCents, expectedPosCents) }
    public var fiscalDifferenceCents: Int? { Self.difference(countedFiscalCents, expectedFiscalCents) }

    private static func difference(_ counted: Int?, _ expected: Int?) -> Int? {
        guard let counted, let expected else { return nil }
        return counted - expected
    }
}

/// Denaro entrato o uscito dal cassetto senza una vendita.
public struct CashMovement: Codable, Sendable, Identifiable, Equatable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Identifiable {
        case versamento, prelievo

        public var id: Self { self }
    }

    public let id: UUID
    public let sessionId: UUID
    public let kind: Kind
    /// Sempre positivo: il verso lo dice ``kind``.
    public let amountCents: Int
    public let reason: String
    public let staffId: UUID?
    public let createdAt: Date

    public init(id: UUID, sessionId: UUID, kind: Kind, amountCents: Int, reason: String,
                staffId: UUID?, createdAt: Date) {
        self.id = id
        self.sessionId = sessionId
        self.kind = kind
        self.amountCents = amountCents
        self.reason = reason
        self.staffId = staffId
        self.createdAt = createdAt
    }
}

/// Quanto dovrebbe esserci, calcolato dal database.
public struct CashSessionTotals: Decodable, Sendable, Equatable {
    public let floatCents: Int
    public let cashCents: Int
    public let cashRefundsCents: Int
    public let depositsCents: Int
    public let withdrawalsCents: Int
    /// Fondo, più incassi e versamenti, meno rimborsi e prelievi.
    public let expectedCashCents: Int
    /// Incassi con carta meno rimborsi su carta.
    public let expectedPosCents: Int
    /// Scontrini meno resi: quello che deve dire la chiusura Z.
    public let expectedFiscalCents: Int
    /// Venduto chiuso con la RT ferma: non è nella chiusura Z.
    public let emergencyCents: Int
    /// Pagamenti con carta dall'esito ancora incerto: finché ce n'è uno la
    /// cassa non si chiude.
    public let pendingCardPayments: Int

    public init(floatCents: Int, cashCents: Int, cashRefundsCents: Int = 0,
                depositsCents: Int = 0, withdrawalsCents: Int = 0, expectedCashCents: Int,
                expectedPosCents: Int, expectedFiscalCents: Int, emergencyCents: Int = 0,
                pendingCardPayments: Int = 0) {
        self.floatCents = floatCents
        self.cashCents = cashCents
        self.cashRefundsCents = cashRefundsCents
        self.depositsCents = depositsCents
        self.withdrawalsCents = withdrawalsCents
        self.expectedCashCents = expectedCashCents
        self.expectedPosCents = expectedPosCents
        self.expectedFiscalCents = expectedFiscalCents
        self.emergencyCents = emergencyCents
        self.pendingCardPayments = pendingCardPayments
    }

    private enum CodingKeys: String, CodingKey {
        case floatCents = "fondoCents", cashCents = "contantiCents"
        case cashRefundsCents = "resiContantiCents", depositsCents = "versamentiCents"
        case withdrawalsCents = "prelieviCents", expectedCashCents = "contanteAttesoCents"
        case expectedPosCents = "posAttesoCents", expectedFiscalCents = "fiscaleAttesoCents"
        case emergencyCents = "emergenzaCents", pendingCardPayments = "posDaVerificare"
    }
}

/// Quello che si è contato a fine serata.
public struct CashCount: Sendable, Equatable {
    public var cashCents: Int
    /// Il totale stampato dal POS; `nil` se non si è controllato.
    public var posCents: Int?
    /// Il totale della chiusura Z; `nil` se non si è controllato.
    public var fiscalCents: Int?
    public var zNumber: String?
    public var note: String?

    public init(cashCents: Int, posCents: Int? = nil, fiscalCents: Int? = nil,
                zNumber: String? = nil, note: String? = nil) {
        self.cashCents = cashCents
        self.posCents = posCents
        self.fiscalCents = fiscalCents
        self.zNumber = zNumber
        self.note = note
    }
}
