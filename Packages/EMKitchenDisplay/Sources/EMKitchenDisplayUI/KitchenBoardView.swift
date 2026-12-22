public import EMKitchenDisplay
public import SwiftUI
internal import EMDesignSystem

/// La schermata del passe per un reparto: barra di riepilogo sempre in cima,
/// interruttore ticket/aggregata, e la board che si aggiorna da sola via Realtime.
/// Un `TimelineView` la ridisegna ogni secondo così l'escalation cromatica avanza
/// senza timer manuali.
public struct KitchenBoardView: View {
    @State private var board: KitchenBoard
    @State private var mode: Mode = .ticket
    private let thresholds: WaitThresholds

    enum Mode: String, CaseIterable, Identifiable {
        case ticket, aggregata
        var id: String { rawValue }
    }

    public init(data: any KitchenData, department: String,
                thresholds: WaitThresholds = .standard) {
        _board = State(initialValue: KitchenBoard(data: data, department: department,
                                                  thresholds: thresholds))
        self.thresholds = thresholds
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 0) {
                KitchenOverviewBar(overview: board.overview(now: context.date))
                // In cucina non si guardano gli sheet: l'errore sta in linea, sopra
                // la board, e ci resta finché non lo si tocca.
                if let error = board.lastError {
                    Button { board.dismissError() } label: {
                        EMNotice(EMNoticeState(.errore, error))
                    }
                    .buttonStyle(.plain)
                    .emTapTarget(.riga, allargaInLarghezza: true)
                    .accessibilityHint(Text("Tocca per nascondere", bundle: .module))
                }
                Picker("Vista", selection: $mode) {
                    Text("Ticket", bundle: .module).tag(Mode.ticket)
                    Text("Per piatto", bundle: .module).tag(Mode.aggregata)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                // Sempre nello stesso posto, anche quando la riga è già uscita dalla
                // board: chi ha sbagliato tocco lo cerca senza leggere.
                if let tap = board.undoableTap {
                    Button { Task { await board.undoLastTap() } } label: {
                        Label(String(localized: "Annulla: \(tap.line.quantity)× \(tap.line.itemName), \(EMStatus(line: tap.status).label)", bundle: .module),
                              systemImage: "arrow.uturn.backward")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .emTapTarget(.riga, allargaInLarghezza: true)
                    .padding(.horizontal)
                }

                switch mode {
                case .ticket:
                    KitchenTicketBoard(tickets: board.tickets, now: context.date,
                                       thresholds: thresholds) { line in
                        Task { await board.advance(line) }
                    }
                case .aggregata:
                    KitchenAggregateBoard(aggregates: board.aggregates, now: context.date,
                                          thresholds: thresholds)
                }
            }
        }
        .navigationTitle(String(localized: "Cucina · \(board.department)", bundle: .module))
        .task { await board.start() }
        .onDisappear { board.stop() }
        // Il richiamo di una comanda nuova. Rispetta le impostazioni della
        // postazione, ha un volume, pulsa — che in cucina conta piu' dell'aptica,
        // visto che l'iPad non ce l'ha — e si annuncia a VoiceOver, cosa che il
        // tock di sistema non faceva.
        .emFeedback(.richiamo, trigger: board.arrivals)
    }
}
