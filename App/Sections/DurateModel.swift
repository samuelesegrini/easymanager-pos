import Foundation
import Observation
import EMCoreDomain

/// Quanto restano i tavoli, per fascia di coperti: misurato dai conti chiusi, o
/// scritto a mano da chi conosce il locale.
@Observable
@MainActor
final class DurateModel {
    struct Fascia: Identifiable, Equatable {
        let daCoperti: Int
        var aMano: Bool
        var minuti: Int
        /// I conti da cui viene la durata misurata.
        let conti: Int

        var id: Int { daCoperti }

        var titolo: String {
            switch daCoperti {
            case 1: String(localized: "1 o 2 coperti")
            case 3: String(localized: "3 o 4 coperti")
            case 5: String(localized: "5 o 6 coperti")
            default: String(localized: "Da 7 coperti in su")
            }
        }
    }

    /// Con meno conti di questi il server resta sulle due ore.
    static let contiMinimi = 20

    var fasce: [Fascia] = []
    private var salvate: [Fascia] = []
    private(set) var caricamento = false
    private(set) var salvataggio = false
    private(set) var finito = false
    var avviso: String?

    private let data: any ServizioData

    init(data: any ServizioData) {
        self.data = data
    }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        do {
            fasce = try await data.durate().filter { $0.roomId == nil }
                .sorted { $0.minCovers < $1.minCovers }
                .map { Fascia(daCoperti: $0.minCovers, aMano: $0.manual, minuti: $0.minutes, conti: $0.samples) }
            salvate = fasce
            avviso = nil
        } catch {
            avviso = error.displayMessage
        }
    }

    /// Scrive solo le fasce toccate.
    func salva() async {
        salvataggio = true
        defer { salvataggio = false }
        for (nuova, vecchia) in zip(fasce, salvate)
        where nuova.aMano != vecchia.aMano || (nuova.aMano && nuova.minuti != vecchia.minuti) {
            do {
                try await data.imposta(daCoperti: nuova.daCoperti, minuti: nuova.aMano ? nuova.minuti : nil)
            } catch {
                avviso = error.displayMessage
                return
            }
        }
        avviso = nil
        finito = true
    }

    /// Che cosa dice la durata misurata di una fascia.
    func misura(_ fascia: Fascia) -> String {
        guard fascia.conti >= Self.contiMinimi else {
            return String(localized: "Due ore: i conti chiusi sono ancora \(fascia.conti)")
        }
        // Se era scritta a mano, quella misurata si conosce solo dopo aver salvato.
        guard let prima = salvate.first(where: { $0.id == fascia.id }), !prima.aMano else {
            return String(localized: "Misurata su \(fascia.conti) conti")
        }
        return String(localized: "\(Self.durata(prima.minuti)), misurata su \(fascia.conti) conti")
    }

    nonisolated static func durata(_ minuti: Int) -> String {
        Duration.seconds(minuti * 60).formatted(
            .units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
