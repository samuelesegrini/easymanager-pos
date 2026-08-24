import Foundation
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMCheckout

/// I fallimenti che le schermate di amministrazione sanno mostrare.
///
/// L'app è un consumatore di EMCore come i pacchetti, e traduce al confine per
/// la stessa ragione: una vista che stampa `EMCoreError.localizedDescription`
/// mette il vocabolario della persistenza davanti a chi gestisce il locale.
enum AdminDataFailure: FallimentoLeggibile, Sendable, Equatable {
    case cancelled
    case mutationMayHaveCommitted(String?)
    case unavailable(String?)
    case unauthenticated
    case notFound(String)
    case rejected(String)
    case invalidResponse(String)
    case backend(String?)

    var mutationDisposition: MutationDisposition {
        if case .mutationMayHaveCommitted = self { return .mayHaveCommitted }
        return .notSent
    }

    /// Ogni caso di ``EMCoreError`` ha una risposta esplicita: un `default` che
    /// stringifica l'errore rimetterebbe il vocabolario di EMCore nell'app.
    init(_ error: EMCoreError) {
        switch error {
        case .cancelled(.mayHaveCommitted):
            self = .mutationMayHaveCommitted("cancelled")
        case .connectivity(let failure) where failure.disposition == .mayHaveCommitted:
            self = .mutationMayHaveCommitted(failure.diagnosticCode)
        case .cancelled:
            self = .cancelled
        case .connectivity(let failure):
            self = .unavailable(failure.diagnosticCode)
        case .configuration:
            self = .unavailable("configuration")
        case .unauthenticated:
            self = .unauthenticated
        case .forbidden:
            self = .rejected("forbidden")
        case .validation(let failure):
            self = .rejected(failure.diagnosticCode)
        case .conflict(let failure):
            self = .rejected(failure.diagnosticCode)
        case .notFound(let reference):
            self = .notFound(reference.kind)
        case .invalidResponse(let failure):
            self = .invalidResponse(failure.diagnosticCode)
        case .backend(let failure):
            self = .backend(failure.diagnosticCode)
        }
    }

    /// Il testo che l'operatore legge. L'esito incerto si dice per intero:
    /// è l'unico caso in cui riprovare può fare il danno due volte.
    var displayMessage: String {
        switch self {
        case .cancelled:
            String(localized: "Operazione annullata.")
        case .mutationMayHaveCommitted:
            String(localized: "Esito incerto: verifica prima di riprovare.")
        case .unavailable:
            String(localized: "Server non raggiungibile.")
        case .unauthenticated:
            String(localized: "Sessione scaduta: accedi di nuovo.")
        case .notFound(let kind):
            String(localized: "Non trovato: \(kind).")
        case .rejected(let code):
            String(localized: "Operazione rifiutata (\(code)).")
        case .invalidResponse:
            String(localized: "Risposta del server non valida.")
        case .backend:
            String(localized: "Operazione non riuscita.")
        }
    }
}

/// Esegue un'operazione EMCore traducendone il fallimento una volta sola.
///
/// Il ramo finale non è raggiungibile — ogni operazione pubblica di EMCore usa
/// `throws(EMCoreError)` — ma resta scritto perché la chiusura è non tipizzata:
/// se un giorno arrivasse dell'altro, si vedrebbe invece di sparire.
func admin<Value: Sendable>(
    _ operation: () async throws -> Value
) async throws(AdminDataFailure) -> Value {
    do {
        return try await operation()
    } catch let failure as EMCoreError {
        throw AdminDataFailure(failure)
    } catch {
        throw .invalidResponse("non-emcore-failure")
    }
}

// MARK: - Emissione fiscale

/// L'emissione fiscale che passa dall'hub dei dispositivi.
///
/// Non prende il driver: l'accessore lo restituisce **fuori** dalla corsia
/// seriale, e un reso battuto mentre la cassa emette uno scontrino si
/// intreccerebbe sulla stessa RT.
struct HubFiscalIssuer: CheckoutFiscalIssuer {
    let hub: HardwareHub

    func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        try await hub.receipt(receipt)
    }

    func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome {
        try await hub.refund(refund)
    }
}

/// I fallimenti dei pacchetti che non possono conformarsi da soli.
///
/// ``HardwareIssue`` sa già dirsi — ha `displayMessage` — ma EMHardwareKit è un
/// pacchetto di driver e non dipende da EMDesignSystem: farglielo dipendere per
/// una conformità metterebbe l'interfaccia sopra il dispositivo. La conformità
/// la dichiara chi ha entrambi sotto gli occhi, cioè l'app.
extension HardwareIssue: @retroactive FallimentoLeggibile {}
