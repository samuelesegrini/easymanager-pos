public import SwiftUI
internal import EMDesignSystem
public import EMCore
public import EMHardwareKit

/// Il conto alla cassa: righe, quanto resta, e i modi per incassare. Il "resta" si
/// aggiorna a ogni pagamento; a saldo zero si batte lo scontrino e il tavolo si libera.
public struct CheckoutView: View {
    @State private var model: CheckoutModel
    @State private var splitWays = 2
    @State private var showSettled = false
    @State private var showSuspended = false
    @State private var showCardEntry = false
    @State private var cardCode = ""
    @State private var cardCodeToAttach: String?
    @State private var pointsToRedeem = 0
    @State private var valoreBuono = ""
    @State private var numeroBuoni = 1
    /// Il lettore per la tessera fedeltà. Senza (simulatore, o lettore assente) il
    /// codice si digita: la strada è la stessa, cambia solo l'ingresso.
    private let scanner: (any BarcodeSource)?

    /// Costruisce la schermata di cassa per un ordine.
    /// - Parameters:
    ///   - client: Il client verso il database.
    ///   - orderId: L'ordine da incassare.
    ///   - staffId: Chi sta alla cassa; timbrato su ogni pagamento e documento.
    ///   - fiscal: Il registratore telematico che batte i documenti.
    ///   - terminal: Il terminale di pagamento (POS), o `nil` per POS manuale.
    ///   - scanner: Il lettore per la tessera fedeltà; senza, il codice si digita.
    public init(client: SupabaseClient, orderId: UUID, staffId: UUID?,
                fiscal: any FiscalRegister, terminal: (any PaymentTerminal)?,
                scanner: (any BarcodeSource)? = nil) {
        _model = State(initialValue: CheckoutModel(client: client, orderId: orderId,
            staffId: staffId, fiscal: fiscal, terminal: terminal))
        self.scanner = scanner
    }

    public var body: some View {
        List {
            CheckoutBillSection(bill: model.bill)
            CheckoutOutstandingSection(outstanding: model.outstanding)
            CheckoutCustomerSection(
                model: model,
                pointsToRedeem: $pointsToRedeem,
                scannerAvailable: scanner != nil,
                showCardEntry: $showCardEntry,
                showSuspended: $showSuspended,
                scanCard: scanCard
            )
            CheckoutPaymentSection(
                model: model,
                splitWays: $splitWays,
                valoreBuono: $valoreBuono,
                numeroBuoni: $numeroBuoni
            )
            CheckoutSettlementSection(model: model, showSettled: $showSettled)
            CheckoutFailureSection(message: model.lastError)
        }
        .navigationTitle("Cassa")
        .task { await model.load() }
        .task(id: cardCodeToAttach) {
            guard let code = cardCodeToAttach else { return }
            _ = await model.attachCard(code)
            cardCodeToAttach = nil
        }
        .alert("Conto chiuso", isPresented: $showSettled) {
            Button("OK", role: .cancel) {}
        } message: { Text("Scontrino battuto, tavolo liberato.") }
        .alert("Conto in sospeso", isPresented: $showSuspended) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Lo scontrino è stato battuto come non riscosso. Il tavolo è libero e il conto resta in capo al cliente.")
        }
        .alert("Codice tessera", isPresented: $showCardEntry) {
            TextField("Codice", text: $cardCode)
            Button("Cerca") { attachTypedCard() }
            Button("Annulla", role: .cancel) { cardCode = "" }
        } message: { Text("Digita il codice stampato sulla tessera.") }
    }

    /// Legge un codice dal lettore e lo aggancia al conto.
    private func scanCard() async {
        guard let scanner else { return }
        for await code in scanner.codes {
            _ = await model.attachCard(code)
            break
        }
    }

    private func attachTypedCard() {
        let code = cardCode.trimmingCharacters(in: .whitespacesAndNewlines)
        cardCode = ""
        guard !code.isEmpty else { return }
        cardCodeToAttach = code
    }
}
