import SwiftUI
import EMCore
import EMHardwareKit

/// Il coperto per sala: quanto si addebita a persona in ciascuna sala.
///
/// Sta nella sezione Menù perché il coperto è un prezzo, e perché è lì che il
/// titolare va quando deve toccare quanto costa qualcosa. Zero significa
/// «nessun coperto» e non lascia traccia nel conto.
///
/// La tariffa si congela sull'ordine al momento dell'apertura: cambiarla qui
/// non tocca i tavoli già seduti, solo quelli che si apriranno dopo.
struct CopertoSaleView: View {
    let client: SupabaseClient
    @State private var rooms: [Room] = []
    @State private var loading = false
    @State private var errore: String?

    var body: some View {
        List {
            Section {
                ForEach($rooms) { $room in
                    RigaCoperto(room: $room) { nuovo in
                        await salva(room: room, cents: nuovo)
                    }
                }
            } header: {
                Text("Coperto per sala", bundle: .main)
            } footer: {
                Text("Si applica ai tavoli aperti da ora in poi: i conti già aperti tengono la tariffa con cui sono nati.",
                     bundle: .main)
            }

            if let errore {
                Section {
                    Text(errore).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(Text("Coperto", bundle: .main))
        .task { await load() }
        .overlay { if loading && rooms.isEmpty { ProgressView() } }
        .overlay {
            if !loading && rooms.isEmpty {
                ContentUnavailableView(
                    String(localized: "Nessuna sala configurata", bundle: .main),
                    systemImage: "square.grid.2x2")
            }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            rooms = try await TableRepository(client: client).rooms()
        } catch {
            errore = "Sale non caricate: \(error.localizedDescription)"
        }
    }

    private func salva(room: Room, cents: Int) async {
        do {
            try await MenuRepository(client: client)
                .setCoverCharge(roomId: room.id, cents: cents)
            errore = nil
            // Si rilegge dal server invece di fidarsi: così a schermo c'è quello
            // che è stato salvato davvero, non quello che si è digitato.
            await load()
        } catch {
            // La policy consente l'update del coperto, ma un trigger fail-closed
            // blocca qualunque altra colonna: se l'errore arriva qui, è meglio
            // dirlo che lasciare a schermo un valore che il server non ha preso.
            errore = "Coperto non salvato: \(error.localizedDescription)"
            await load()
        }
    }
}

/// Una riga di sala col suo coperto in euro.
private struct RigaCoperto: View {
    @Binding var room: Room
    let onCommit: (Int) async -> Void
    @State private var euro: Decimal = 0

    var body: some View {
        LabeledContent(room.name) {
            HStack {
                // L'utente digita euro, il modello conserva centesimi interi.
                TextField(String(localized: "Coperto", bundle: .main),
                          value: $euro, format: .currency(code: "EUR"))
                    .multilineTextAlignment(.trailing)
                    .labelsHidden()
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif

                // Il tastierino decimale di iOS non ha il tasto Invio, quindi
                // `onSubmit` non si attiverebbe mai: senza questo bottone il
                // valore digitato non partirebbe e la schermata sembrerebbe
                // funzionare senza salvare niente.
                Button {
                    Task { await onCommit(Self.centesimi(daEuro: euro)) }
                } label: {
                    Label(String(localized: "Salva", bundle: .main),
                          systemImage: "checkmark.circle.fill")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
                .disabled(Self.centesimi(daEuro: euro) == room.coverChargeCents)
            }
        }
        .onAppear { euro = Decimal(room.coverChargeCents) / 100 }
    }

    /// `Decimal` e non `Double`: il denaro resta esatto fino all'arrotondamento,
    /// che è al centesimo e a metà si allontana da zero.
    static func centesimi(daEuro euro: Decimal) -> Int {
        var scalato = euro * 100
        var arrotondato = Decimal()
        NSDecimalRound(&arrotondato, &scalato, 0, .plain)
        return NSDecimalNumber(decimal: arrotondato).intValue
    }
}
