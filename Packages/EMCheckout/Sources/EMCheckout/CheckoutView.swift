import SwiftUI
import EMDesignSystem
import EMCore
import EMHardwareKit

/// Il conto alla cassa: righe, quanto resta, e i modi per incassare. Il "resta" si
/// aggiorna a ogni pagamento; a saldo zero si batte lo scontrino e il tavolo si libera.
public struct CheckoutView: View {
    @State private var model: CheckoutModel
    @State private var splitWays = 2
    @State private var showSettled = false
    @State private var showSuspended = false
    @State private var showCardEntry = false
    @State private var cardCode = ""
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

    /// Legge un codice dal lettore e lo aggancia al conto.
    private func scanCard() async {
        guard let scanner else { return }
        for await code in scanner.codes {
            _ = await model.attachCard(code)
            break   // una tessera per volta: letta, si chiude.
        }
    }

    public var body: some View {
        List {
            Section("Conto") {
                ForEach(model.bill.lines) { item in
                    HStack {
                        Text("\(item.quantity)× \(item.name)")
                        Spacer()
                        EMMoneyText(cents: item.total.cents)
                    }
                }
                // Il coperto non è una riga d'ordine ma è dovuto: senza questa
                // riga il "Resta" sarebbe più alto della somma di ciò che si
                // vede, e il cassiere non saprebbe spiegare la differenza.
                // A tariffa zero (asporto, sale senza coperto) non compare.
                if model.bill.coverCharge > .zero {
                    HStack {
                        Text("\(model.bill.covers)× \(String(localized: "Coperto", bundle: .module))")
                        Spacer()
                        EMMoneyText(cents: model.bill.coverCharge.cents)
                    }
                }
            }
            Section {
                HStack {
                    Text("Resta").font(.headline)
                    Spacer()
                    EMMoneyText(cents: model.outstanding.cents, stile: .totale)
                        .font(.title2.bold()).monospacedDigit()
                        .contentTransition(.numericText())
                }
            }

            Section("Cliente") {
                if let cliente = model.customer {
                    HStack {
                        Text(cliente.name)
                        Spacer()
                        Text("\(cliente.punti) punti")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    // Si riscatta solo ciò che il conto può assorbire: mai resto in regalo.
                    if model.redeemablePoints > 0 {
                        Stepper("Riscatta \(pointsToRedeem) punti",
                                value: $pointsToRedeem, in: 0...model.redeemablePoints)
                        Button("Applica sconto") {
                            Task { await model.redeem(points: pointsToRedeem); pointsToRedeem = 0 }
                        }
                        .disabled(pointsToRedeem == 0)
                    }
                    if model.outstanding > .zero && !model.isSuspended {
                        Button("Lascia in sospeso su \(cliente.name)",
                               systemImage: "clock.arrow.circlepath") {
                            Task {
                                do { try await model.suspend(); showSuspended = true }
                                catch { /* model.lastError è già a schermo */ }
                            }
                        }
                    }
                    Button("Togli cliente", role: .destructive) { model.attachCustomer(nil) }
                        .disabled(model.isSuspended)
                } else {
                    Button("Tessera cliente", systemImage: "qrcode.viewfinder") {
                        if scanner != nil { Task { await scanCard() } } else { showCardEntry = true }
                    }
                }
            }
            if model.outstanding > .zero {
                Section("Incassa") {
                    Button("Contanti — tutto (\(EMMoney.testo(cents: model.outstanding.cents)))") {
                        Task { await model.takeCash(model.outstanding) }
                    }
                    Button("Elettronico — tutto (\(EMMoney.testo(cents: model.outstanding.cents)))") {
                        Task { await model.takeElectronic(model.outstanding) }
                    }
                    SplitControls(outstanding: model.outstanding, ways: $splitWays) { quota, method in
                        Task {
                            if method == .contanti { await model.takeCash(quota) }
                            else { await model.takeElectronic(quota) }
                        }
                    }
                    DisclosureGroup(String(localized: "Buoni pasto", bundle: .module)) {
                        TextField(String(localized: "Valore del buono", bundle: .module),
                                  text: $valoreBuono)
                            .multilineTextAlignment(.trailing)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                        Stepper("\(numeroBuoni) buoni", value: $numeroBuoni, in: 1...20)
                        if let valore = Money(euroText: valoreBuono) {
                            let quota = voucherAmount(value: valore, count: numeroBuoni,
                                                      outstanding: model.outstanding)
                            Button("Incassa \(EMMoney.testo(cents: quota.cents))") {
                                Task {
                                    await model.takeVoucher(value: valore, count: numeroBuoni)
                                    valoreBuono = ""; numeroBuoni = 1
                                }
                            }
                            .disabled(quota <= .zero)
                            // Il cassiere deve saperlo prima di battere, non dopo.
                            if valore.cents * numeroBuoni > model.outstanding.cents {
                                Text("Il valore in più non si restituisce.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } else if model.isSuspended {
                // Il saldo di un corrispettivo non riscosso vuole il suo
                // documento, che richiama quello del giorno del pasto: per una
                // somministrazione il momento impositivo IVA è il pagamento.
                Section {
                    Button("Batti il documento di saldo") {
                        Task {
                            do { try await model.settle(); showSettled = true }
                            catch { /* model.lastError mostrato sotto */ }
                        }
                    }.buttonStyle(.borderedProminent)
                } footer: {
                    Text("Richiama lo scontrino battuto come non riscosso: è il secondo documento che la legge chiede al momento dell'incasso.")
                }
            } else {
                Section {
                    Button("Batti scontrino e chiudi") {
                        Task {
                            do { try await model.settle(); showSettled = true }
                            catch { /* model.lastError mostrato sotto */ }
                        }
                    }.buttonStyle(.borderedProminent)
                }
            }
            if let err = model.lastError {
                Section { EMNotice(EMNoticeState(.errore, err)) }
            }
        }
        .navigationTitle("Cassa")
        .task { await model.load() }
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
            Button("Cerca") {
                let code = cardCode
                cardCode = ""
                Task { _ = await model.attachCard(code) }
            }
            Button("Annulla", role: .cancel) { cardCode = "" }
        } message: { Text("Digita il codice stampato sulla tessera.") }
    }
}
