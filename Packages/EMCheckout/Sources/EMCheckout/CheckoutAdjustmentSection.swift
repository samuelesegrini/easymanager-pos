internal import Foundation
internal import SwiftUI
internal import EMDesignSystem
internal import EMHardwareKit
internal import EMFiscalIT
internal import EMMoney

/// Sconto di conto e mancia, i due gesti con cui il cassiere corregge il dovuto.
///
/// Stanno in una sezione sola perché il cassiere li vive come la stessa cosa —
/// «aggiusto il totale» — ma la sezione li tiene visivamente distinti, perché
/// distinti sono: lo sconto abbassa il residuo, la mancia no.
struct CheckoutAdjustmentSection: View {
    let discount: Money
    let maximumDiscount: Money
    let tip: Money
    let grossTotal: Money
    let outstanding: Money
    let isEnabled: Bool
    let applyDiscount: (Money, String?) async -> Void
    let recordTip: (Money) async -> Void

    @State private var scontoDigitato = ""
    @State private var manciaDigitata = ""
    @State private var motivazione = ""

    var body: some View {
        Section(String(localized: "Sconto e mancia", bundle: .module)) {
            if !isEnabled {
                Text("Questa cassa non applica sconti né registra mance.", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                scontoRows
                manciaRows
            }
        }
    }

    @ViewBuilder
    private var scontoRows: some View {
        if discount > .zero {
            LabeledContent(String(localized: "Sconto applicato", bundle: .module)) {
                EMMoneyText(cents: -discount.cents)
            }
            AsyncButton(String(localized: "Togli lo sconto", bundle: .module), systemImage: "arrow.uturn.backward") {
                await applyDiscount(.zero, nil)
            }
        }

        // Le percentuali si calcolano sull'imponibile, non sul residuo: uno sconto
        // del 10% è il 10% del conto, non di quel che resta da incassare dopo un
        // acconto. `checkoutDiscountQuote` limita da sé la proposta al totale.
        if maximumDiscount > .zero {
            LabeledContent(String(localized: "Sconto rapido", bundle: .module)) {
                HStack {
                    ForEach(percentualiProponibili, id: \.self) { percentuale in
                        let quota = checkoutDiscountQuote(baseTotal: grossTotal, percentage: percentuale)
                        AsyncButton("\(percentuale)%") {
                            await applyDiscount(quota.discount, nil)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            HStack {
                TextField(String(localized: "Sconto", bundle: .module), text: $scontoDigitato)
                    .textFieldStyle(.roundedBorder)
                AsyncButton(String(localized: "Applica", bundle: .module)) {
                    guard let importo = Money(euroText: scontoDigitato) else { return }
                    await applyDiscount(importo, motivazione.isEmpty ? nil : motivazione)
                    scontoDigitato = ""
                    motivazione = ""
                }
                .disabled(Money(euroText: scontoDigitato) == nil)
            }
            TextField(String(localized: "Motivo dello sconto", bundle: .module), text: $motivazione)
                .textFieldStyle(.roundedBorder)
            Text("Massimo su questo conto: \(EMMoneyFormat.testo(cents: maximumDiscount.cents))", bundle: .module)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var manciaRows: some View {
        if tip > .zero {
            LabeledContent(String(localized: "Mancia registrata", bundle: .module)) {
                EMMoneyText(cents: tip.cents)
            }
        }

        LabeledContent(String(localized: "Mancia rapida", bundle: .module)) {
            HStack {
                ForEach(percentualiProponibili, id: \.self) { percentuale in
                    let quota = checkoutTipQuote(baseTotal: grossTotal, percentage: percentuale)
                    AsyncButton("\(percentuale)%") {
                        await recordTip(quota.tip)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }

        HStack {
            TextField(String(localized: "Mancia", bundle: .module), text: $manciaDigitata)
                .textFieldStyle(.roundedBorder)
            AsyncButton(String(localized: "Registra", bundle: .module)) {
                guard let importo = Money(euroText: manciaDigitata) else { return }
                await recordTip(importo)
                manciaDigitata = ""
            }
            .disabled(Money(euroText: manciaDigitata) == nil)
        }

        // Il cassiere deve sapere che il residuo non si muove: senza questa riga
        // la reazione naturale a «ho registrato la mancia e il conto non cala» è
        // registrarla una seconda volta.
        Text("La mancia non paga il conto e non finisce sullo scontrino: restano \(EMMoneyFormat.testo(cents: outstanding.cents)) da incassare.", bundle: .module)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    /// Le percentuali proposte, limitate a quelle che il tetto consente davvero:
    /// mostrare un pulsante «20%» che rifiuta sempre è peggio che non mostrarlo.
    private var percentualiProponibili: [Int] {
        [5, 10, 15, 20].filter {
            checkoutDiscountQuote(baseTotal: grossTotal, percentage: $0).discount <= maximumDiscount
        }
    }
}
