import Foundation

/// Documento non fiscale da mandare a un dispositivo di stampa.
///
/// Descrive cosa stampare, non come. Il driver ``PrintDevice`` traduce il documento
/// nel protocollo della marca concreta, preservando il modello applicativo da XML,
/// ESC/POS, layout proprietari e dettagli di connessione.
public struct PrintDocument: Sendable, Equatable {
    /// Intestazione principale, stampata con priorita' visiva dal driver.
    public var title: String
    /// Riga secondaria opzionale sotto il titolo.
    public var subtitle: String?
    /// Corpo del documento, riga per riga.
    public var lines: [Line]
    /// Indica se il driver deve tagliare la carta al termine della stampa.
    public var cutAtEnd: Bool

    /// Crea un documento non fiscale stampabile.
    ///
    /// - Parameters:
    ///   - title: Titolo operativo, per esempio reparto o numero tavolo.
    ///   - subtitle: Informazione secondaria opzionale.
    ///   - lines: Righe del corpo nel loro ordine di stampa.
    ///   - cutAtEnd: `true` per chiedere il taglio carta al driver.
    public init(title: String, subtitle: String? = nil, lines: [Line], cutAtEnd: Bool = true) {
        self.title = title
        self.subtitle = subtitle
        self.lines = lines
        self.cutAtEnd = cutAtEnd
    }

    /// Una riga del corpo di un ``PrintDocument``.
    public struct Line: Sendable, Equatable {
        /// Testo da stampare sulla riga.
        public var text: String
        /// Quantita' opzionale stampata a sinistra del testo.
        public var quantity: Int?
        /// Risalto tipografico richiesto al driver.
        public var emphasis: Emphasis
        /// `true` quando la riga rappresenta una variante, nota o sotto-voce.
        public var indented: Bool

        /// Crea una riga stampabile.
        ///
        /// - Parameters:
        ///   - text: Testo della riga.
        ///   - quantity: Quantita' opzionale associata alla riga.
        ///   - emphasis: Risalto tipografico richiesto.
        ///   - indented: `true` per chiedere un rientro visivo.
        public init(text: String, quantity: Int? = nil, emphasis: Emphasis = .normal, indented: Bool = false) {
            self.text = text
            self.quantity = quantity
            self.emphasis = emphasis
            self.indented = indented
        }
    }

    /// Risalto tipografico di una ``Line``.
    ///
    /// I driver possono mappare questi valori alle capacita' reali del dispositivo.
    /// Se un formato non esiste, devono degradare in modo leggibile invece di fallire.
    public enum Emphasis: Sendable, Equatable {
        /// Testo con dimensione e peso standard.
        case normal
        /// Testo evidenziato per piatti principali o separatori operativi.
        case big
        /// Testo secondario per note, varianti o metadati.
        case small
    }
}
