public import SwiftUI
internal import EMDesignSystem
public import EMCore
public import EMHardwareKit
public import EMFiscalIT
public import EMMoney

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
    @State private var fiscalConfirmation: CheckoutFiscalConfirmation?
    @State private var fiscalPreviewRequest: CheckoutFiscalPreviewRequest?
    @State private var cashDrawerError: String?
    /// Il lettore per la tessera fedeltà. Senza (simulatore, o lettore assente) il
    /// codice si digita: la strada è la stessa, cambia solo l'ingresso.
    private let scanner: (any ScanDevice)?
    private let configuration: CheckoutConfiguration
    private let openCashDrawer: (() async throws -> Void)?

    /// Costruisce la schermata di cassa per un ordine.
    /// - Parameters:
    ///   - client: Il client EMCore già configurato dall'app host.
    ///   - orderId: L'ordine da incassare.
    ///   - staffId: Chi sta alla cassa; timbrato su ogni pagamento e documento.
    ///   - fiscal: Il registratore telematico che batte i documenti.
    ///   - terminal: Il terminale di pagamento (POS), o `nil` per POS manuale.
    ///   - scanner: Il lettore per la tessera fedeltà; senza, il codice si digita.
    ///   - configuration: Le regole operative della postazione: scenario, profilo
    ///     fiscale, metodi di pagamento abilitati e conferme richieste.
    ///   - openCashDrawer: Come aprire il cassetto, se la postazione ne ha uno;
    ///     `nil` nasconde del tutto la sezione.
    public init(
        client: EMCoreClient,
        orderId: UUID,
        staffId: UUID?,
        fiscal: any FiscalDevice,
        terminal: (any PaymentDevice)?,
        scanner: (any ScanDevice)? = nil,
        configuration: CheckoutConfiguration = .standard,
        openCashDrawer: (() async throws -> Void)? = nil
    ) {
        _model = State(initialValue: CheckoutModel(client: client, orderId: orderId,
            staffId: staffId, fiscal: fiscal, terminal: terminal, configuration: configuration))
        self.scanner = scanner
        self.configuration = configuration
        self.openCashDrawer = openCashDrawer
    }

    /// Costruisce la UI standard di checkout intorno a un modello posseduto dal chiamante.
    ///
    /// Usa questo inizializzatore quando l'app host fornisce data store custom o
    /// vuole condividere un modello di checkout fra più superfici.
    public init(
        model: CheckoutModel,
        scanner: (any ScanDevice)? = nil,
        openCashDrawer: (() async throws -> Void)? = nil
    ) {
        _model = State(initialValue: model)
        self.scanner = scanner
        self.configuration = model.checkoutConfiguration
        self.openCashDrawer = openCashDrawer
    }

    public var body: some View {
        // Una sola lettura del modello per passaggio di `body`. Leggendo le
        // proiezioni sezione per sezione, `checkoutCapabilities()` veniva
        // rivalutata dieci volte a ogni ridisegno.
        let state = model.screenState
        let actions = CheckoutActions.live(
            model,
            scanCard: scanCard,
            settle: requestSettlement,
            suspend: requestSuspension
        )
        List {
            CheckoutGuidanceSection(
                phase: state.phase,
                recommendation: state.recommendedAction,
                actions: actions,
                scannerAvailable: scanner != nil,
                showCardEntry: $showCardEntry
            )
            CheckoutBillSection(bill: state.bill)
            CheckoutOutstandingSection(outstanding: state.outstanding)
            CheckoutRegisterSummarySection(summary: state.registerSummary)
            CheckoutVoidLastPaymentSection(
                hasPayments: state.hasPayments,
                canVoid: state.canVoidLastPayment,
                voidLastPayment: actions.voidLastPayment
            )
            CheckoutAdjustmentSection(
                discount: state.discount,
                maximumDiscount: state.maximumDiscount,
                tip: state.tip,
                grossTotal: state.bill.grossTotal,
                outstanding: state.outstanding,
                isEnabled: state.supportsAdjustments,
                applyDiscount: { await actions.applyDiscount($0, $1) },
                recordTip: { await actions.recordTip($0) }
            )
            CheckoutCustomerSection(
                customer: state.customer,
                capabilities: state.capabilities,
                redeemablePoints: state.redeemablePoints,
                isSuspended: state.isSuspended,
                actions: actions,
                pointsToRedeem: $pointsToRedeem,
                scannerAvailable: scanner != nil,
                showCardEntry: $showCardEntry
            )
            CheckoutPaymentSection(
                state: state,
                actions: actions,
                paymentPolicy: configuration.paymentPolicy,
                splitWays: $splitWays,
                valoreBuono: $valoreBuono,
                numeroBuoni: $numeroBuoni
            )
            CheckoutFiscalPreviewRequestSection(
                capabilities: state.capabilities,
                request: $fiscalPreviewRequest
            )
            CheckoutSettlementSection(
                capabilities: state.capabilities,
                isSuspended: state.isSuspended,
                settle: requestSettlement
            )
            CheckoutCashDrawerSection(openCashDrawer: openCashDrawer, errorMessage: $cashDrawerError)
            if state.showsOperatorDiagnostics {
                CheckoutOperatorToolsSection(
                    lockStatus: state.sessionLockStatus,
                    notes: state.operatorNotes,
                    offlineCommands: state.offlineCommands,
                    addNote: actions.addOperatorNote,
                    clearOfflineCommands: actions.clearOfflineCommands
                )
            }
            CheckoutFailureSection(message: state.errorMessage)
            CheckoutRepairSection(suggestions: state.repairSuggestions, reload: actions.load)
            CheckoutReadinessSection(
                scenario: state.scenario,
                settlementIssues: state.settlementReadiness.issues,
                suspensionIssues: state.suspensionReadiness.issues
            )
            if state.showsOperatorDiagnostics {
                CheckoutEventLogSection(events: state.eventLog)
            }
        }
        .navigationTitle(String(localized: "Cassa", bundle: .module))
        .task(name: "EMCheckout.CheckoutView.load") { await model.load() }
        .task(id: cardCodeToAttach, name: "EMCheckout.CheckoutView.attachCard") {
            guard let code = cardCodeToAttach else { return }
            _ = await model.attachCard(code)
            cardCodeToAttach = nil
        }
        .alert(String(localized: "Conto chiuso", bundle: .module), isPresented: $showSettled) {
            Button(String(localized: "OK", bundle: .module), role: .cancel) {}
        } message: { Text("Scontrino battuto, tavolo liberato.", bundle: .module) }
        .alert(String(localized: "Conto in sospeso", bundle: .module), isPresented: $showSuspended) {
            Button(String(localized: "OK", bundle: .module), role: .cancel) {}
        } message: {
            Text("Lo scontrino è stato battuto come non riscosso. Il tavolo è libero e il conto resta in capo al cliente.", bundle: .module)
        }
        .alert(String(localized: "Codice tessera", bundle: .module), isPresented: $showCardEntry) {
            TextField(String(localized: "Codice", bundle: .module), text: $cardCode)
            Button(String(localized: "Cerca", bundle: .module)) { attachTypedCard() }
            Button(String(localized: "Annulla", bundle: .module), role: .cancel) { cardCode = "" }
        } message: { Text("Digita il codice stampato sulla tessera.", bundle: .module) }
        .confirmationDialog(
            fiscalConfirmation?.title ?? "",
            item: $fiscalConfirmation,
            titleVisibility: .visible
        ) { confirmation in
            Button(confirmation.confirmTitle, role: .destructive) {
                confirmFiscalAction(confirmation)
            }
            Button(String(localized: "Annulla", bundle: .module), role: .cancel) {}
        } message: { confirmation in
            Text(confirmation.message)
        }
        .sheet(item: $fiscalPreviewRequest) { request in
            NavigationStack {
                CheckoutFiscalPreviewSheet(
                    actions: CheckoutActions.live(model, scanCard: scanCard,
                                                  settle: requestSettlement, suspend: requestSuspension),
                    request: request
                )
            }
        }
    }

    /// Legge un codice dal lettore e lo aggancia al conto.
    private func scanCard() async {
        guard let scanner else { return }
        // `scan()` apre una sessione: e' un metodo proprio perche' chiamarlo
        // accende il lettore. Qui ne serve una sola, e si chiude al primo codice.
        for await code in scanner.scan() {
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

    private func requestSettlement() async throws {
        guard configuration.requiresFiscalActionConfirmation else {
            try await performSettlement()
            return
        }
        fiscalConfirmation = .settlement(
            kind: settlementFiscalDocumentKind(isSuspended: model.isSuspended),
            total: model.bill.total
        )
    }

    private func requestSuspension() async throws {
        guard let customer = model.customer else {
            try await performSuspension()
            return
        }
        guard configuration.requiresFiscalActionConfirmation else {
            try await performSuspension()
            return
        }
        fiscalConfirmation = .suspension(customerName: customer.name, outstanding: model.outstanding)
    }

    private func confirmFiscalAction(_ confirmation: CheckoutFiscalConfirmation) {
        Swift::Task(name: "EMCheckout.CheckoutView.confirmFiscalAction") {
            do {
                switch confirmation {
                case .settlement:
                    try await performSettlement()
                case .suspension:
                    try await performSuspension()
                }
            } catch {
                // CheckoutModel maps the failure into lastFailure for the UI.
            }
        }
    }

    private func performSettlement() async throws {
        _ = try await model.settle()
        showSettled = true
    }

    private func performSuspension() async throws {
        _ = try await model.suspend()
        showSuspended = true
    }
}

private enum CheckoutFiscalConfirmation: Identifiable {
    case settlement(kind: FiscalDocumentKind, total: Money)
    case suspension(customerName: String, outstanding: Money)

    var id: String {
        switch self {
        case .settlement(let kind, let total):
            "settlement-\(kind.rawValue)-\(total.cents)"
        case .suspension(let customerName, let outstanding):
            "suspension-\(customerName)-\(outstanding.cents)"
        }
    }

    var title: String {
        switch self {
        case .settlement(.saldoSospeso, _):
            String(localized: "Battere documento di saldo?", bundle: .module)
        case .settlement:
            String(localized: "Battere scontrino?", bundle: .module)
        case .suspension:
            String(localized: "Lasciare il conto in sospeso?", bundle: .module)
        }
    }

    var message: String {
        switch self {
        case .settlement(.saldoSospeso, let total):
            String(localized: "La RT emetterà un documento di saldo da \(EMMoneyFormat.testo(cents: total.cents)) collegato al sospeso originale.", bundle: .module)
        case .settlement(_, let total):
            String(localized: "La RT emetterà uno scontrino da \(EMMoneyFormat.testo(cents: total.cents)) e il conto verrà chiuso.", bundle: .module)
        case .suspension(let customerName, let outstanding):
            String(localized: "La RT emetterà uno scontrino con \(EMMoneyFormat.testo(cents: outstanding.cents)) non riscossi e il debito resterà intestato a \(customerName).", bundle: .module)
        }
    }

    var confirmTitle: String {
        switch self {
        case .settlement(.saldoSospeso, _):
            String(localized: "Batti documento", bundle: .module)
        case .settlement:
            String(localized: "Batti scontrino", bundle: .module)
        case .suspension:
            String(localized: "Lascia in sospeso", bundle: .module)
        }
    }
}
