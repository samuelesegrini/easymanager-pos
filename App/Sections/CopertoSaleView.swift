import SwiftUI
import EMCore
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney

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
                    } onCounterChange: { banco in
                        await salvaBanco(room: room, isCounter: banco)
                    }
                }
            } header: {
                Text("Coperto per sala", bundle: .main)
            } footer: {
                Text("Si applica ai tavoli aperti da ora in poi: i conti già aperti tengono la tariffa con cui sono nati. Una sala di banco non compare sulla mappa: i suoi tavoli sono gli slot dove la cassa parcheggia gli scontrini.",
                     bundle: .main)
            }

            if let errore {
                Section {
                    EMNotice(EMNoticeState(.errore, errore))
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

    private func salvaBanco(room: Room, isCounter: Bool) async {
        do {
            try await MenuRepository(client: client)
                .setCounterRoom(roomId: room.id, isCounter: isCounter)
            errore = nil
            await load()
        } catch {
            // Il guardiano `prevent_room_config_change` è fail-closed: fuori
            // dall'admin questa colonna non si tocca, e va detto invece di
            // lasciare a schermo un interruttore che sembra acceso.
            errore = "Banco non impostato: \(error.localizedDescription)"
            await load()
        }
    }
}

/// Una riga di sala col suo coperto in euro.
private struct RigaCoperto: View {
    @Binding var room: Room
    let onCommit: (Int) async -> Void
    let onCounterChange: (Bool) async -> Void
    @State private var euro: Decimal = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            campoCoperto
            Toggle(isOn: Binding(get: { room.isCounter },
                                 set: { banco in Task { await onCounterChange(banco) } })) {
                Text("Sala banco", bundle: .main).font(.subheadline)
            }
        }
    }

    private var campoCoperto: some View {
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
                    Task { await onCommit(Money(euro: euro).cents) }
                } label: {
                    Label(String(localized: "Salva", bundle: .main),
                          systemImage: "checkmark.circle.fill")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
                .disabled(Money(euro: euro).cents == room.coverChargeCents)
            }
        }
        .onAppear { euro = Money(cents: room.coverChargeCents).euro }
    }

}
