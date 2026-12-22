import Foundation

/// Ruolo operativo di un dispositivo nel locale.
///
/// Il ruolo risponde alla domanda «dove entra questo dispositivo nel flusso?».
/// Per routing più fine usa ``HardwareCapability``.
///
/// ## Perché è una struct e non un enum
///
/// Perché i ruoli non li può conoscere tutti questo package. Era un `enum`, e
/// conteneva `fiscal` — cioè il vocabolario della normativa italiana infilato in
/// un kit che per il resto parla di stampanti. Un `enum` non si estende da fuori:
/// finché i casi stavano qui, ogni nuova categoria di dispositivo — una bilancia,
/// un cassetto, un lettore di badge — obbligava a modificare *questo* file, e un
/// pacchetto driver di terze parti non poteva aggiungerne nemmeno uno.
///
/// Da struct, `EMFiscalIT` dichiara il proprio ruolo in casa sua, e chiunque
/// scriva un driver può dichiarare valori per configurazione e diagnostica:
///
/// ```swift
/// public extension HardwareRole {
///     static let scale = HardwareRole("scale")
/// }
/// ```
///
/// Dichiarare un valore non pubblica automaticamente un accessore raw
/// nell'hub. Una nuova categoria operativa richiede una nuova operazione routed
/// nel kit, così la serializzazione per dispositivo resta garantita.
public struct HardwareRole: RawRepresentable, Sendable, Hashable, Codable, CustomStringConvertible {
    /// Il valore persistito e mostrato nei log tecnici.
    public var rawValue: String

    /// Crea un ruolo dal valore grezzo.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// Crea un ruolo dal valore testuale.
    public init(_ rawValue: String) { self.rawValue = rawValue }
    /// Rappresentazione leggibile del ruolo.
    public var description: String { rawValue }

    /// Stampante di produzione per cucina, bar, pizzeria o altri reparti.
    public static let productionPrint = HardwareRole("productionPrint")
    /// Terminale di pagamento elettronico.
    public static let payment = HardwareRole("payment")
    /// Lettore barcode/QR fisico o sorgente scanner software.
    public static let scan = HardwareRole("scan")
    /// Display cliente o periferica di cortesia lato banco.
    public static let customerDisplay = HardwareRole("customerDisplay")
}

/// Capability granulari usate dal routing e dalla diagnostica.
///
/// Le capability evitano che una UI deduca le funzioni disponibili dal nome del
/// driver. Un dispositivo può avere più capability dello stesso ruolo.
///
/// Estendibile come ``HardwareRole``, e per la stessa ragione: le funzioni
/// fiscali le dichiara `EMFiscalIT`, non questo package.
public struct HardwareCapability: RawRepresentable, Sendable, Hashable, Codable, CustomStringConvertible {
    /// Il valore persistito e mostrato nei log tecnici.
    public var rawValue: String

    /// Crea una capability dal valore grezzo.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// Crea una capability dal valore testuale.
    public init(_ rawValue: String) { self.rawValue = rawValue }
    /// Rappresentazione leggibile della capability.
    public var description: String { rawValue }

    /// Stampa documenti non fiscali.
    public static let printDocument = HardwareCapability("printDocument")
    /// Richiede pagamenti elettronici.
    public static let electronicPayment = HardwareCapability("electronicPayment")
    /// Sa dire com'è finito l'ultimo pagamento.
    public static let paymentInquiry = HardwareCapability("paymentInquiry")
    /// Apre il cassetto dei contanti.
    public static let cashDrawer = HardwareCapability("cashDrawer")
    /// Produce codici barcode o QR.
    public static let barcodeScan = HardwareCapability("barcodeScan")
    /// Aggiorna un display cliente.
    public static let customerDisplay = HardwareCapability("customerDisplay")
}
