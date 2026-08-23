import Foundation
import Observation
import EMCoreDomain
import EMDesignSystem

/// La pianta del locale, come stato che si può guidare.
@Observable
@MainActor
final class SalaEditorModel {
    private(set) var sale: [Room] = []
    private(set) var tavoli: [TableStatus] = []
    private(set) var caricamento = false
    var avviso: EMNoticeState?

    private let tables: any FloorAdminData

    init(tables: any FloorAdminData) {
        self.tables = tables
    }

    /// I tavoli di una sala.
    func tavoli(di sala: Room) -> [TableStatus] {
        tavoli.filter { $0.roomId == sala.id }
    }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        do {
            // Una lettura sola: sale e tavoli devono raccontare la stessa
            // pianta, non due istanti diversi.
            let layout = try await tables.layout()
            sale = layout.rooms
            tavoli = layout.tables
            avviso = nil
        } catch {
            avviso = EMNoticeState(.errore, error)
        }
    }
}

/// La scheda di una sala, come stato che si può guidare.
///
/// Il messaggio di una cancellazione rifiutata non è generico: una sala non se
/// ne va se un suo tavolo compare nello storico dei conti, perché quei conti
/// devono continuare a dire su che tavolo sono stati.
@Observable
@MainActor
final class SalaSchedaModel {
    var nome: String
    var ordine: Int
    private(set) var inCorso = false
    private(set) var chiusa = false
    var avviso: EMNoticeState?

    private let tables: any FloorAdminData
    private let sala: Room?

    init(tables: any FloorAdminData, sala: Room?) {
        self.tables = tables
        self.sala = sala
        self.nome = sala?.name ?? ""
        self.ordine = sala?.sort ?? 0
    }

    /// `false` per una sala che non esiste ancora: non si cancella il nulla.
    var esistente: Bool { sala != nil }

    var puoSalvare: Bool {
        !inCorso && !nome.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func salva() async {
        inCorso = true
        defer { inCorso = false }
        do {
            try await tables.saveRoom(
                id: sala?.id ?? UUID(),
                name: nome.trimmingCharacters(in: .whitespaces),
                sort: ordine
            )
            chiusa = true
        } catch {
            avviso = EMNoticeState(.errore, error)
        }
    }

    func elimina() async {
        guard let sala else { return }
        inCorso = true
        defer { inCorso = false }
        do {
            try await tables.deleteRoom(id: sala.id)
            chiusa = true
        } catch {
            avviso = EMNoticeState(.errore, String(localized: """
                Questa sala non si può eliminare: un suo tavolo ha dei conti nello storico.
                """))
        }
    }
}

/// La scheda di un tavolo, come stato che si può guidare.
@Observable
@MainActor
final class TavoloEditorModel {
    /// Le forme che lo schema accetta (`tables.shape`, migrazione `00003`).
    nonisolated static let forme = ["square", "round", "rect"]

    var nome: String
    var posti: Int
    var forma: String
    var x: Double
    var y: Double
    private(set) var inCorso = false
    private(set) var chiusa = false
    var avviso: EMNoticeState?

    private let tables: any FloorAdminData
    private let sala: Room
    private let tavolo: TableStatus?

    init(tables: any FloorAdminData, sala: Room, tavolo: TableStatus?) {
        self.tables = tables
        self.sala = sala
        self.tavolo = tavolo
        self.nome = tavolo?.name ?? ""
        self.posti = tavolo?.seats ?? 4
        self.forma = tavolo?.shape ?? "square"
        self.x = tavolo?.posX ?? 100
        self.y = tavolo?.posY ?? 100
    }

    /// `false` per un tavolo che non esiste ancora.
    var esistente: Bool { tavolo != nil }

    var puoSalvare: Bool {
        !inCorso && !nome.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func salva() async {
        inCorso = true
        defer { inCorso = false }
        do {
            try await tables.saveTable(
                id: tavolo?.tableId ?? UUID(), roomID: sala.id,
                name: nome.trimmingCharacters(in: .whitespaces),
                seats: posti, posX: x, posY: y, shape: forma
            )
            chiusa = true
        } catch {
            // L'unique (room_id, name) è la difesa che conta: due tavoli con lo
            // stesso nome nella stessa sala renderebbero ambigua ogni comanda.
            avviso = EMNoticeState(.errore, String(localized: """
                Non salvato: in questa sala c'è già un tavolo con questo nome.
                """))
        }
    }

    func elimina() async {
        guard let tavolo else { return }
        inCorso = true
        defer { inCorso = false }
        do {
            try await tables.deleteTable(id: tavolo.tableId)
            chiusa = true
        } catch {
            avviso = EMNoticeState(.errore, String(localized: """
                Questo tavolo non si può eliminare: ha dei conti nello storico.
                """))
        }
    }
}
