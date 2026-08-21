internal import SwiftUI

enum EMMoney {
    static func testo(cents: Int, locale: Locale = .current) -> String {
        (Decimal(cents) / 100).formatted(
            .currency(code: "EUR").locale(locale)
        )
    }
}

/// Lightweight checkout-local money rendering.
///
/// EMCheckout keeps this internal so package consumers do not inherit an extra
/// design-system dependency for the core checkout UI.
struct EMMoneyText: View {
    enum Stile: Sendable {
        case normale
        case totale
    }

    let cents: Int
    var stile: Stile = .normale
    @Environment(\.locale) private var locale

    var body: some View {
        Text(formattedAmount)
            .font(stile == .totale ? .title3.bold() : .body)
            .monospacedDigit()
            .foregroundStyle(cents < 0 ? .red : .primary)
    }

    private var formattedAmount: String {
        EMMoney.testo(cents: cents, locale: locale)
    }
}

enum EMNoticeKind: Sendable {
    case errore

    var symbolName: String {
        switch self {
        case .errore:
            "exclamationmark.triangle.fill"
        }
    }
}

struct EMNoticeState: Sendable, Equatable, Identifiable {
    let id = UUID()
    var kind: EMNoticeKind
    var text: String

    init(_ kind: EMNoticeKind, _ text: String) {
        self.kind = kind
        self.text = text
    }

    static func == (lhs: EMNoticeState, rhs: EMNoticeState) -> Bool {
        lhs.kind == rhs.kind && lhs.text == rhs.text
    }
}

struct EMNotice: View {
    let state: EMNoticeState

    init(_ state: EMNoticeState) {
        self.state = state
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: state.kind.symbolName)
                .foregroundStyle(.red)
            Text(state.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding()
        .background(.red.opacity(0.12), in: .rect(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(.red.opacity(0.45), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}
