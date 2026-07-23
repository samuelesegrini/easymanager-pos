import Foundation

/// Un documento commerciale da battere su un registratore telematico.
///
/// Descrive *cosa* incassare — le righe di vendita e i pagamenti — in forma
/// indipendente dalla marca; è il driver ``FiscalRegister`` a tradurlo nel
/// protocollo del dispositivo. Gli importi sono sempre ``Money``, mai numeri a
/// virgola mobile.
public struct FiscalReceipt: Sendable, Equatable {
    /// Le righe di vendita del documento.
    public var lines: [Line]
    /// I pagamenti che saldano il documento; la loro somma dovrebbe pareggiare ``total``.
    public var payments: [Payment]

    /// Crea uno scontrino con le sue righe e i suoi pagamenti.
    public init(lines: [Line], payments: [Payment]) {
        self.lines = lines
        self.payments = payments
    }

    /// Una riga di vendita: un prodotto, la quantità e il prezzo unitario.
    public struct Line: Sendable, Equatable {
        /// La descrizione del prodotto stampata sullo scontrino.
        public var description: String
        /// Il numero di unità vendute.
        public var quantity: Int
        /// Il prezzo di una singola unità.
        public var unitPrice: Money
        /// Reparto fiscale della RT: rappresenta l'aliquota IVA configurata sul
        /// dispositivo. NON è il reparto di produzione (cucina/pizzeria/bar).
        public var department: Int

        public init(description: String, quantity: Int, unitPrice: Money, department: Int) {
            self.description = description
            self.quantity = quantity
            self.unitPrice = unitPrice
            self.department = department
        }

        /// Il totale della riga: prezzo unitario per quantità.
        public var total: Money { Money(cents: unitPrice.cents * quantity) }
    }

    /// Un pagamento che salda (in tutto o in parte) lo scontrino.
    public struct Payment: Sendable, Equatable {
        /// Come è stato pagato l'importo.
        public var method: PaymentMethod
        /// La quota saldata con questo metodo.
        public var amount: Money

        /// Crea un pagamento con il suo metodo e il suo importo.
        public init(method: PaymentMethod, amount: Money) {
            self.method = method
            self.amount = amount
        }
    }

    /// Il totale del documento: la somma dei totali di riga.
    public var total: Money { lines.reduce(Money.zero) { $0 + $1.total } }
}

/// Il metodo con cui è stato saldato un ``FiscalReceipt/Payment``.
public enum PaymentMethod: String, Sendable, Equatable, CaseIterable {
    /// Pagamento in contanti.
    case contanti
    /// Pagamento con carta o altro strumento elettronico.
    case elettronico
    /// Importo non riscosso (per esempio addebitato o offerto).
    case nonRiscosso
}

/// L'esito di uno scontrino andato a buon fine.
///
/// Restituito da ``FiscalRegister/receipt(_:)``: senza il ``documentNumber`` un
/// incasso non è tracciabile, perciò il driver preferisce sollevare un errore
/// piuttosto che restituire un esito senza numero.
public struct FiscalOutcome: Sendable, Equatable {
    /// Il numero di documento assegnato dal registratore telematico.
    public var documentNumber: String
    /// Il numero dell'ultimo rapporto Z, se la RT lo riporta.
    public var zNumber: String?

    /// Crea l'esito con il numero di documento e, se disponibile, il numero Z.
    public init(documentNumber: String, zNumber: String? = nil) {
        self.documentNumber = documentNumber
        self.zNumber = zNumber
    }
}

/// L'esito di un pagamento richiesto a un ``PaymentTerminal``.
public enum PaymentOutcome: Sendable, Equatable {
    /// Pagamento approvato; la stringa associata è il riferimento della transazione.
    case approved(reference: String)
    /// Pagamento rifiutato; la stringa associata ne spiega il motivo.
    case declined(reason: String)
    /// Pagamento annullato dall'operatore o dal cliente.
    case cancelled
}
