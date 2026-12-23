import Foundation
import EMCoreDomain

/// Le prenotazioni di una giornata, come servono prima di aprire.
struct FoglioServizio: Equatable {
    let arrivi: [ServiceSheetRow]

    var coperti: Int { arrivi.reduce(0) { $0 + $1.covers } }
    var senzaTavolo: Int { arrivi.filter { $0.tableName == nil }.count }
    var conAllergie: [ServiceSheetRow] { arrivi.filter { $0.allergies != nil } }

    /// Dalle 4 del mattino alle 4 del giorno dopo: chi prenota a mezzanotte e
    /// mezza appartiene ancora alla sera prima.
    static func giornata(di istante: Date, calendario: Calendar = .current) -> (da: Date, a: Date) {
        let inizio = calendario.startOfDay(for: istante.addingTimeInterval(-4 * 3600))
        let da = calendario.date(bySettingHour: 4, minute: 0, second: 0, of: inizio) ?? inizio
        return (da, calendario.date(byAdding: .day, value: 1, to: da) ?? da.addingTimeInterval(86_400))
    }

    static func tavolo(_ riga: ServiceSheetRow) -> String {
        guard let nome = riga.tableName else { return String(localized: "da assegnare") }
        // Più persone che posti: va aggiunta una sedia, o cambiato il tavolo.
        guard let posti = riga.seats, riga.covers > posti else { return nome }
        return String(localized: "\(nome) (ha \(posti) posti)")
    }

    static func etichette(_ riga: ServiceSheetRow) -> [String] {
        riga.visits > 0
            ? riga.tags + [riga.visits == 1
                ? String(localized: "già venuto una volta")
                : String(localized: "già venuto \(riga.visits) volte")]
            : riga.tags
    }
}
