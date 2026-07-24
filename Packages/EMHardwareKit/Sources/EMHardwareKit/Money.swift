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
