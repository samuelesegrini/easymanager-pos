import Foundation
import Testing

@Suite("EMCheckout DocC coverage")
struct CheckoutDocCCoverageTests {
    private let packageURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private var sourcesURL: URL {
        packageURL.appending(path: "Sources/EMCheckout")
    }

    private var landingURL: URL {
        sourcesURL.appending(path: "EMCheckout.docc/EMCheckout.md")
    }

    @Test("The landing page links every public top-level type")
    func landingLinksEveryPublicType() throws {
        let landing = try String(contentsOf: landingURL, encoding: .utf8)
        let declaration = /^public (?:struct|enum|final class|actor|protocol) ([A-Za-z_][A-Za-z0-9_]*)/
        var missing: [String] = []

        for file in try FileManager.default.contentsOfDirectory(
            at: sourcesURL,
            includingPropertiesForKeys: nil
        ) where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            guard !source.hasPrefix("#if ") else { continue }
            for line in source.split(separator: "\n") {
                if let match = line.prefixMatch(of: declaration) {
                    let symbol = String(match.1)
                    if !landing.contains("``\(symbol)``") {
                        missing.append(symbol)
                    }
                }
            }
        }

        #expect(
            missing.isEmpty,
            "Public types missing from the landing page: \(missing.sorted().joined(separator: ", "))"
        )
    }

    @Test("Optional products are named without unresolved cross-module links")
    func optionalProductsAreExplained() throws {
        let landing = try String(contentsOf: landingURL, encoding: .utf8)
        for symbol in [
            "FiscalReceiptDiagnostics",
            "diagnostics(for:)",
            "MockCheckoutFiscalDevice",
            "MockCheckoutPaymentDevice",
            "MockCheckoutScanDevice",
            "CheckoutPreviewFixture",
            "InMemoryCheckoutStore",
        ] {
            #expect(landing.contains("`\(symbol)`"))
            #expect(!landing.contains("``\(symbol)``"))
        }
    }
}
