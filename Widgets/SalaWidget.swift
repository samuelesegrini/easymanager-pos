import WidgetKit
import SwiftUI
import EMCoreDomain

/// Una voce della timeline: la data e l'ultima istantanea di sala (se presente).
struct SalaEntry: TimelineEntry {
    let date: Date
    let snapshot: SalaSnapshot?
}

/// Fornisce le voci al widget leggendo la ``SalaSnapshot`` dall'App Group.
///
/// Non fa rete: il widget non ha la sessione Supabase. L'app ripubblica
/// l'istantanea (per esempio quando Siri chiede i tavoli liberi); qui la si
/// rilegge e si ricontrolla comunque entro 15 minuti.
struct SalaProvider: TimelineProvider {
    func placeholder(in context: Context) -> SalaEntry {
        SalaEntry(date: Date(), snapshot: SalaSnapshot(freeTables: 3, totalTables: 8, updatedAt: Date()))
    }

    func getSnapshot(in context: Context, completion: @escaping (SalaEntry) -> Void) {
        completion(SalaEntry(date: Date(), snapshot: SalaSnapshotStore.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SalaEntry>) -> Void) {
        let entry = SalaEntry(date: Date(), snapshot: SalaSnapshotStore.read())
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(900))))
    }
}

/// La faccia del widget: un numero grande di tavoli liberi, o un invito ad aprire
/// l'app se non c'è ancora un'istantanea.
struct SalaWidgetView: View {
    let entry: SalaEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Sala", systemImage: "tablecells")
                .font(.caption).foregroundStyle(.secondary)
            if let s = entry.snapshot {
                Text("\(s.freeTables)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                // Il conteggio sceglie singolare/plurale nel catalogo ma non si
                // ripete qui: è già il numero grande qui sopra.
                Text("\(s.freeTables) tavoli liberi su \(s.totalTables)")
                    .font(.caption)
            } else {
                Text("—").font(.system(size: 44, weight: .bold, design: .rounded))
                Text("Apri l'app per aggiornare")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct SalaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SalaWidget", provider: SalaProvider()) { entry in
            SalaWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "easymanager://sala"))
        }
        .configurationDisplayName("Tavoli liberi")
        .description("Quanti tavoli sono liberi in sala.")
        .supportedFamilies([.systemSmall])
    }
}

@main
struct EasyManagerWidgetsBundle: WidgetBundle {
    var body: some Widget { SalaWidget() }
}
