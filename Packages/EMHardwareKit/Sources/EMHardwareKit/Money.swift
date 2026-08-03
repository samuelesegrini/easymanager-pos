import Foundation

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

    /// Il massimo importo digitabile a mano, in centesimi: 1.000,00 € per unità.
    ///
    /// Non è una regola commerciale, è una difesa: `order_lines.price_override_cents`
    /// è un `int4`, e un importo enorme partirebbe verso il server per farsi
    /// rifiutare con un `22003` quando ormai la comanda è in sospeso.
    public static let maxTypedCents = 100_000

    /// Converte un importo in euro già letto (per esempio dal `format: .currency`
    /// di un `TextField`) in centesimi interi.
    ///
    /// `Decimal` e non `Double`: il denaro resta esatto fino all'arrotondamento,
    /// che è al centesimo e a metà si allontana da zero.
    /// - Parameter euro: L'importo in euro.
    public init(euro: Decimal) {
        var scalato = euro * 100
        var arrotondato = Decimal()
        NSDecimalRound(&arrotondato, &scalato, 0, .plain)
        self.init(cents: NSDecimalNumber(decimal: arrotondato).intValue)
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
    /// ``maxTypedCents``. Un parser di soldi che accetta troppo sbaglia senza
    /// farsi sentire.
    ///
    /// - Parameters:
    ///   - euroText: L'importo come l'ha digitato l'utente.
    ///   - locale: La lingua con cui interpretare i separatori; quella di
    ///     sistema per default.
    /// - Returns: L'importo, o `nil` se il testo non è un importo valido.
    public init?(euroText: String, locale: Locale = .current) {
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

        var scalato = euro * 100
        var arrotondato = Decimal()
        NSDecimalRound(&arrotondato, &scalato, 0, .plain)
        // `intValue` su un Decimal fuori scala restituisce spazzatura invece di
        // troncare: il confronto va fatto prima, da Decimal a Decimal.
        guard arrotondato <= Decimal(Self.maxTypedCents) else { return nil }

        euro = arrotondato
        self.init(cents: NSDecimalNumber(decimal: arrotondato).intValue)
    }

    /// L'importo formattato per la sala e la stampa, con la virgola decimale.
    ///
    /// - Returns: L'importo come `"12,50"`, con sempre due cifre decimali.
    public func formatted() -> String {
        rendered(decimalSeparator: ",")
    }

    /// L'importo nel formato richiesto dai protocolli Epson, con il punto decimale.
    ///
    /// Usato dagli attributi XML di ``FiscalReceipt`` e ``PrintJob`` inviati ai
    /// dispositivi, dove il separatore è sempre il punto (`"12.50"`).
    public var xmlValue: String {
        rendered(decimalSeparator: ".")
    }

    private func rendered(decimalSeparator: Character) -> String {
        let sign = cents < 0 ? "-" : ""
        let value = cents.magnitude
        let fractional = String(value % 100)
        let paddedFractional = fractional.count == 1 ? "0\(fractional)" : fractional
        return "\(sign)\(value / 100)\(decimalSeparator)\(paddedFractional)"
    }

    /// Somma due importi sommandone i centesimi.
    public static func + (a: Money, b: Money) -> Money { Money(cents: a.cents + b.cents) }
    /// Sottrae il secondo importo dal primo; il risultato può essere negativo.
    public static func - (a: Money, b: Money) -> Money { Money(cents: a.cents - b.cents) }
    /// Ordina due importi confrontandone i centesimi.
    public static func < (a: Money, b: Money) -> Bool { a.cents < b.cents }
}

#if DEBUG
import Playgrounds

// #Playground (Xcode 26): prova aritmetica e formattazione nel canvas, senza
// avviare l'app. Le espressioni finali mostrano il loro valore a lato.
#Playground {
    let prezzo = Money(cents: 1250)
    let totale = prezzo + prezzo - Money(cents: 300)
    print("prezzo:", prezzo.formatted())                  // 12,50
    print("totale:", totale.formatted(), totale.xmlValue) // 22,00  22.00
    print("negativo:", Money(cents: -99).formatted())     // -0,99  (segno + padding)
}
#endif
