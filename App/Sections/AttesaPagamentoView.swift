import CoreImage.CIFilterBuiltins
import EMDesignSystem
import SwiftUI

/// Il cliente sta pagando su un lettore in rete, o deve inquadrare il QR.
///
/// Non si chiude trascinandola: finché c'è, un importo è fuori e il conto è fermo.
struct AttesaPagamentoView: View {
    let richiesta: AttesaPagamento.Richiesta
    let attesa: AttesaPagamento
    @Environment(\.dynamicTypeSize) private var testo

    var body: some View {
        // Con il testo molto grande scorre: è il QR che non deve rimpicciolire.
        ScrollView { contenuto.frame(maxWidth: .infinity) }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
            // Fuori da ciò che scorre: annullare si deve poter fare sempre.
            .safeAreaInset(edge: .bottom) { annulla.padding().frame(maxWidth: .infinity).background(.bar) }
            .interactiveDismissDisabled()
    }

    private var annulla: some View {
        Button(attesa.annullata ? "Annullo in corso…" : "Annulla il pagamento", role: .destructive) {
            attesa.annulla()
        }
        .disabled(attesa.annullata)
        .emTapTarget(.riga)
    }

    private var contenuto: some View {
        VStack(spacing: 24) {
            // Con il testo molto grande il codice va per primo: il cliente deve
            // poterlo inquadrare senza che nessuno scorra.
            if !primaIlCodice { importo }
            if let qr = richiesta.qr, let immagine = Self.immagine(qr) {
                Image(decorative: immagine, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 260, height: 260)
                    .padding()
                    // Il lettore del telefono vuole il chiaro intorno, anche di notte.
                    .background(.white, in: .rect(cornerRadius: 12))
                    .accessibilityElement()
                    .accessibilityLabel("Codice QR del pagamento")
                Text("Il cliente inquadra il codice con la sua app.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Il cliente paga sul lettore.")
                    .foregroundStyle(.secondary)
            }
            if primaIlCodice { importo }
            ProgressView()
        }
        .multilineTextAlignment(.center)
        .padding(32)
    }

    private var primaIlCodice: Bool { richiesta.qr != nil && testo.isAccessibilitySize }

    @ViewBuilder
    private var importo: some View {
        Text(richiesta.nome).font(.headline)
        Text(EMMoneyFormat.testo(cents: richiesta.importo.cents))
            .font(.largeTitle.bold())
            .monospacedDigit()
    }

    static func immagine(_ testo: String) -> CGImage? {
        let filtro = CIFilter.qrCodeGenerator()
        filtro.message = Data(testo.utf8)
        filtro.correctionLevel = "M"
        guard let uscita = filtro.outputImage else { return nil }
        return CIContext().createCGImage(uscita, from: uscita.extent)
    }
}

#if DEBUG
#Preview("Lettore") {
    AttesaPagamentoView(
        richiesta: .init(nome: "SumUp banco", importo: .init(cents: 4_250), qr: nil), attesa: AttesaPagamento())
}

#Preview("QR") {
    AttesaPagamentoView(
        richiesta: .init(nome: "Satispay", importo: .init(cents: 4_250), qr: "S6Y-PAY--PROVA"),
        attesa: AttesaPagamento())
}
#endif
