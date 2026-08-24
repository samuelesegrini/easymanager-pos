/// A production ticket expressed entirely in Order Taking vocabulary.
public struct OrderPrintTicket: Sendable, Equatable {
    public let department: String
    public var title: String
    public var subtitle: String?
    public var lines: [Line]
    public var cutAtEnd: Bool

    public init(
        department: String = "",
        title: String,
        subtitle: String? = nil,
        lines: [Line],
        cutAtEnd: Bool = true
    ) {
        self.department = department
        self.title = title
        self.subtitle = subtitle
        self.lines = lines
        self.cutAtEnd = cutAtEnd
    }

    public struct Line: Sendable, Equatable {
        public var text: String
        public var quantity: Int?
        public var emphasis: Emphasis
        public var indented: Bool

        public init(
            text: String,
            quantity: Int? = nil,
            emphasis: Emphasis = .normal,
            indented: Bool = false
        ) {
            self.text = text
            self.quantity = quantity
            self.emphasis = emphasis
            self.indented = indented
        }
    }

    public enum Emphasis: Sendable, Equatable {
        case normal
        case big
        case small
    }
}

/// Optional printing capability consumed by the Order Taking engine.
public protocol OrderPrinting: Sendable {
    func print(_ ticket: OrderPrintTicket) async throws
}
