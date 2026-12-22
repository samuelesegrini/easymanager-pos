/// I dati del cliente da stampare sul documento commerciale.
///
/// Uno solo per documento: le RT rifiutano di metterne due insieme, e lo
/// scontrino della lotteria non vale per le detrazioni.
public enum CheckoutReceiptCustomer: Sendable, Equatable {
    /// Codice lotteria degli scontrini: otto fra lettere e cifre.
    case lottery(String)
    /// Codice fiscale di una persona.
    case taxCode(String)
    /// Partita IVA, o codice fiscale di un ente: undici cifre.
    case vatNumber(String)

    /// Riconosce quale dato è stato digitato o letto, e ne controlla la forma.
    ///
    /// Il carattere di controllo si verifica qui, prima della stampa: la RT
    /// rifiuterebbe il documento con il cliente già davanti alla cassa.
    /// - Returns: `nil` se il testo non è nessuno dei tre.
    public init?(_ text: String) {
        let code = text.uppercased().filter { !$0.isWhitespace }
        guard code.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) || ("A"..."Z").contains($0) })
        else { return nil }
        switch code.count {
        case 8:
            self = .lottery(code)
        case 11 where isValidVATNumber(code):
            self = .vatNumber(code)
        case 16 where isValidTaxCode(code):
            self = .taxCode(code)
        default:
            return nil
        }
    }

    /// Il codice, senza spazi e in maiuscolo.
    public var code: String {
        switch self {
        case .lottery(let code), .taxCode(let code), .vatNumber(let code): code
        }
    }
}

/// Partita IVA: undici cifre, con l'ultima di controllo.
private func isValidVATNumber(_ code: String) -> Bool {
    let digits = code.compactMap(\.wholeNumberValue)
    guard digits.count == 11, digits.contains(where: { $0 != 0 }) else { return false }
    let sum = digits.enumerated().reduce(0) { partial, item in
        guard !item.offset.isMultiple(of: 2) else { return partial + item.element }
        let doubled = item.element * 2
        return partial + (doubled > 9 ? doubled - 9 : doubled)
    }
    return sum.isMultiple(of: 10)
}

/// Codice fiscale: sedici caratteri, con l'ultimo di controllo.
///
/// Le cifre possono essere lettere (omocodia), quindi della forma si controlla
/// solo quello che resta fisso: sei lettere in testa e una in coda.
private func isValidTaxCode(_ code: String) -> Bool {
    let values = code.utf8.map(Int.init)
    let zero = 48
    let letterA = 65
    guard values.count == 16,
          values.prefix(6).allSatisfy({ $0 >= letterA }), values[15] >= letterA else { return false }
    let odd = [1, 0, 5, 7, 9, 13, 15, 17, 19, 21, 2, 4, 18, 20, 11, 3, 6, 8, 12, 14, 16, 10, 22, 25, 24, 23]
    let sum = values.prefix(15).enumerated().reduce(0) { partial, item in
        let index = item.element >= letterA ? item.element - letterA : item.element - zero
        return partial + (item.offset.isMultiple(of: 2) ? odd[index] : index)
    }
    return sum % 26 == values[15] - letterA
}
