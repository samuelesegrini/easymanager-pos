import Foundation
import Observation
import EMCoreDomain

/// Le vendite chiuse senza scontrino, e i totali per la procedura di emergenza.
@Observable
@MainActor
final class DaRegolarizzareModel {
    /// Il totale di una giornata a un'aliquota: una riga da riportare nel portale.
    struct Totale: Identifiable, Equatable {
        let giornata: Date
        let aliquota: Double
        let lordoCents: Int
        var id: String { "\(giornata.timeIntervalSinceReferenceDate)-\(aliquota)" }

        /// L'imponibile scorporato dal totale della giornata, non dalla somma
        /// degli scorpori: gli arrotondamenti non si accumulano.
        var imponibileCents: Int { Int((Double(lordoCents) / (1 + aliquota / 100)).rounded()) }
    }

    private(set) var documenti: [FiscalDocument] = []
    private(set) var conti: [UnfiscalizedOrder] = []
    private(set) var caricato = false
    private(set) var inCorso = false
    var avviso: String?

    private let data: any RegolarizzazioneData
    private let adesso: @Sendable () -> Date

    init(data: any RegolarizzazioneData, adesso: @escaping @Sendable () -> Date = Date.init) {
        self.data = data
        self.adesso = adesso
    }

    var totali: [Totale] { Self.totali(documenti) }

    /// Quante cose aspettano un documento.
    var quante: Int { documenti.count + conti.count }

    nonisolated static func totali(_ documenti: [FiscalDocument]) -> [Totale] {
        struct Chiave: Hashable { let giornata: Date; let aliquota: Double }
        var somme: [Chiave: Int] = [:]
        for documento in documenti {
            for parte in documento.vatBreakdown ?? [] {
                somme[Chiave(giornata: documento.docDate, aliquota: parte.rate), default: 0] += parte.grossCents
            }
        }
        return somme
            .map { Totale(giornata: $0.key.giornata, aliquota: $0.key.aliquota, lordoCents: $0.value) }
            .sorted { ($0.giornata, $0.aliquota) < ($1.giornata, $1.aliquota) }
    }

    func carica() async {
        let oggi = adesso()
        let inizio = ReportModel.calendario.date(byAdding: .day, value: -90, to: oggi) ?? oggi
        do {
            documenti = try await data.inEmergenza()
            conti = try await data.senzaDocumento(from: inizio, to: oggi)
            caricato = true
            avviso = nil
        } catch {
            avviso = error.displayMessage
        }
    }

    @discardableResult
    func regolarizza(_ documento: FiscalDocument, riferimento: String) async -> Bool {
        let riferimento = riferimento.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !riferimento.isEmpty, !inCorso else { return false }
        inCorso = true
        defer { inCorso = false }
        do {
            try await data.regolarizza(documentID: documento.id, riferimento: riferimento)
        } catch {
            avviso = error.displayMessage
            return false
        }
        await carica()
        return true
    }
}
