public import SwiftUI

/// Quanto dev'essere grande una cosa che si tocca.
///
/// Tre misure e non una, perché una riga d'elenco in amministrazione e il tasto
/// «Invia comanda» non hanno lo stesso peso né lo stesso contesto: la prima si
/// legge seduti, il secondo si preme di fretta e con le dita bagnate.
public enum EMTapTarget: Sendable, CaseIterable {
    /// 44 pt — il minimo delle HIG: liste in amministrazione, controlli secondari.
    case compatto
    /// 56 pt — le righe operative: KDS, comanda, piastrelle della sala.
    case riga
    /// 72 pt — le azioni grosse e quelle irreversibili.
    case primario

    /// La misura in punti, prima dello scalamento col Dynamic Type.
    public var base: CGFloat {
        switch self {
        case .compatto: 44
        case .riga: 56
        case .primario: 72
        }
    }
}

private struct EMTapTargetModifier: ViewModifier {
    let scala: EMTapTarget
    let allargaInLarghezza: Bool
    @ScaledMetric private var fattore: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .frame(minWidth: allargaInLarghezza ? nil : scala.base * fattore,
                   maxWidth: allargaInLarghezza ? .infinity : nil,
                   minHeight: scala.base * fattore)
            // Senza questo l'area cresce ma la zona sensibile no: il bersaglio
            // sembra grande e continua a mancare i tocchi ai bordi. È l'errore
            // silenzioso che rende inutile metà del lavoro sui tap target.
            .contentShape(Rectangle())
    }
}

public extension View {
    /// Porta il controllo alla misura minima della scala indicata, e ne rende
    /// sensibile tutta l'area.
    ///
    /// La misura segue il Dynamic Type: cresce col testo invece di tagliarlo.
    /// - Parameters:
    ///   - scala: quanto conta questo controllo.
    ///   - allargaInLarghezza: `true` per occupare tutta la riga.
    func emTapTarget(_ scala: EMTapTarget,
                     allargaInLarghezza: Bool = false) -> some View {
        modifier(EMTapTargetModifier(scala: scala, allargaInLarghezza: allargaInLarghezza))
    }
}
