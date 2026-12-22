import SwiftUI
import EMCoreDomain
import EMDesignSystem

/// Dice che questa app è più vecchia di quello che il database si aspetta.
///
/// Non si chiude: finché l'iPad non si aggiorna, il problema c'è.
struct AvvisoVersione: View {
    let richiesta: AppVersion

    var body: some View {
        EMNotice(EMNoticeState(.avviso, String(localized: "Questa app va aggiornata alla versione \(richiesta.description): fino ad allora qualcosa potrebbe non funzionare. Avvisa il titolare.")))
    }
}

#Preview("App da aggiornare") {
    AvvisoVersione(richiesta: AppVersion(major: 0, minor: 8, patch: 0)).padding()
}
