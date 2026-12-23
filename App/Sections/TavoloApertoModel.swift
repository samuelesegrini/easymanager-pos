import Foundation
import Observation
import SwiftUI
import EMCoreDomain
import EMDesignSystem
import EMOrderTaking

/// Quello che la presa comanda mostra di un tavolo già aperto: che cosa ha già
/// ordinato, e chi è seduto.
///
/// È un aiuto, non una condizione: se non si legge la comanda si prende lo
/// stesso, e a schermo non compare niente di vecchio.
@Observable
@MainActor
final class TavoloApertoModel {
    private(set) var righe: [EMOrderTaking.OrderLine] = []
    private(set) var ospiti: [SeatedGuest] = []
    private var ordine: UUID?

    private let register: any RegisterData
    private let servizio: any ServizioData

    init(register: any RegisterData, servizio: any ServizioData) {
        self.register = register
        self.servizio = servizio
    }

    func carica(ordine nuovo: UUID?) async {
        if nuovo != ordine {
            righe = []
            ospiti = []
            ordine = nuovo
        }
        guard let nuovo else { return }
        async let lette = register.lines(orderID: nuovo)
        async let seduti = servizio.ospiti(ordine: nuovo)
        let (nuoveRighe, nuoviOspiti) = (try? await lette, try? await seduti)
        // Nel frattempo si è passati a un altro tavolo.
        guard ordine == nuovo else { return }
        if let nuoveRighe { righe = nuoveRighe.map(EMOrderTaking.OrderLine.init) }
        if let nuoviOspiti { ospiti = nuoviOspiti }
    }

    /// Le allergie di chi è seduto, da dire prima di tutto il resto.
    var allergie: String? {
        let voci = ospiti.compactMap { ospite in
            ospite.allergies.map { "\(ospite.customerName): \($0)" }
        }
        return voci.isEmpty ? nil : String(localized: "Allergie, \(voci.joined(separator: "; "))")
    }

    /// Chi è seduto, in una riga.
    var chi: String? {
        let voci = ospiti.map { ospite in
            var parti = ospite.tags
            if ospite.visits > 0 {
                parti.append(ospite.visits == 1
                    ? String(localized: "già venuto una volta")
                    : String(localized: "già venuto \(ospite.visits) volte"))
            }
            parti += [ospite.note, ospite.profileNote].compactMap { $0 }.filter { !$0.isEmpty }
            return ([ospite.customerName] + parti).joined(separator: " · ")
        }
        return voci.isEmpty ? nil : voci.joined(separator: "\n")
    }
}

/// La striscia in testa alla presa comanda con chi è seduto. Senza niente da
/// dire non occupa spazio.
struct OspitiDelTavolo: View {
    let model: TavoloApertoModel

    var body: some View {
        if model.chi != nil || model.allergie != nil {
            VStack(alignment: .leading, spacing: 6) {
                if let chi = model.chi {
                    Text(chi).font(.subheadline).lineLimit(3)
                }
                if let allergie = model.allergie {
                    EMNotice(EMNoticeState(.avviso, allergie))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }
}
