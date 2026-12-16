public import EMHardwareKit
import EMMoney
import Foundation

/// Dispositivo fiscale capace di emettere documenti commerciali e chiusure.
///
/// Il contratto sta in un file suo perché è l'unico pezzo di questo package
/// legato a una **legge**, non a un protocollo di stampa: quando cambia la
/// normativa italiana cambia questo, e non deve trascinarsi dietro il resto.
public protocol FiscalDevice: HardwareDevice {
    /// Emette una vendita fiscale.
    func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome
    /// Emette un reso fiscale.
    func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome
    /// Esegue chiusura giornaliera o rapporto Z.
    func dailyClose() async throws
    /// Stampa il rapporto X: la lettura intermedia dei totali della giornata,
    /// senza chiuderla. È il documento del cambio turno.
    ///
    /// Non tutti i driver lo sanno fare: chi lo implementa lo dichiara con la
    /// capability `fiscalInterimReport`. Il default rifiuta.
    func interimReport() async throws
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

    /// Emette un wrapper fiscale dispatchando al metodo specifico.
    ///
    /// - Important: `issue(_:)` sta in una `extension` e **non** è un requisito
    ///   del protocollo, quindi si dispatcha staticamente. Va bene solo perché
    ///   non ha un comportamento da sovrascrivere: smista e basta, verso metodi
    ///   che sono requisiti veri. Un driver che volesse cambiare come si emette
    ///   un documento deve implementare ``receipt(_:)`` o ``refund(_:)``, non
    ///   provare a rimpiazzare questo.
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

    /// Default esplicito per driver che non sanno stampare il rapporto X.
    func interimReport() async throws {
        throw HardwareIssue.rejected(code: "no-x-report",
                                     message: "questo dispositivo non stampa il rapporto X")
    }

    /// Default conservativo: sconosciuto non significa trasmissione riuscita.
    func transmissionReport() async throws -> FiscalOutcome {
        FiscalOutcome(documentNumber: "", transmission: .sconosciuto)
    }
}
