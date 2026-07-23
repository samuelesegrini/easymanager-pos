import Foundation

/// Una comanda o un preconto da mandare a una stampante termica non fiscale.
///
/// Descrive *cosa* stampare, non come: l'impaginazione nel dialetto della marca
/// è affare del driver ``ReceiptPrinter``. Nel pacchetto `OrderTaking` le comande
/// di reparto si costruiscono con `OrderPrintBuilder`.
public struct PrintJob: Sendable, Equatable {
    /// L'intestazione, stampata in grande (per esempio `"TAVOLO 12"`).
    public var title: String
    /// Una riga secondaria sotto il titolo (per esempio cameriere e orario).
    public var subtitle: String?
    /// Il corpo del documento, riga per riga.
    public var lines: [Line]
    /// Se tagliare la carta al termine della stampa.
    public var cutAtEnd: Bool

    /// Crea un documento di stampa.
    /// - Parameters:
    ///   - title: L'intestazione in grande.
    ///   - subtitle: Una riga secondaria opzionale sotto il titolo.
    ///   - lines: Il corpo del documento.
    ///   - cutAtEnd: Se tagliare la carta alla fine; `true` di default.
    public init(title: String, subtitle: String? = nil,
                lines: [Line], cutAtEnd: Bool = true) {
        self.title = title
        self.subtitle = subtitle
        self.lines = lines
        self.cutAtEnd = cutAtEnd
    }

    /// Una riga del corpo di un ``PrintJob``.
    public struct Line: Sendable, Equatable {
        /// Il testo della riga.
        public var text: String
        /// Quantità stampata a sinistra del testo, se presente.
        public var quantity: Int?
        /// Il risalto tipografico con cui stampare la riga.
        public var emphasis: Emphasis
        /// Rientro: usato per varianti e note sotto il piatto.
        public var indented: Bool

        /// Crea una riga di stampa.
        /// - Parameters:
        ///   - text: Il testo della riga.
        ///   - quantity: Quantità stampata a sinistra del testo, se presente.
        ///   - emphasis: Il risalto tipografico; ``Emphasis/normal`` di default.
        ///   - indented: Se rientrare la riga; `false` di default.
        public init(text: String, quantity: Int? = nil,
                    emphasis: Emphasis = .normal, indented: Bool = false) {
            self.text = text
            self.quantity = quantity
            self.emphasis = emphasis
            self.indented = indented
        }
    }

    /// Il risalto tipografico di una ``Line``.
    public enum Emphasis: Sendable, Equatable {
        /// Corpo normale.
        case normal
        /// Grande, per titoli e portate.
        case big
        /// Piccolo, per righe secondarie.
        case small
    }
}
