import Foundation
import Observation
import EMCoreDomain
import EMDesignSystem

/// La pianta di una sala, con i tavoli che si spostano a mano.
///
/// Fino a qui la posizione di un tavolo si scriveva con due contatori,
/// «sinistra 340, alto 120», senza mai vederla: nessuna schermata disegnava i
/// tavoli dove stavano. Qui si trascinano, e si salvano tutti insieme.
///
/// Le regole stanno nel modello perché si possano provare senza una vista: la
/// griglia a cui si aggancia un tavolo, i bordi oltre i quali non esce, e che
/// un salvataggio a metà non perda gli spostamenti che non sono passati.
@Observable
@MainActor
final class MappaSalaModel {
    /// Un punto sulla pianta, nelle unità salvate in `tables.pos_x/pos_y`.
    struct Punto: Equatable, Sendable {
        var x: Double
        var y: Double
    }

    /// Il passo della griglia: un tavolo spostato a mano non finisce mai a
    /// 341,7, che allineato a occhio è sempre un pixel storto.
    nonisolated static let passo = 10.0
    /// Fin dove la pianta arriva: lo stesso limite dell'editor del tavolo.
    nonisolated static let limite = 0.0...2000.0

    let sala: Room
    private(set) var tavoli: [TableStatus]
    private(set) var posizioni: [UUID: Punto]
    private(set) var modificati: Set<UUID> = []
    private(set) var inCorso = false
    var avviso: EMNoticeState?

    private let tables: any FloorAdminData
    private var originali: [UUID: Punto]

    init(tables: any FloorAdminData, sala: Room, tavoli: [TableStatus]) {
        self.tables = tables
        self.sala = sala
        let dellaSala = tavoli.filter { $0.roomId == sala.id }
        self.tavoli = dellaSala
        let punti = Dictionary(uniqueKeysWithValues: dellaSala.map {
            ($0.tableId, Punto(x: $0.posX, y: $0.posY))
        })
        self.posizioni = punti
        self.originali = punti
    }

    /// Ci sono spostamenti da salvare.
    var haModifiche: Bool { !modificati.isEmpty }

    /// Dove si disegna un tavolo adesso.
    func posizione(_ tavolo: TableStatus) -> Punto {
        posizioni[tavolo.tableId] ?? Punto(x: tavolo.posX, y: tavolo.posY)
    }

    /// L'ingombro della pianta: fin dove arrivano i tavoli, più un margine per
    /// poterne trascinare uno oltre l'ultimo.
    var estensione: Punto {
        let margine = 200.0
        let x = posizioni.values.map(\.x).max() ?? 0
        let y = posizioni.values.map(\.y).max() ?? 0
        return Punto(x: min(x + margine, Self.limite.upperBound),
                     y: min(y + margine, Self.limite.upperBound))
    }

    /// Sposta un tavolo, agganciandolo alla griglia e tenendolo dentro la pianta.
    /// - Parameters:
    ///   - tavolo: Il tavolo spostato.
    ///   - punto: Dove l'ha lasciato il dito, nelle unità della pianta.
    func sposta(_ tavolo: TableStatus, a punto: Punto) {
        let agganciato = Punto(x: Self.aggancia(punto.x), y: Self.aggancia(punto.y))
        posizioni[tavolo.tableId] = agganciato
        if agganciato == originali[tavolo.tableId] {
            modificati.remove(tavolo.tableId)
        } else {
            modificati.insert(tavolo.tableId)
        }
    }

    /// Rimette tutti i tavoli dov'erano all'ultimo salvataggio.
    func annulla() {
        posizioni = originali
        modificati = []
        avviso = nil
    }

    /// Salva le posizioni cambiate, un tavolo alla volta.
    ///
    /// Un tavolo che non passa resta fra i modificati, con la posizione nuova a
    /// schermo: ripremere «Salva» riprova solo quelli. Quelli passati diventano
    /// il nuovo punto di partenza.
    func salva() async {
        guard !inCorso, haModifiche else { return }
        inCorso = true
        defer { inCorso = false }
        avviso = nil
        var falliti = 0
        var ultimoErrore: AdminDataFailure?
        for tavolo in tavoli where modificati.contains(tavolo.tableId) {
            let punto = posizione(tavolo)
            do {
                try await tables.saveTable(
                    id: tavolo.tableId, roomID: tavolo.roomId, name: tavolo.name,
                    seats: tavolo.seats, posX: punto.x, posY: punto.y, shape: tavolo.shape
                )
                originali[tavolo.tableId] = punto
                modificati.remove(tavolo.tableId)
            } catch {
                falliti += 1
                ultimoErrore = error
            }
        }
        if let ultimoErrore {
            avviso = falliti == 1
                ? EMNoticeState(.errore, ultimoErrore)
                : EMNoticeState(.errore, String(
                    localized: "\(falliti) tavoli non salvati: \(ultimoErrore.messaggioPerOperatore)"))
        } else {
            avviso = EMNoticeState(.conferma, String(localized: "Pianta salvata."))
        }
    }

    nonisolated static func aggancia(_ valore: Double) -> Double {
        let agganciato = (valore / passo).rounded() * passo
        return min(max(agganciato, limite.lowerBound), limite.upperBound)
    }
}
