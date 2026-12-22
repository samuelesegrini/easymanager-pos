import CoreImage.CIFilterBuiltins
import EMDesignSystem
import SwiftUI

/// Il cliente sta pagando su un lettore in rete, o deve inquadrare il QR.
///
/// Non si chiude trascinandola: finché c'è, un importo è fuori e il conto è fermo.
struct AttesaPagamentoView: View {
    let richiesta: AttesaPagamento.Richiesta
    let attesa: AttesaPagamento

    var body: some View {
        VStack(spacing: 24) {
            Text(richiesta.nome).font(.headline)
            EMMoneyText(cents: richiesta.importo.cents).font(.largeTitle.bold())
            if let qr = richiesta.qr, let immagine = Self.immagine(qr) {
                Image(decorative: immagine, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 280)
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
            ProgressView()
            Button(attesa.annullata ? "Annullo in corso…" : "Annulla il pagamento", role: .destructive) {
                attesa.annulla()
            }
            .disabled(attesa.annullata)
            .emTapTarget(.riga)
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .interactiveDismissDisabled()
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
