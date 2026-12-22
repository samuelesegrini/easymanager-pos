/// Come parla una stampante termica.
public enum ReceiptPrinterLanguage: String, Sendable, Equatable, CaseIterable, Codable {
    /// ESC/POS, il linguaggio di Epson che quasi tutte le altre marche imitano.
    case escPOS
    /// Il linguaggio di Star, line mode e StarPRNT.
    case star
}

/// Quali caratteri la stampante sa scrivere.
public enum ReceiptPrinterCharacters: String, Sendable, Equatable, CaseIterable, Codable {
    /// La tabella 858: accenti e simbolo dell'euro.
    case pc858
    /// Solo ASCII: `à` diventa `a'`. Per le stampanti economiche che al posto
    /// degli accenti scrivono ideogrammi.
    case ascii
}

/// Quello che cambia da un modello di stampante all'altro.
public struct ReceiptPrinterProfile: Sendable, Equatable {
    /// Il linguaggio dei comandi.
    public var language: ReceiptPrinterLanguage
    /// Quanti caratteri normali stanno in una riga: 48 o 42 su carta da 80 mm,
    /// 32 su carta da 58.
    public var columns: Int
    /// I caratteri che la stampante sa scrivere.
    public var characters: ReceiptPrinterCharacters

    /// Crea il profilo di una stampante. Una riga ha almeno 16 caratteri.
    public init(
        language: ReceiptPrinterLanguage = .escPOS,
        columns: Int = 48,
        characters: ReceiptPrinterCharacters = .pc858
    ) {
        self.language = language
        self.columns = max(16, columns)
        self.characters = characters
    }
}
