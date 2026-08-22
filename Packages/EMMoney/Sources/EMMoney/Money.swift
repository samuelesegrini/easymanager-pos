public import Foundation

/// Un importo monetario in centesimi interi.
///
/// Il denaro non passa mai per la virgola mobile: ogni valore è un numero
/// intero di centesimi, così somme e sottrazioni restano esatte e ripetibili.
/// La conversione in stringa avviene solo al bordo del sistema — a schermo con
/// ``formatted()`` (virgola decimale) e nell'XML dei dispositivi con
/// ``xmlValue`` (punto decimale).
///
/// ```swift
/// let prezzo = Money(cents: 1250)   // 12,50 €
/// let doppio = prezzo + prezzo      // 25,00 €
/// doppio.formatted()                // "25,00"
/// doppio.xmlValue                   // "25.00"
/// ```
///
/// - Note: `Money` è `Comparable`: gli importi si ordinano e si confrontano
///   direttamente, senza toccare ``cents``.
public struct Money: Sendable, Equatable, Hashable, Comparable {
    /// Il valore in centesimi interi. Negativo per resi e storni.
    public let cents: Int

    /// Crea un importo da un numero intero di centesimi.
    /// - Parameter cents: Centesimi interi; negativi per importi a debito.
    public init(cents: Int) { self.cents = cents }

    /// L'importo nullo, elemento neutro di somme e sottrazioni.
    public static let zero = Money(cents: 0)

    /// Il tetto di default per un importo **digitato a mano**: 1.000,00 €.
    ///
    /// È una difesa dall'errore di battitura, non un vincolo di schema. Il
    /// commento che stava qui diceva un'altra cosa — che serviva a proteggere
    /// `order_lines.price_override_cents`, un `int4` — e non tornava: un `int4`
    /// arriva a 2.147.483.647 centesimi, ventunmila volte questa cifra. Il tetto
    /// vero è ergonomico: su una riga di conto, mille euro digitati a mano sono
    /// quasi sempre uno zero di troppo.
    ///
    /// Chi ha un limite proprio lo passa a
    /// ``init(euroText:locale:maximum:)``; chi vuole leggere un importo e basta
    /// passa `nil`.
    public static let handTypedCeiling = Money(cents: 100_000)

    /// Converte un importo in euro già letto (per esempio dal `format: .currency`
    /// di un `TextField`) in centesimi interi.
    ///
    /// `Decimal` e non `Double`: il denaro resta esatto fino all'arrotondamento,
    /// che è al centesimo e a metà si allontana da zero.
    /// - Parameter euro: L'importo in euro.
    public init(euro: Decimal) {
        let rounded = Self.roundedCentsDecimal(fromEuro: euro)
        self.init(cents: NSDecimalNumber(decimal: rounded).intValue)
    }

    /// L'importo in euro, per riempire un campo che lavora in `Decimal`.
    public var euro: Decimal {
        Decimal(cents) / 100
    }

    /// Legge un importo in euro digitato a mano e lo porta in centesimi interi.
    ///
    /// Delega la lettura a `NumberFormatter`, che conosce i separatori della
    /// lingua: in italiano `"1.234,56"` è milleduecentotrentaquattro e cinquantasei,
    /// in inglese lo è `"1,234.56"`. Un parser scritto a mano leggerebbe il primo
    /// come 1,23 € — mille volte meno, in silenzio.
    ///
    /// Rifiuta tutto ciò che non è per intero un importo: testo in coda, doppi
    /// separatori, notazione esponenziale, negativi e qualunque cifra sopra
    /// `maximum`. Un parser di soldi che accetta troppo sbaglia senza
    /// farsi sentire.
    ///
    /// - Parameters:
    ///   - euroText: L'importo come l'ha digitato l'utente.
    ///   - locale: La lingua con cui interpretare i separatori; quella di
    ///     sistema per default.
    ///   - maximum: Il tetto oltre il quale il testo si rifiuta;
    ///     ``handTypedCeiling`` per default, `nil` per non porne.
    /// - Returns: L'importo, o `nil` se il testo non è un importo valido.
    public init?(euroText: String, locale: Locale = .current, maximum: Money? = .handTypedCeiling) {
        let pulito = euroText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pulito.isEmpty else { return nil }

        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.generatesDecimalNumbers = true
        formatter.usesGroupingSeparator = true
        // Senza questo il formatter «aggiusta» input storti invece di rifiutarli.
        formatter.isLenient = false

        // `NumberFormatter` da solo accetta ancora la notazione esponenziale
        // (`1e3` diventerebbe 1000 €). Qui passano soltanto cifre e il
        // separatore decimale della lingua: tutto il resto è un errore di
        // battitura, e su un prezzo un errore di battitura non si indovina.
        //
        // Il separatore delle migliaia è escluso di proposito. Accettarlo
        // richiederebbe `isLenient = true`, che riaprirebbe la porta a tutto
        // ciò che questo controllo esiste per chiudere; e un prezzo di riga
        // sopra le mille lire di migliaia non esiste. Chi lo digita si vede
        // rifiutare il campo e lo riscrive senza punto — meglio che vederselo
        // accettare per mille volte meno.
        let ammessi = Set(
            (0...9).map { Character(String($0)) }
            + Array(formatter.decimalSeparator ?? ",")
        )
        guard pulito.allSatisfy({ ammessi.contains($0) }) else { return nil }

        guard let numero = formatter.number(from: pulito) as? NSDecimalNumber,
              numero != NSDecimalNumber.notANumber else { return nil }

        var euro = numero.decimalValue
        guard euro >= 0 else { return nil }

        let rounded = Self.roundedCentsDecimal(fromEuro: euro)
        // `intValue` su un Decimal fuori scala restituisce spazzatura invece di
        // troncare: il confronto va fatto prima, da Decimal a Decimal.
        if let maximum {
            guard rounded <= Decimal(maximum.cents) else { return nil }
        }

        euro = rounded
        self.init(cents: NSDecimalNumber(decimal: rounded).intValue)
    }

