import SwiftUI
import EMDesignSystem

/// Dice che i dati sullo schermo non sono quelli del locale.
///
/// Non si chiude: chi crede di battere un conto vero deve accorgersene.
struct AvvisoProva: View {
    var body: some View {
        EMNotice(EMNoticeState(.avviso, String(localized: "Ambiente di prova: comande e incassi non sono del locale.")))
    }
}

#Preview("Ambiente di prova") {
    AvvisoProva().padding()
}
