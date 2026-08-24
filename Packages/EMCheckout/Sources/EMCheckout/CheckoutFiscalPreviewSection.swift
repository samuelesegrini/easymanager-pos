internal import SwiftUI
internal import EMDesignSystem
internal import EMCoreDomain
internal import EMHardwareKit
internal import EMFiscalIT
internal import EMMoney

enum CheckoutFiscalPreviewRequest: String, Identifiable {
    case settlement
    case suspension

    var id: String { rawValue }

    var title: String {
        switch self {
        case .settlement:
            String(localized: "Anteprima scontrino", bundle: .module)
        case .suspension:
            String(localized: "Anteprima sospeso", bundle: .module)
        }
    }
}

struct CheckoutFiscalPreviewSheet: View {
    let actions: CheckoutActions
    let request: CheckoutFiscalPreviewRequest
    @Environment(\.dismiss) private var dismiss
    @State private var preview: CheckoutFiscalPreview?
    @State private var errorMessage: String?

    var body: some View {
        List {
            if let preview {
                CheckoutFiscalPreviewSummary(preview: preview)
                CheckoutFiscalPreviewLinesSection(lines: preview.receipt.lines)
                CheckoutFiscalPreviewPaymentsSection(payments: preview.receipt.payments)
            } else if let errorMessage {
                Section {
                    EMNotice(EMNoticeState(.errore, errorMessage))
                }
            } else {
                Section {
                    ProgressView()
                }
            }
        }
        .navigationTitle(request.title)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(String(localized: "Chiudi", bundle: .module)) {
                    dismiss()
                }
            }
        }
        .onChange(of: request.id, initial: true) {
            loadPreview()
        }
    }

    private func loadPreview() {
        do {
            switch request {
            case .settlement:
                preview = try actions.settlementPreview()
            case .suspension:
                preview = try actions.suspensionPreview()
            }
            errorMessage = nil
        } catch let failure as CheckoutFailure {
            errorMessage = failure.displayMessage
        } catch {
            errorMessage = String(describing: error)
        }
    }
}

private struct CheckoutFiscalPreviewSummary: View {
    let preview: CheckoutFiscalPreview

    var body: some View {
        Section(String(localized: "Totali", bundle: .module)) {
            CheckoutFiscalPreviewAmountRow(title: "Totale", amount: preview.total)
            if preview.unpaid > .zero {
                CheckoutFiscalPreviewAmountRow(title: "Non riscosso", amount: preview.unpaid)
            }
            if preview.parentDocumentId != nil {
                Label(String(localized: "Richiama documento originale", bundle: .module), systemImage: "link")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct CheckoutFiscalPreviewLinesSection: View {
    let lines: [FiscalReceipt.Line]

    var body: some View {
        Section(String(localized: "Righe", bundle: .module)) {
            ForEach(lines.indices, id: \.self) { index in
                let line = lines[index]
                HStack {
                    VStack(alignment: .leading) {
                        Text("\(line.quantity)x \(line.description)", bundle: .module)
                        Text("Reparto \(line.department)", bundle: .module)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    EMMoneyText(cents: line.total.cents)
                        .monospacedDigit()
                }
            }
        }
    }
}

private struct CheckoutFiscalPreviewPaymentsSection: View {
    let payments: [FiscalReceipt.Payment]

    var body: some View {
        Section(String(localized: "Pagamenti", bundle: .module)) {
            ForEach(payments.indices, id: \.self) { index in
                let payment = payments[index]
                HStack {
                    Text(payment.method.rawValue)
                    Spacer()
                    EMMoneyText(cents: payment.amount.cents)
                        .monospacedDigit()
                }
            }
        }
    }
}

private struct CheckoutFiscalPreviewAmountRow: View {
    let title: String
    let amount: Money

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            EMMoneyText(cents: amount.cents)
                .monospacedDigit()
        }
    }
}
