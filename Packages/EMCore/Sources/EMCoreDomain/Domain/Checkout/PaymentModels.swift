public import Foundation

/// Come il cliente ha pagato, sull'ordine.
///
/// Il suffisso c'è perché `EMFiscalIT` possiede già un `PaymentMethod`, e sono
/// due cose diverse: qui è il gesto operativo — il cassiere ha preso contanti,
/// carta o buoni — là è la categoria che la legge impone al documento
/// commerciale. La cassa importa entrambi i pacchetti, quindi i due nomi si
/// incontrano e uno dei due deve distinguersi.
public enum PaymentMethodDB: String, Codable, Sendable, CaseIterable {
    case contanti, pos, altro
    /// Buono pasto (ticket restaurant). Non è contante — non dà resto — e non è
    /// elettronico: si incassa dall'emittente, e per farlo bisogna saper dire
    /// quanti se ne sono presi.
    case buonoPasto = "buono_pasto"
}

/// Un pagamento registrato su un ordine: metodo, importo, e i riferimenti che
/// rendono l'incasso tracciabile (transazione POS, numero documento fiscale).
public struct Payment: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// L'``Order`` incassato.
    public let orderId: UUID
    /// Come è stato pagato.
    public let method: PaymentMethodDB
    /// La quota saldata con questo pagamento, in centesimi.
    public let amountCents: Int
    /// Il riferimento della transazione POS, se elettronico.
    public let posReference: String?
    /// Il numero del documento fiscale, quando battuto.
    public let fiscalDocument: String?
    /// Il cliente loyalty, se associato (Piano 7).
    public let customerId: UUID?
    /// Chi ha incassato.
    public let staffId: UUID?
    public let createdAt: Date

    public init(id: UUID, orderId: UUID, method: PaymentMethodDB, amountCents: Int,
                posReference: String?, fiscalDocument: String?, customerId: UUID?,
                staffId: UUID?, createdAt: Date) {
        self.id = id
        self.orderId = orderId
        self.method = method
        self.amountCents = amountCents
        self.posReference = posReference
        self.fiscalDocument = fiscalDocument
        self.customerId = customerId
        self.staffId = staffId
        self.createdAt = createdAt
    }

}
