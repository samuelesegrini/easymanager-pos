import Foundation

/// Ruolo operativo di un dispositivo nel locale.
///
/// Il ruolo risponde alla domanda "dove entra questo dispositivo nel flusso?".
/// Per routing piu' fine usa ``HardwareCapability``.
public enum HardwareRole: String, Sendable, Hashable, Codable, CaseIterable {
    /// Stampante di produzione per cucina, bar, pizzeria o altri reparti.
    case productionPrint
    /// Registratore telematico o altro dispositivo fiscale.
    case fiscal
    /// Terminale di pagamento elettronico.
    case payment
    /// Lettore barcode/QR fisico o sorgente scanner software.
    case scan
    /// Display cliente o periferica di cortesia lato banco.
    case customerDisplay
}

/// Capability granulari usate dal routing e dalla diagnostica.
///
/// Le capability evitano che una UI deduca le funzioni disponibili dal nome del
/// driver. Un dispositivo puo' avere piu' capability dello stesso ruolo.
public enum HardwareCapability: String, Sendable, Hashable, Codable, CaseIterable {
    /// Stampa documenti non fiscali.
    case printDocument
    /// Emette vendite fiscali.
    case fiscalSale
    /// Emette documenti di reso.
    case fiscalRefund
    /// Esegue chiusura giornaliera o rapporto Z.
    case fiscalDailyClose
    /// Interroga l'esito dell'ultima trasmissione telematica.
    case fiscalTransmissionReport
    /// Richiede pagamenti elettronici.
    case electronicPayment
    /// Produce codici barcode o QR.
    case barcodeScan
    /// Aggiorna un display cliente.
    case customerDisplay
}
