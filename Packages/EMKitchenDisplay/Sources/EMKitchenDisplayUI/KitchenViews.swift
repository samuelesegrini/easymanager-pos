public import EMKitchenDisplay
import SwiftUI
import EMDesignSystem
#if DEBUG
// Le preview usano le fixture pubbliche del prodotto di test.
internal import EMKitchenDisplayTesting
#endif

/// "3m 05s" o "45s": l'attesa in forma compatta.
func waitText(_ seconds: TimeInterval) -> String {
    let total = Int(max(0, seconds))
    let m = total / 60, s = total % 60
    let paddedSeconds = s < 10 ? "0\(s)" : "\(s)"
    return m > 0 ? "\(m)m \(paddedSeconds)s" : "\(s)s"
}

/// La barra di riepilogo, sempre in cima: ticket aperti, attesa più vecchia,
/// conteggio per stato.
struct KitchenOverviewBar: View {
    let overview: KitchenOverview
    var body: some View {
        HStack(spacing: 16) {
            Label("\(overview.ticketCount)", systemImage: "rectangle.stack")
            Label(waitText(overview.oldestWaitSeconds), systemImage: "clock")
                .monospacedDigit()
            Spacer()
            if overview.inAttesa > 0 {
                Label("\(overview.inAttesa)", systemImage: "hourglass")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("\(overview.inAttesa) in attesa della chiamata", bundle: .module))
            }
            Text("\(overview.inviate) inviate · \(overview.inPreparazione) in corso · \(overview.pronte) pronte", bundle: .module)
                .foregroundStyle(.secondary)
        }
        .font(.headline)
        .padding()
        .background(.bar)
    }
}

/// La vista a ticket: una colonna per ordine, scroll orizzontale.
struct KitchenTicketBoard: View {
    let tickets: [KitchenTicket]
    let now: Date
    let thresholds: WaitThresholds
    let onTap: (KitchenLine) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(tickets) { ticket in
                    KitchenTicketColumn(ticket: ticket, now: now,
                                        thresholds: thresholds, onTap: onTap)
                }
            }
            .padding()
        }
        // Lo scroll orizzontale è alto quanto i ticket: senza riempire lo spazio,
        // con poche comande tutta la schermata scivola a metà.
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay {
            if tickets.isEmpty {
                ContentUnavailableView(String(localized: "Nessuna comanda", bundle: .module), systemImage: "checkmark.circle")
            }
        }
    }
}

struct KitchenTicketColumn: View {
    let ticket: KitchenTicket
    let now: Date
    let thresholds: WaitThresholds
    let onTap: (KitchenLine) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(ticket.tableName.map { String(localized: "Tavolo \($0)", bundle: .module) }
                     ?? ticket.channel.rawValue.capitalized)
                    .font(.headline)
                // Un ordine che esce dal locale si deve riconoscere a colpo d'occhio:
                // non ha un tavolo dove riportarlo, e sbagliarlo costa una consegna.
                if ticket.channel == .delivery {
                    Text("Delivery", bundle: .module)
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(EMPalette.fondo(.programmato), in: .capsule)
                        .foregroundStyle(EMPalette.accento(.programmato))
                }
                Spacer()
                Text(waitText(now.timeIntervalSince(ticket.openedAt)))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Divider()
            // Le scelte di un menù composto vanno lette sotto il loro menù,
            // non sparse fra le altre righe nell'ordine di arrivo.
            ForEach(ticket.courses) { course in
                if ticket.courses.count > 1 || course.isHeld {
                    KitchenCourseHeader(course: course)
                }
                ForEach(course.lines) { line in
                    Button { onTap(line) } label: {
                        KitchenLineRow(line: line, now: now, thresholds: thresholds)
                    }
                    .buttonStyle(.plain)
                    .disabled(line.isHeld)
                }
            }
        }
        .padding()
        .frame(width: 240, alignment: .leading)
        .background(.quaternary, in: .rect(cornerRadius: 12))
    }
}

/// Il titolo di una portata, con lo stato quando la sala non l'ha ancora chiamata.
struct KitchenCourseHeader: View {
    let course: KitchenTicket.Course

    var body: some View {
        HStack {
            Text("Portata \(course.number)", bundle: .module)
                .font(.caption.bold()).foregroundStyle(.secondary)
            Spacer()
            if course.isHeld {
                EMStatusBadge(EMStatus(role: .neutro, symbol: "hourglass",
                                       label: String(localized: "Aspetta la chiamata", bundle: .module)),
                              size: .compatto)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct KitchenLineRow: View {
    let line: KitchenLine
    let now: Date
    let thresholds: WaitThresholds

    var body: some View {
        let level = WaitLevel.of(ageSeconds: now.timeIntervalSince(line.waitingSince),
                                 thresholds: thresholds)
        HStack(alignment: .top) {
            // Una scelta dentro un menù rientra sotto il suo contenitore: si
            // legge come parte di quel piatto, non come un piatto a sé.
            if line.parentLineId != nil {
                Image(systemName: "arrow.turn.down.right")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Text("\(line.quantity)×").monospacedDigit().bold()
            VStack(alignment: .leading, spacing: 2) {
                Text(line.itemName)
                if !line.variants.isEmpty {
                    Text(line.variants.map(\.name).joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let note = line.note, !note.isEmpty {
                    Text(note).font(.caption).italic()
                        .foregroundStyle(EMPalette.accento(.richiamo))
                        .accessibilityLabel(Text("Nota: \(note)", bundle: .module))
                }
            }
            Spacer()
            // Una portata non chiamata non è né inviata né in ritardo: lo dice il
            // titolo della portata, qui non c'è niente da misurare.
            if !line.isHeld {
                EMStatusBadge(EMStatus(line: line.status), size: .compatto)
                EMStatusBadge(level.status, size: .compatto)
            }
        }
        .padding(.horizontal, 8)
        .emTapTarget(.riga, allargaInLarghezza: true)
        .background(line.status == .inPreparazione
                    ? AnyShapeStyle(EMPalette.fondo(.corso)) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: 8))
        .foregroundStyle(line.isHeld ? .secondary : .primary)
    }
}

/// La vista aggregata: "8× Frittura", il piatto più vecchio in cima.
struct KitchenAggregateBoard: View {
    let aggregates: [KitchenAggregate]
    let now: Date
    let thresholds: WaitThresholds

    var body: some View {
        List(aggregates) { agg in
            let level = WaitLevel.of(ageSeconds: now.timeIntervalSince(agg.oldestCreatedAt),
                                     thresholds: thresholds)
            HStack {
                Text("\(agg.totalQuantity)×").font(.title2).bold().monospacedDigit()
                VStack(alignment: .leading) {
                    Text(agg.itemName).font(.headline)
                    if !agg.variants.isEmpty {
                        Text(agg.variants.map(\.name).joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                EMStatusBadge(level.status, size: .compatto)
            }
        }
        .overlay {
            if aggregates.isEmpty {
                ContentUnavailableView(String(localized: "Niente da preparare", bundle: .module), systemImage: "checkmark.circle")
            }
        }
    }
}

#if DEBUG
#Preview("Ticket") {
    KitchenTicketBoard(tickets: kitchenTickets(from: KitchenLine.previewList),
                       now: Date(), thresholds: .standard) { _ in }
}

#Preview("Aggregata") {
    KitchenAggregateBoard(aggregates: kitchenAggregates(from: KitchenLine.previewList),
                          now: Date(), thresholds: .standard)
}

#Preview("Riepilogo") {
    KitchenOverviewBar(overview: kitchenOverview(from: KitchenLine.previewList, now: Date()))
}
#endif
