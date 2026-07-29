import Foundation

/// Una riga di un ordine arrivato da un canale esterno.
///
/// Il piatto è identificato dal **codice del portale**, non dall'id locale: la
/// traduzione la fa il database (`external_menu_map`), che è l'unico posto dove
/// quella corrispondenza è verificabile.
public struct ExternalOrderLine: Sendable, Equatable, Codable {
    /// Il codice del piatto secondo il portale.
    public let externalItemRef: String
    public let quantity: Int
    /// Una nota del cliente ("senza cipolla"), se c'è.
    public let note: String?

    public init(externalItemRef: String, quantity: Int, note: String? = nil) {
        self.externalItemRef = externalItemRef
        self.quantity = quantity
        self.note = note
    }
}

/// Un ordine consegnato da un portale delivery, già tradotto nel nostro dominio.
public struct ExternalOrder: Sendable, Equatable, Codable {
    /// Il canale di provenienza (`deliverect`…).
    public let source: String
    /// L'identificativo dell'ordine secondo il portale: è ciò che rende l'import
    /// idempotente quando il portale riprova.
    public let externalRef: String
    /// Il nome del cliente, se il portale lo passa.
    public let customerName: String?
    /// Il numero di persone; per il delivery vale 1 se non dichiarato.
    public let covers: Int
    public let lines: [ExternalOrderLine]
    /// Quando l'ordine va preparato, se è programmato; `nil` se è immediato.
    public let scheduledAt: Date?

    public init(source: String, externalRef: String, customerName: String?,
                covers: Int, lines: [ExternalOrderLine], scheduledAt: Date? = nil) {
        self.source = source
        self.externalRef = externalRef
        self.customerName = customerName
        self.covers = covers
        self.lines = lines
        self.scheduledAt = scheduledAt
    }
}

/// Una prenotazione arrivata da un portale.
///
/// Non porta un tavolo, di proposito: un portale non conosce la sala. Lo assegna
/// la cassa dall'agenda, dove il vincolo anti-sovrapposizione può fare il suo lavoro.
public struct ExternalReservation: Sendable, Equatable, Codable {
    public let source: String
    public let externalRef: String
    public let customerName: String
    public let phone: String?
    public let startsAt: Date
    public let endsAt: Date
    public let covers: Int
    public let note: String?

    public init(source: String, externalRef: String, customerName: String, phone: String?,
                startsAt: Date, endsAt: Date, covers: Int, note: String? = nil) {
        self.source = source
        self.externalRef = externalRef
        self.customerName = customerName
        self.phone = phone
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.covers = covers
        self.note = note
    }
}

/// Lo stato che il locale rimanda al portale delivery.
public enum ExternalOrderState: String, Sendable, Equatable, CaseIterable, Codable {
    /// Ordine accettato: la cucina lo prepara.
    case accepted
    /// Ordine rifiutato (chiuso, ingrediente finito).
    case rejected
    /// Pronto per il ritiro del rider.
    case ready
}
