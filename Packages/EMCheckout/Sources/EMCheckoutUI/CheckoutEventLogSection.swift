internal import SwiftUI
internal import EMCheckout

struct CheckoutEventLogSection: View {
    let events: [CheckoutEvent]

    var body: some View {
        if !events.isEmpty {
            Section(String(localized: "Registro eventi", bundle: .module)) {
                if let latestEvent = events.last {
                    Label(latestEvent.displayMessage, systemImage: latestEvent.systemImage)
                        .foregroundStyle(latestEvent.tint)
                }
                if events.count > 1 {
                    DisclosureGroup(String(localized: "Cronologia recente", bundle: .module)) {
                        ForEach(events.suffix(6).indices.reversed(), id: \.self) { index in
                            CheckoutEventRow(event: events[index])
                        }
                    }
                }
            }
        }
    }
}

private struct CheckoutEventRow: View {
    let event: CheckoutEvent

    var body: some View {
        Label(event.displayMessage, systemImage: event.systemImage)
            .font(.caption)
            .foregroundStyle(event.tint)
    }
}
