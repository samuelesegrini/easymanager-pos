import Foundation

/// Una comanda o un preconto da mandare a una stampante termica non fiscale.
/// Descrive *cosa* stampare, non come: la resa è affare del driver.
public struct PrintJob: Sendable, Equatable {
    public var title: String
    public var subtitle: String?
    public var lines: [Line]
    public var cutAtEnd: Bool

    public init(title: String, subtitle: String? = nil,
                lines: [Line], cutAtEnd: Bool = true) {
        self.title = title
        self.subtitle = subtitle
        self.lines = lines
        self.cutAtEnd = cutAtEnd
    }

    public struct Line: Sendable, Equatable {
        public var text: String
        /// Quantità stampata a sinistra del testo, se presente.
        public var quantity: Int?
        public var emphasis: Emphasis
        /// Rientro: usato per varianti e note sotto il piatto.
        public var indented: Bool

        public init(text: String, quantity: Int? = nil,
                    emphasis: Emphasis = .normal, indented: Bool = false) {
            self.text = text
            self.quantity = quantity
            self.emphasis = emphasis
            self.indented = indented
        }
    }

    public enum Emphasis: Sendable, Equatable { case normal, big, small }
}
