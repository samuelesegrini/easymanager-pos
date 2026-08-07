import Foundation

/// Un'aliquota IVA in **percentuale**: `10.0` per il 10%, non `0.10`.
///
/// Esiste per chiudere un difetto che il progetto ha già pagato **due volte**.
/// Scritta come frazione, l'aliquota fa cadere ogni piatto sul reparto fiscale
/// di default (`EMCheckout/FiscalMapping` sceglie il reparto guardando questo
/// numero), e **lo scontrino esce sbagliato**. Non è un errore che si vede: il
/// conto torna, la stampa parte, e la differenza la trova il commercialista.
///
/// Un `Double` nudo accetta `0.10` e `10.0` senza distinguerli. Ma nessuna
/// aliquota italiana sta fra 0 e 1 — sono 4, 5, 10 e 22 — quindi un valore in
/// quella fascia è **sempre** una frazione scritta per sbaglio, e qui solleva
/// invece di sbagliare in silenzio.
///
/// Lo zero resta valido: le operazioni esenti esistono.
///
/// ```swift
/// @AliquotaIVA public private(set) var vatRate: Double
/// ```
///
/// I chiamanti continuano a vedere un `Double`: il wrapper non cambia l'API,
/// cambia cosa si può decodificare.
@propertyWrapper
public struct AliquotaIVA: Codable, Sendable, Equatable, Hashable {
    public var wrappedValue: Double

    /// Avvolge un'aliquota già in percentuale.
    ///
    /// Non valida: un valore costruito in Swift è sotto gli occhi di chi lo
    /// scrive, e far sollevare un `init` di modello complicherebbe ogni
    /// preview. Il controllo sta dove il valore arriva da fuori — la decodifica.
    public init(wrappedValue: Double) { self.wrappedValue = wrappedValue }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let valore = try container.decode(Double.self)
        guard !(valore > 0 && valore < 1) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: """
                    aliquota IVA \(valore): è una frazione, ma qui si scrive in \
                    percentuale (\(valore * 100) invece di \(valore)). Con la \
                    frazione il piatto cade sul reparto fiscale di default e lo \
                    scontrino esce sbagliato.
                    """)
        }
        wrappedValue = valore
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}
