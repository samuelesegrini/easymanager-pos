internal import SwiftUI
internal import EMCheckout

/// Un pulsante per azioni asincrone singole nei flussi di cassa.
///
/// Il controllo evita invii duplicati mentre l'operazione è in corso.
/// Gli errori arrivano intenzionalmente a `onError`, così i chiamanti non li
/// nascondono in blocchi `catch` vuoti.
struct AsyncButton<Label: View>: View {
    let role: ButtonRole?
    let action: () async throws -> Void
    let onError: (any Error) -> Void
    @ViewBuilder let label: Label

    @State private var isRunning = false

    init(
        role: ButtonRole? = nil,
        action: @escaping () async throws -> Void,
        onError: @escaping (any Error) -> Void = { _ in },
        @ViewBuilder label: () -> Label
    ) {
        self.role = role
        self.action = action
        self.onError = onError
        self.label = label()
    }

    var body: some View {
        Button(role: role, action: run) {
            label
                .opacity(isRunning ? 0.65 : 1)
        }
        .disabled(isRunning)
        .overlay(alignment: .trailing) {
            if isRunning {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }

    private func run() {
        guard !isRunning else { return }
        isRunning = true
        Swift::Task(name: "EMCheckout.AsyncButton") {
            defer { isRunning = false }
            do {
                try await action()
            } catch is CancellationError {
                return
            } catch {
                onError(error)
            }
        }
    }
}

// I titoli si passano come `String` gia' risolta, non come `LocalizedStringKey`.
//
// In un pacchetto SwiftPM una `LocalizedStringKey` si risolve su `Bundle.main` —
// cioe' sul catalogo dell'app ospite, non su quello del pacchetto — e il testo
// esce sempre nella lingua sorgente. Accettando solo `String` la strada sbagliata
// non e' esprimibile: chi chiama deve passare `String(localized:bundle:.module)`.

extension AsyncButton where Label == Text {
    init(
        _ title: String,
        role: ButtonRole? = nil,
        action: @escaping () async throws -> Void,
        onError: @escaping (any Error) -> Void = { _ in }
    ) {
        self.init(role: role, action: action, onError: onError) {
            Text(title)
        }
    }
}

extension AsyncButton where Label == SwiftUI.Label<Text, Image> {
    init(
        _ title: String,
        systemImage: String,
        role: ButtonRole? = nil,
        action: @escaping () async throws -> Void,
        onError: @escaping (any Error) -> Void = { _ in }
    ) {
        self.init(role: role, action: action, onError: onError) {
            SwiftUI.Label(title, systemImage: systemImage)
        }
    }
}