    /// L'importo formattato per la sala e la stampa, con la virgola decimale.
    ///
    /// - Returns: L'importo come `"12,50"`, con sempre due cifre decimali.
    public func formatted() -> String {
        rendered(decimalSeparator: ",")
    }

    /// L'importo nel formato richiesto dai protocolli Epson, con il punto decimale.
    ///
    /// Usato dagli attributi XML di ``FiscalReceipt`` e ``PrintDocument`` inviati ai
    /// dispositivi, dove il separatore è sempre il punto (`"12.50"`).
    public var xmlValue: String {
        rendered(decimalSeparator: ".")
    }

    private static func roundedCentsDecimal(fromEuro euro: Decimal) -> Decimal {
        let scaled = NSDecimalNumber(decimal: euro * 100)
        let behavior = NSDecimalNumberHandler(
            roundingMode: .plain,
            scale: 0,
            raiseOnExactness: false,
            raiseOnOverflow: false,
            raiseOnUnderflow: false,
            raiseOnDivideByZero: false
        )
        return scaled.rounding(accordingToBehavior: behavior).decimalValue
    }

    private func rendered(decimalSeparator: Character) -> String {
        let sign = cents < 0 ? "-" : ""
        let value = cents.magnitude
        let fractional = String(value % 100)
        let paddedFractional = fractional.count == 1 ? "0\(fractional)" : fractional
        return "\(sign)\(value / 100)\(decimalSeparator)\(paddedFractional)"
    }

    /// Moltiplica l'importo per una quantità, senza esplodere.
    ///
    /// `+` e `-` restano totali e continuano a trappare, perché su un `Int` a 64
    /// bit una somma di soldi che va in overflow vuol dire che l'input era già
    /// assurdo, e fermarsi è meglio che stampare un totale sbagliato. La
    /// **moltiplicazione** no: è l'unica operazione che un dato d'ingresso — una
    /// quantità di riga — può portare fuori scala da sola, e per quella la
    /// risposta giusta è «non si può», non un crash.
    ///
    /// - Parameter quantity: Il numero di unità.
    /// - Returns: Il prodotto, o `nil` se non è rappresentabile.
    public func multiplied(by quantity: Int) -> Money? {
        let (product, overflow) = cents.multipliedReportingOverflow(by: quantity)
        return overflow ? nil : Money(cents: product)
    }

    /// Somma una sequenza di importi, senza esplodere.
    ///
    /// - Parameter amounts: Gli importi da sommare.
    /// - Returns: La somma, o `nil` se non è rappresentabile.
    public static func sum(_ amounts: some Sequence<Money>) -> Money? {
        var running = 0
        for amount in amounts {
            let (next, overflow) = running.addingReportingOverflow(amount.cents)
            if overflow { return nil }
            running = next
        }
        return Money(cents: running)
    }

    /// Somma due importi sommandone i centesimi.
    ///
    /// - Important: Trappa in overflow, di proposito. Per una somma che può
    ///   davvero uscire di scala usa ``sum(_:)``.
    public static func + (a: Money, b: Money) -> Money { Money(cents: a.cents + b.cents) }
    /// Sottrae il secondo importo dal primo; il risultato può essere negativo.
    public static func - (a: Money, b: Money) -> Money { Money(cents: a.cents - b.cents) }
    /// Ordina due importi confrontandone i centesimi.
    public static func < (a: Money, b: Money) -> Bool { a.cents < b.cents }
}
