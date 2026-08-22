public import Foundation

/// Un documento commerciale da battere su un registratore telematico.
///
/// Descrive *cosa* incassare — le righe di vendita e i pagamenti — in forma
/// indipendente dalla marca; è il driver ``FiscalDevice`` a tradurlo nel
/// protocollo del dispositivo. Gli importi sono sempre ``Money``, mai numeri a
/// virgola mobile.
public struct FiscalReceipt: Sendable, Equatable {
    /// Le righe di vendita del documento.
    public var lines: [Line]
    /// I pagamenti che saldano il documento; la loro somma dovrebbe pareggiare ``total``.
    public var payments: [Payment]
    /// Il documento che questo richiama, quando è il **saldo** di un
    /// corrispettivo prima non riscosso.
    ///
    /// Per le prestazioni di servizi — e la somministrazione di alimenti e
    /// bevande lo è — il momento impositivo IVA è il pagamento: alla
    /// riscossione va emesso un secondo documento commerciale che richiama gli
    /// estremi del primo (circolare AdE 3/E del 21/02/2020). `nil` per un
    /// documento normale, che è il caso di quasi tutti.
    public var reference: Reference?

    /// Gli estremi del documento richiamato.
    public struct Reference: Sendable, Equatable {
        /// Il numero del documento originale.
        public var documentNumber: String
        /// La data del documento originale.
        public var date: Date

        public init(documentNumber: String, date: Date) {
            self.documentNumber = documentNumber
            self.date = date
        }
    }

    /// Crea uno scontrino con le sue righe e i suoi pagamenti.
    /// - Parameter reference: Gli estremi del documento richiamato, quando
    ///   questo è il saldo di un corrispettivo non riscosso.
    public init(lines: [Line], payments: [Payment], reference: Reference? = nil) {
        self.lines = lines
        self.payments = payments
        self.reference = reference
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
    /// Buono pasto: sulla RT ha un descrittore proprio, distinto da contante ed
    /// elettronico.
    case buonoPasto
}

/// Un documento di reso: le righe restituite e il riferimento al documento che
/// rettifica.
///
/// Il riferimento non è un dettaglio di cortesia: un reso senza l'originale non
/// è un reso, è una vendita negativa — la RT lo rifiuta e l'Agenzia delle
/// Entrate anche. Per lo stesso motivo un reso non cancella niente: lo scontrino
/// di partenza resta emesso e trasmesso.
public struct FiscalRefund: Sendable, Equatable {
    /// Le righe restituite, con la quantità **resa** (non quella venduta).
    public var lines: [FiscalReceipt.Line]
    /// Il numero del documento originale.
    public var originalDocumentNumber: String
    /// La data del documento originale.
    public var originalDate: Date

    /// Crea un documento di reso.
    public init(lines: [FiscalReceipt.Line], originalDocumentNumber: String,
                originalDate: Date) {
        self.lines = lines
        self.originalDocumentNumber = originalDocumentNumber
        self.originalDate = originalDate
    }

    /// Il totale reso: la somma delle righe.
    public var total: Money { lines.reduce(Money.zero) { $0 + $1.total } }
}

/// Com'è andata l'ultima trasmissione telematica dei corrispettivi all'Agenzia
/// delle Entrate.
///
/// ``sconosciuto`` non è un ripiego: è la risposta corretta quando il
/// dispositivo non dice niente di interpretabile. Un badge «?» manda qualcuno a
/// controllare; un falso ``ok`` lascia scoprire il problema settimane dopo, che
/// è esattamente il guaio per cui questo tipo esiste.
public enum FiscalTransmission: String, Sendable, Equatable, CaseIterable {
    /// Il dispositivo non ha riportato un esito interpretabile.
    case sconosciuto
    /// L'ultimo invio è andato a buon fine.
    case ok
    /// L'ultimo invio è stato rifiutato o non è partito.
    case errore
}

/// L'esito di uno scontrino andato a buon fine.
///
/// Restituito da ``FiscalDevice/receipt(_:)``: senza il ``documentNumber`` un
/// incasso non è tracciabile, perciò il driver preferisce sollevare un errore
/// piuttosto che restituire un esito senza numero.
public struct FiscalOutcome: Sendable, Equatable {
    /// Il numero di documento assegnato dal registratore telematico.
    public var documentNumber: String
    /// Il numero dell'ultimo rapporto Z, se la RT lo riporta.
    public var zNumber: String?
    /// L'esito dell'ultima trasmissione telematica, se il dispositivo lo riporta.
    public var transmission: FiscalTransmission
    /// Il dettaglio dell'esito (codice, data), da mostrare a chi deve capire
    /// cosa è andato storto.
    public var transmissionDetail: String?
    /// La risposta del dispositivo per intero, da conservare nel registro:
    /// quando si discute con l'assistenza è l'unica cosa che conta.
    public var rawResponse: String?

    /// Crea l'esito con il numero di documento e, se disponibili, il numero Z e
    /// l'esito di trasmissione.
    ///
    /// I tre parametri della trasmissione hanno un default perché la gran parte
    /// dei chiamanti batte uno scontrino e basta: chi non sa niente dell'invio
    /// telematico dichiara `sconosciuto` senza doverlo scrivere.
    public init(documentNumber: String, zNumber: String? = nil,
                transmission: FiscalTransmission = .sconosciuto,
                transmissionDetail: String? = nil, rawResponse: String? = nil) {
        self.documentNumber = documentNumber
        self.zNumber = zNumber
        self.transmission = transmission
        self.transmissionDetail = transmissionDetail
        self.rawResponse = rawResponse
    }
}

/// L'esito di un pagamento richiesto a un ``PaymentDevice``.
public enum PaymentOutcome: Sendable, Equatable {
    /// Pagamento approvato; la stringa associata è il riferimento della transazione.
    case approved(reference: String)
    /// Pagamento rifiutato; la stringa associata ne spiega il motivo.
    case declined(reason: String)
    /// Pagamento annullato dall'operatore o dal cliente.
    case cancelled
}
