public import EMInventory
import SwiftUI
import EMDesignSystem

/// Le scadenze a semaforo: i lotti più prossimi in cima, col colore che dice se
/// c'è tempo, se stringe, o se è andata. `TimelineView` a granularità oraria basta:
/// il livello cambia al massimo una volta al giorno.
struct ScadenzeView: View {
    let model: InventoryModel
    var thresholds: ExpiryThresholds = .standard

    var body: some View {
        TimelineView(.periodic(from: .now, by: 3600)) { context in
            List(model.expiring) { lot in
                let level = ExpiryLevel.of(expiry: lot.expiry, now: context.date,
                                           thresholds: thresholds)
                HStack {
                    EMStatusBadge(level.status, size: .compatto)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lot.name).font(.headline)
                        if let lot = lot.lot {
                            Text("Lotto \(lot)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(lot.expiry, format: .dateTime.day().month().year())
                            .monospacedDigit()
                        Text(scadenzaText(daysToExpiry(lot.expiry, now: context.date)))
                            .font(.caption)
                            .foregroundStyle(level == .ok
                                             ? AnyShapeStyle(.secondary)
                                             : AnyShapeStyle(EMPalette.accento(level.status.role)))
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(level.status.label))
            }
            .overlay {
                if model.expiring.isEmpty {
                    ContentUnavailableView("Nessun lotto con scadenza",
                                           systemImage: "calendar.badge.checkmark")
                }
            }
        }
    }

    private func scadenzaText(_ days: Int) -> String {
        if days < 0 { return String(localized: "scaduto da \(-days) g") }
        if days == 0 { return String(localized: "scade oggi") }
        return String(localized: "tra \(days) g")
    }
}
