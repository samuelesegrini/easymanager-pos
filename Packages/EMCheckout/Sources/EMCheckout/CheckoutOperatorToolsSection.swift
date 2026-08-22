internal import SwiftUI
internal import EMDesignSystem

struct CheckoutOperatorToolsSection: View {
    let lockStatus: CheckoutSessionLockStatus
    let notes: [CheckoutOperatorNote]
    let offlineCommands: [CheckoutOfflineCommand]
    let addNote: (String) -> Bool
    let clearOfflineCommands: (Set<UUID>) -> Void
    @State private var noteText = ""

    var body: some View {
        Section(String(localized: "Operatore", bundle: .module)) {
            CheckoutSessionLockRow(status: lockStatus)
            CheckoutOperatorNoteInput(noteText: $noteText, submit: submitNote)
            if !notes.isEmpty {
                DisclosureGroup(String(localized: "Note", bundle: .module)) {
                    ForEach(notes) { note in
                        CheckoutOperatorNoteRow(note: note)
                    }
                }
            }
            if !offlineCommands.isEmpty {
                CheckoutOfflineQueueRow(commands: offlineCommands, clearSynced: clearSynced)
            }
        }
    }

    private func submitNote() {
        guard addNote(noteText) else { return }
        noteText = ""
    }

    private func clearSynced() {
        clearOfflineCommands(Set(offlineCommands.map(\.id)))
    }
}

private struct CheckoutSessionLockRow: View {
    let status: CheckoutSessionLockStatus

    var body: some View {
        // Due rami di tipo diverso (`Color` e `EMColorToken`) non stanno in un
        // ternario: il ramo si sceglie sul modificatore, non sul valore.
        if status.allowsLocalActions {
            Label(status.displayMessage, systemImage: status.systemImage)
                .foregroundStyle(.secondary)
        } else {
            Label(status.displayMessage, systemImage: status.systemImage)
                .foregroundStyle(EMPalette.accento(.attesa))
        }
    }
}

private struct CheckoutOperatorNoteInput: View {
    @Binding var noteText: String
    let submit: () -> Void

    var body: some View {
        TextField(String(localized: "Nota operatore", bundle: .module), text: $noteText, axis: .vertical)
        Button(String(localized: "Aggiungi nota", bundle: .module), systemImage: "note.text.badge.plus", action: submit)
            .disabled(noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

private struct CheckoutOperatorNoteRow: View {
    let note: CheckoutOperatorNote

    var body: some View {
        VStack(alignment: .leading) {
            Text(note.message)
            Text(note.createdAt, format: .dateTime.hour().minute())
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct CheckoutOfflineQueueRow: View {
    let commands: [CheckoutOfflineCommand]
    let clearSynced: () -> Void

    var body: some View {
        DisclosureGroup(String(localized: "Coda offline: \(commands.count)", bundle: .module)) {
            ForEach(commands) { command in
                Label(command.displayMessage, systemImage: command.systemImage)
                    .foregroundStyle(.secondary)
            }
            Button(String(localized: "Segna sincronizzata", bundle: .module), systemImage: "checkmark.circle", action: clearSynced)
        }
    }
}

extension CheckoutSessionLockStatus {
    var displayMessage: String {
        switch self {
        case .unlocked:
            return "Sessione libera"
        case .locked(let stationName, let staffName, _):
            if let staffName {
                return "In uso da \(staffName) su \(stationName)"
            }
            return "In uso su \(stationName)"
        case .stale(let stationName, _):
            return "Lock scaduto su \(stationName)"
        }
    }

    var systemImage: String {
        switch self {
        case .unlocked:
            "lock.open"
        case .locked:
            "lock"
        case .stale:
            "lock.trianglebadge.exclamationmark"
        }
    }
}

extension CheckoutOfflineCommand {
    var displayMessage: String {
        switch self {
        case .recordPayment(_, let method, let amount, _):
            String(localized: "Pagamento \(method.rawValue) \(EMMoneyFormat.testo(cents: amount.cents))", bundle: .module)
        case .voidPayment(_, let paymentId):
            String(localized: "Annullo pagamento \(paymentId.uuidString)", bundle: .module)
        case .attachCustomer(_, let customerId):
            customerId == nil ? "Rimozione cliente" : "Aggancio cliente"
        case .addOperatorNote(let note):
            String(localized: "Nota: \(note.message)", bundle: .module)
        }
    }

    var systemImage: String {
        switch self {
        case .recordPayment:
            "creditcard"
        case .voidPayment:
            "arrow.uturn.backward"
        case .attachCustomer:
            "person.crop.circle"
        case .addOperatorNote:
            "note.text"
        }
    }
}
