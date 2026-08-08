import Foundation
import Testing

@Suite("Copertura DocC")
struct DocCCoverageTests {
    private let doccURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "Sources/EMCheckout/EMCheckout.docc")

    @Test("La pagina principale cura i simboli pubblici principali")
    func landingPageCoversPublicCheckoutAPI() throws {
        let landing = try String(contentsOf: doccURL.appending(path: "EMCheckout.md"), encoding: .utf8)
        let requiredSymbols = [
            "CheckoutModel",
            "CheckoutSession",
            "CheckoutView",
            "Bill",
            "BillItem",
            "ValidatedBill",
            "BillValidationError",
            "outstanding(total:payments:)",
            "subtotal(of:in:)",
            "splitEqually(_:ways:)",
            "validatedSplitEqually(_:ways:)",
            "splitByConsumption(_:parts:)",
            "voucherAmount(value:count:outstanding:)",
            "validatePaymentRecording(method:amount:outstanding:)",
            "settlementFiscalDocumentKind(isSuspended:)",
            "buildFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)",
            "buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)",
            "FiscalProfile",
            "FiscalDepartmentMap",
            "FiscalReceiptValidationError",
            "fiscalDepartment(forVat:profile:)",
            "fiscalMethod(_:)",
            "CheckoutError",
            "CheckoutFailure",
            "CheckoutInputError",
        ]

        for symbol in requiredSymbols {
            #expect(landing.contains("``\(symbol)``"), "Manca \(symbol) nella pagina principale DocC")
        }
    }

    @Test("Gli articoli italiani usano Panoramica e la sezione Topics richiesta da DocC")
    func italianArticlesUseItalianOverviewAndDocCTopicsKeyword() throws {
        let italianArticles = [
            "EMCheckout.md",
            "ContrattiDiIntegrazione.md",
            "DiagnosticaFiscale.md",
            "DividereIlConto.md",
            "FiscalitaEReparti.md",
            "IlCicloDelConto.md",
            "SospesiEDocumentoDiSaldo.md",
        ]

        for article in italianArticles {
            let text = try String(contentsOf: doccURL.appending(path: article), encoding: .utf8)
            #expect(text.contains("## Panoramica"), "\(article) deve usare il titolo italiano Panoramica")
            #expect(text.contains("## Topics"), "\(article) deve mantenere il keyword DocC Topics")
            #expect(!text.contains("## Overview"), "\(article) non deve mescolare Overview in una pagina italiana")
        }
    }

    @Test("Gli articoli inglesi restano inglesi")
    func englishArticlesStayEnglish() throws {
        let englishArticles = [
            "EMCheckoutEnglish.md",
            "CheckoutAPIMapEnglish.md",
        ]

        for article in englishArticles {
            let text = try String(contentsOf: doccURL.appending(path: article), encoding: .utf8)
            #expect(text.contains("## Overview"), "\(article) deve restare in inglese")
            #expect(text.contains("## Topics"), "\(article) deve mantenere il keyword DocC Topics")
            #expect(!text.contains("## Panoramica"), "\(article) non deve mescolare titoli italiani")
        }
    }
}
