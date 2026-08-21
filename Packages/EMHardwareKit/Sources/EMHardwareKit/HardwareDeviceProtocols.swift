import Foundation

/// Informazioni comuni esposte da ogni driver moderno.
///
/// I conformer devono essere `Sendable` per poter attraversare actor e task group.
/// Non usare `@MainActor` qui: se un driver deve parlare con framework UI, isola
/// quell'adapter concreto e non l'intero contratto hardware.
public protocol HardwareDevice: Sendable {
    /// Identificativo stabile del dispositivo.
    var id: HardwareDeviceID { get }
    /// Ruolo principale nel flusso operativo.
    var role: HardwareRole { get }
    /// Endpoint fisico o logico, se utile alla diagnostica.
    var endpoint: HardwareEndpoint? { get }
    /// Capability supportate dal dispositivo.
    var capabilities: Set<HardwareCapability> { get }
    /// Stato corrente normalizzato.
    func status() async -> HardwareStatus
}

public extension HardwareDevice {
    /// Default utile per test e driver stateless; i driver reali dovrebbero fornire un ID configurato.
    var id: HardwareDeviceID { HardwareDeviceID(String(describing: Self.self)) }
    /// Default per dispositivi senza endpoint fisico, come mock o adapter software.
    var endpoint: HardwareEndpoint? { nil }
    /// Default ottimistico per driver che espongono solo operazioni dirette.
    func status() async -> HardwareStatus { .ready }

    /// Health check throwing per superfici legacy e admin che vogliono un errore.
    func checkHealth() async throws {
        switch await status() {
        case .ready:
            return
        case .degraded(let issue), .unavailable(let issue):
            throw issue
        }
    }
}

/// Dispositivo capace di stampare documenti non fiscali, come comande e preconti.
public protocol PrintDevice: HardwareDevice {
    /// Stampa un documento non fiscale.
    func print(_ document: PrintDocument) async throws
}

public extension PrintDevice {
    /// Ruolo standard per dispositivi di stampa produzione.
    var role: HardwareRole { .productionPrint }
    /// Capability standard per dispositivi di stampa produzione.
    var capabilities: Set<HardwareCapability> { [.printDocument] }
}

/// Dispositivo fiscale capace di emettere documenti commerciali e chiusure.
public protocol FiscalDevice: HardwareDevice {
    /// Emette una vendita fiscale.
    func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome
    /// Emette un reso fiscale.
    func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome
    /// Esegue chiusura giornaliera o rapporto Z.
    func dailyClose() async throws
    /// Interroga l'esito dell'ultima trasmissione telematica.
    func transmissionReport() async throws -> FiscalOutcome
}

public extension FiscalDevice {
    /// Ruolo standard per dispositivi fiscali.
    var role: HardwareRole { .fiscal }
    /// Capability standard dichiarate dal contratto fiscale completo.
    var capabilities: Set<HardwareCapability> {
        [.fiscalSale, .fiscalRefund, .fiscalDailyClose, .fiscalTransmissionReport]
    }

    /// Emette un wrapper fiscale moderno dispatchando al metodo specifico.
    func issue(_ document: HardwareFiscalDocument) async throws -> FiscalOutcome {
        switch document {
        case .sale(let receipt), .suspendedSettlement(let receipt):
            try await self.receipt(receipt)
        case .refund(let refund):
            try await self.refund(refund)
        }
    }

    /// Default esplicito per driver che non supportano resi.
    func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome {
        throw HardwareIssue.rejected(code: "no-refund", message: "questo dispositivo non emette resi")
    }

    /// Default conservativo: sconosciuto non significa trasmissione riuscita.
    func transmissionReport() async throws -> FiscalOutcome {
        FiscalOutcome(documentNumber: "", transmission: .sconosciuto)
    }
}

/// Dispositivo di pagamento elettronico.
public protocol PaymentDevice: HardwareDevice {
    /// Richiede un pagamento elettronico.
    func pay(_ amount: Money) async throws -> PaymentOutcome
}

public extension PaymentDevice {
    /// Ruolo standard per terminali di pagamento.
    var role: HardwareRole { .payment }
    /// Capability standard per terminali di pagamento.
    var capabilities: Set<HardwareCapability> { [.electronicPayment] }
}

/// Dispositivo o sorgente software che produce codici barcode/QR.
public protocol ScanDevice: HardwareDevice {
    /// Flusso finito o continuo di codici acquisiti.
    var codes: AsyncStream<String> { get }
}

public extension ScanDevice {
    /// Ruolo standard per scanner barcode/QR.
    var role: HardwareRole { .scan }
    /// Capability standard per scanner barcode/QR.
    var capabilities: Set<HardwareCapability> { [.barcodeScan] }
}
