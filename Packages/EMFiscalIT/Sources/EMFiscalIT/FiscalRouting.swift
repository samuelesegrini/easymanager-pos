public import EMHardwareKit
import EMMoney

// Il vocabolario fiscale che il kit hardware non può conoscere.
//
// `HardwareRole` e `HardwareCapability` erano `enum`, e i casi fiscali stavano
// dentro: un kit che parla di stampanti si portava in giro la normativa
// italiana. Ora sono struct estendibili, e la fiscalità si dichiara qui — dove
// cambia quando cambia la legge, e non quando esce una stampante nuova.

public extension HardwareRole {
    /// Registratore telematico o altro dispositivo fiscale.
    static let fiscal = HardwareRole("fiscal")
}

public extension HardwareCapability {
    /// Emette vendite fiscali.
    static let fiscalSale = HardwareCapability("fiscalSale")
    /// Emette documenti di reso.
    static let fiscalRefund = HardwareCapability("fiscalRefund")
    /// Esegue chiusura giornaliera o rapporto Z.
    static let fiscalDailyClose = HardwareCapability("fiscalDailyClose")
    /// Interroga l'esito dell'ultima trasmissione telematica.
    static let fiscalTransmissionReport = HardwareCapability("fiscalTransmissionReport")
    /// Stampa sul documento un dato del cliente: vedi ``FiscalCustomerData``.
    static let fiscalCustomerData = HardwareCapability("fiscalCustomerData")
    /// Stampa il rapporto X, la lettura intermedia che non chiude la giornata.
    static let fiscalInterimReport = HardwareCapability("fiscalInterimReport")
}

public extension HardwareReadinessRequirement {
    /// Requisito per emettere una vendita fiscale.
    static let fiscalSale = Self(role: .fiscal, capability: .fiscalSale)
    /// Requisito per emettere un reso fiscale.
    static let fiscalRefund = Self(role: .fiscal, capability: .fiscalRefund)
    /// Requisito per chiusura giornaliera o rapporto Z.
    static let fiscalDailyClose = Self(role: .fiscal, capability: .fiscalDailyClose)
    /// Requisito per interrogare l'esito della trasmissione telematica.
    static let fiscalTransmissionReport = Self(role: .fiscal, capability: .fiscalTransmissionReport)
    /// Requisito per stampare il rapporto X.
    static let fiscalInterimReport = Self(role: .fiscal, capability: .fiscalInterimReport)
}

/// Registrazione e comandi fiscali instradati attraverso `HardwareHub`.
///
/// Vive qui e non nel kit hardware, ma passa dalle stesse corsie: ogni comando
/// va attraverso `HardwareHub/onLane(_:_:)`, quindi due scontrini sulla stessa
/// RT non si sovrappongono mai — che è l'unica ragione per cui questo pacchetto
/// può stare fuori senza perdere la garanzia.
public extension HardwareHub {
    /// Registra o sostituisce il dispositivo fiscale principale della postazione.
    /// - Throws: `HardwareIssue/duplicateDeviceID(_:)` se l'identificativo è già preso.
    func registerFiscalDevice(_ device: any FiscalDevice) throws {
        try register(device)
    }

    /// Restituisce il dispositivo fiscale principale agli adapter inclusi
    /// nella distribuzione. I consumer usano i comandi instradati qui sotto.
    /// - Throws: `HardwareIssue/missingDevice(role:key:)` se non è stato registrato.
    package func fiscal() throws -> any FiscalDevice {
        try device(role: .fiscal)
    }

    /// Emette un documento fiscale usando il dispositivo fiscale principale.
    ///
    /// - Parameter document: Vendita, reso o saldo sospeso da emettere.
    /// - Returns: Esito fiscale restituito dal driver.
    /// - Throws: `HardwareIssue/missingDevice(role:key:)` se manca il dispositivo
    ///   fiscale, oppure l'errore emesso dal driver.
    func issue(_ document: HardwareFiscalDocument) async throws -> FiscalOutcome {
        let device = try fiscal()
        return try await onLane(device.id) { try await device.issue(document) }
    }

    /// Emette una ricevuta fiscale di vendita usando il dispositivo fiscale principale.
    ///
    /// - Parameter receipt: Ricevuta da battere.
    /// - Returns: Esito fiscale restituito dal driver.
    func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        try await issue(.sale(receipt))
    }

    /// Emette un reso fiscale usando il dispositivo fiscale principale.
    ///
    /// - Parameter refund: Documento di reso da battere.
    /// - Returns: Esito fiscale restituito dal driver.
    func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome {
        try await issue(.refund(refund))
    }

    /// Esegue la chiusura giornaliera sul dispositivo fiscale principale.
    ///
    /// - Throws: `HardwareIssue/missingDevice(role:key:)` se manca il dispositivo
    ///   fiscale, oppure l'errore emesso dal driver.
    func dailyClose() async throws {
        let device = try fiscal()
        try await onLane(device.id) { try await device.dailyClose() }
    }

    /// Stampa il rapporto X sul dispositivo fiscale principale.
    ///
    /// - Throws: `HardwareIssue/missingDevice(role:key:)` se manca il dispositivo
    ///   fiscale, `HardwareIssue/rejected(code:message:)` se il driver non sa
    ///   stamparlo, oppure l'errore emesso dal driver.
    func interimReport() async throws {
        let device = try fiscal()
        try await onLane(device.id) { try await device.interimReport() }
    }

    /// Interroga l'esito dell'ultima trasmissione telematica del dispositivo fiscale.
    ///
    /// - Returns: Esito normalizzato della trasmissione riportato dal driver.
    func transmissionReport() async throws -> FiscalOutcome {
        let device = try fiscal()
        return try await onLane(device.id) { try await device.transmissionReport() }
    }
}

public extension HardwareHub {
    /// Esegue più comandi sul dispositivo fiscale, senza che nessun altro si infili.
    ///
    /// È la ragione per cui le sessioni esistono. Un documento commerciale non è
    /// un comando: è aprire, mandare le righe, mandare i pagamenti, chiudere. Fra
    /// un passo e l'altro la corsia sarebbe libera, e un secondo scontrino che
    /// entrasse lì in mezzo si mescolerebbe al primo — sulla stessa RT, nella
    /// stessa memoria fiscale.
    ///
    /// - Parameter body: I comandi da mandare, in sequenza.
    /// - Returns: Ciò che restituisce il blocco.
    /// - Throws: `HardwareIssue/missingDevice(role:key:)` se manca il
    ///   dispositivo fiscale, oppure l'errore emesso dai comandi.
    func withFiscalDevice<T: Sendable>(
        perform body: sending @escaping (any FiscalDevice) async throws -> T
    ) async throws -> T {
        let device = try fiscal()
        return try await onLane(device.id) { try await body(device) }
    }
}
