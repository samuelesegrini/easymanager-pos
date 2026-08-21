public import Foundation

public extension CheckoutModel {
    /// Aggiunge una nota operativa locale alla sessione di checkout.
    @discardableResult
    func addOperatorNote(_ message: String) -> CheckoutOperatorNote? {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        publish(.operationStarted(.addOperatorNote))
        let note = CheckoutOperatorNote(staffId: staffId, message: trimmed)
        operatorNotes.append(note)
        publish(.operatorNoteAdded(note))
        return note
    }

    /// Aggiorna lo stato di lock operativo esposto a UI e integrazioni.
    func updateSessionLockStatus(_ status: CheckoutSessionLockStatus) {
        guard sessionLockStatus != status else { return }
        publish(.operationStarted(.updateSessionLock))
        sessionLockStatus = status
        publish(.sessionLockChanged(status))
    }

    /// Accoda esplicitamente un comando offline non fiscale.
    func enqueueOfflineCommand(_ command: CheckoutOfflineCommand) {
        publish(.operationStarted(.enqueueOfflineCommand))
        offlineCommands.append(command)
        publish(.offlineCommandQueued(command))
    }

    /// Svuota la coda offline locale dopo una sincronizzazione gestita dall'app host.
    func removeOfflineCommands(withIDs ids: Set<UUID>) {
        offlineCommands.removeAll { ids.contains($0.id) }
    }
}
