import Foundation
import Observation
import EMCoreDomain

/// Chi aspetta un tavolo alla porta.
///
/// Il tavolo da dare lo propone il server, che conosce prenotazioni e durate;
/// chi accoglie può sempre sceglierne un altro.
@Observable
@MainActor
final class ListaAttesaModel {
    private(set) var gruppi: [WaitlistEntry] = []
    /// I tavoli di sala liberi adesso, per chi non vuole quello proposto.
    private(set) var liberi: [TableStatus] = []
    private(set) var inCorso = false
    var avviso: String?

    // Il gruppo che si sta aggiungendo.
    var nome = ""
    var coperti = 2
    var telefono = ""
    var nota = ""
    /// Resta lo stesso finché il gruppo non è entrato: ripetere dopo una
    /// risposta persa non lo mette in coda due volte.
    private var idNuovo = UUID()

    private let data: any ServizioData
    private let floor: any FloorAdminData
    private let staffID: UUID?

    init(data: any ServizioData, floor: any FloorAdminData, staffID: UUID?) {
        self.data = data
        self.floor = floor
        self.staffID = staffID
    }

    var puoAggiungere: Bool {
        !nome.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !inCorso
    }

    /// Rilegge la lista. In silenzio la vecchia resta a schermo se la rete cade:
    /// è quello che serve quando si aggiorna da sola.
    func carica(inSilenzio: Bool = false) async {
        do {
            gruppi = try await data.lista()
            if !inSilenzio { avviso = nil }
        } catch {
            if !inSilenzio { avviso = error.displayMessage }
        }
        if let tavoli = try? await floor.openTables() {
            liberi = tavoli.filter { !$0.isCounter && !$0.occupied }
                .sorted { ($0.seats, $0.name) < ($1.seats, $1.name) }
        }
    }

    /// I tavoli liberi che bastano per un gruppo, escluso quello già proposto.
    func alternative(per gruppo: WaitlistEntry) -> [TableStatus] {
        liberi.filter {
            $0.seats >= gruppo.covers && !(gruppo.tableFree && $0.tableId == gruppo.tableId)
        }
    }

    func aggiungi() async {
        guard puoAggiungere else { return }
        inCorso = true
        defer { inCorso = false }
        do {
            try await data.aggiungi(
                id: idNuovo, nome: nome, coperti: coperti,
                telefono: telefono.isEmpty ? nil : telefono, nota: nota.isEmpty ? nil : nota)
        } catch {
            avviso = error.displayMessage
            return
        }
        idNuovo = UUID()
        nome = ""
        coperti = 2
        telefono = ""
        nota = ""
        await carica()
    }

    func rinuncia(_ gruppo: WaitlistEntry) async {
        guard !inCorso else { return }
        inCorso = true
        defer { inCorso = false }
        do {
            try await data.rinuncia(id: gruppo.id)
            await carica()
        } catch {
            avviso = error.displayMessage
        }
    }

    /// Fa sedere un gruppo.
    /// - Returns: Il tavolo con il suo conto aperto, o `nil` se non è riuscito.
    func accomoda(_ gruppo: WaitlistEntry, tavolo: UUID, nome: String) async -> TavoloServito? {
        guard !inCorso else { return nil }
        inCorso = true
        defer { inCorso = false }
        do {
            let ordine = try await data.accomoda(id: gruppo.id, tavolo: tavolo, cameriere: staffID)
            await carica()
            return TavoloServito(tableId: tavolo, name: nome, orderId: ordine, covers: gruppo.covers)
        } catch {
            await carica(inSilenzio: true)
            avviso = error == .backend("EMOCC")
                ? String(localized: "Il tavolo \(nome) è stato appena preso: guarda la nuova proposta.")
                : error.displayMessage
            return nil
        }
    }

    /// Che cosa dire a chi aspetta.
    nonisolated static func proposta(_ gruppo: WaitlistEntry, ora: Date) -> String {
        guard let tavolo = gruppo.tableName else {
            return String(localized: "Per ora nessun tavolo adatto")
        }
        if gruppo.tableFree {
            return gruppo.needsCleaning
                ? String(localized: "Tavolo \(tavolo), da pulire")
                : String(localized: "Tavolo \(tavolo) libero")
        }
        let minuti = Int(((gruppo.freeAt ?? ora).timeIntervalSince(ora) / 60).rounded())
        // Dieci minuti è quello che il server dice quando non lo sa davvero.
        guard minuti > 10 else { return String(localized: "Tavolo \(tavolo) fra poco") }
        let arrotondati = Int((Double(minuti) / 5).rounded(.up)) * 5
        return String(localized: "Tavolo \(tavolo) fra circa \(arrotondati) min")
    }
}
