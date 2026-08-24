import Foundation
import Observation
import EMCoreDomain

/// Il coperto delle sale e lo slot di banco, come stato che si può guidare.
///
/// Sono due colonne che il server difende con un trigger fail-closed: fuori
/// dall'amministrazione non si toccano. Quel che conta qui è che un rifiuto si
/// dica e si rilegga, invece di lasciare a schermo un valore che il server non
/// ha preso.
@Observable
@MainActor
final class CopertoSaleModel {
    private(set) var sale: [Room] = []
    private(set) var caricamento = false
    var avviso: String?

    private let floor: any FloorAdminData

    init(floor: any FloorAdminData) {
        self.floor = floor
    }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        do {
            sale = try await floor.rooms()
        } catch {
            avviso = String(localized: "Sale non caricate: \(error.displayMessage)")
        }
    }

    func salva(sala: Room, centesimi: Int) async {
        var caduta: String?
        do {
            try await floor.setCoverCharge(roomID: sala.id, cents: centesimi)
        } catch {
            caduta = String(localized: "Coperto non salvato: \(error.displayMessage)")
        }
        await rileggi(dopo: caduta)
    }

    func salvaBanco(sala: Room, isBanco: Bool) async {
        var caduta: String?
        do {
            try await floor.setCounterRoom(roomID: sala.id, isCounter: isBanco)
        } catch {
            caduta = String(localized: "Banco non impostato: \(error.displayMessage)")
        }
        await rileggi(dopo: caduta)
    }

    /// Rilegge dopo una scrittura, e lascia parlare la scrittura.
    ///
    /// Si rilegge dal server invece di fidarsi: così a schermo c'è quello che è
    /// stato salvato davvero, non quello che si è digitato. Ma se la scrittura
    /// era caduta, il suo messaggio vince: dire «sale non caricate» a chi ha
    /// appena premuto Salva gli fa credere che il coperto sia passato.
    private func rileggi(dopo caduta: String?) async {
        await carica()
        if let caduta { avviso = caduta }
    }
}
