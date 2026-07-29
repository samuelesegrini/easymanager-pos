import SwiftUI
import EMCore
#if canImport(AudioToolbox)
import AudioToolbox
#endif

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

    public init(client: SupabaseClient, department: String,
                thresholds: WaitThresholds = .standard) {
        _board = State(initialValue: KitchenBoard(client: client, department: department,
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
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal).padding(.vertical, 8)
                            .background(.red.opacity(0.25))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Tocca per nascondere", bundle: .module))
                }
                Picker("Vista", selection: $mode) {
                    Text("Ticket", bundle: .module).tag(Mode.ticket)
                    Text("Per piatto", bundle: .module).tag(Mode.aggregata)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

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
        .onDisappear { Task { await board.stop() } }
        .onChange(of: board.arrivals) { _, _ in
            #if canImport(AudioToolbox)
            AudioServicesPlaySystemSound(1007)   // "Tock": nuova comanda al passe
            #endif
        }
    }
}
