import Foundation
import Testing

@Suite("Copertura DocC hardware")
struct HardwareDocCCoverageTests {
    private let packageURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private var doccURL: URL {
        packageURL.appending(path: "Sources/EMHardwareKit/EMHardwareKit.docc")
    }

    private var sourceURL: URL {
        packageURL.appending(path: "Sources/EMHardwareKit")
    }

    @Test("La landing page cita la nuova API pubblica principale")
    func landingPageCoversPublicHardwareAPI() throws {
        let landing = try String(contentsOf: doccURL.appending(path: "EMHardwareKit.md"), encoding: .utf8)
        let requiredSymbols = [
            "HardwareHub",
            "HardwareDevice",
            "PrintDevice",
            "PaymentDevice",
            "ScanDevice",
            "CustomerDisplayDevice",
            "HardwareIssue",
            "HardwareDiagnosticSnapshot",
            "HardwareReadiness",
            "HardwareReadinessEntry",
            "HardwareReadinessRequirement",
            "PrintDocument",
        ]

        for symbol in requiredSymbols {
            #expect(landing.contains("``\(symbol)``"), "Manca \(symbol) nella landing DocC")
        }
    }

    @Test("Gli articoli italiani usano Panoramica e Topics")
    func italianArticlesUseExpectedHeadings() throws {
        let italianArticles = [
            "EMHardwareKit.md",
            "ContrattiDiIntegrazione.md",
            "ConcorrenzaEIsolamento.md",
            "DiagnosticaHardware.md",
            "DriverEpson.md",
        ]

        for article in italianArticles {
            let text = try String(contentsOf: doccURL.appending(path: article), encoding: .utf8)
            #expect(text.contains("## Panoramica"), "\(article) deve usare Panoramica")
            #expect(text.contains("## Topics"), "\(article) deve esporre Topics")
        }
    }

    @Test("Le pagine inglesi restano inglesi")
    func englishArticlesUseOverview() throws {
        let englishArticles = [
            "EMHardwareKitEnglish.md",
            "HardwareAPIMapEnglish.md",
        ]

        for article in englishArticles {
            let text = try String(contentsOf: doccURL.appending(path: article), encoding: .utf8)
            #expect(text.contains("## Overview"), "\(article) deve usare Overview")
            #expect(text.contains("## Topics"), "\(article) deve esporre Topics")
        }
    }

    @Test("I contratti hardware sono divisi per responsabilita")
    func hardwareContractsStaySplitByResponsibility() throws {
        let expectedFiles = [
            "HardwareIdentity.swift": "public struct HardwareDeviceID",
            "HardwareCapabilities.swift": "public struct HardwareRole",
            "HardwareIssue.swift": "public enum HardwareIssue",
            "HardwareDeviceProtocols.swift": "public protocol HardwareDevice",
            "HardwareDiagnostics.swift": "public struct HardwareDiagnosticSnapshot",
            "HardwareHub.swift": "public actor HardwareHub",
            "HardwareHubOperations.swift": "public extension HardwareHub",
            "HardwareReadiness.swift": "public struct HardwareReadiness",
            "HardwareHubReadiness.swift": "public extension HardwareHub",
        ]

        for (file, expectedSymbol) in expectedFiles {
            let text = try String(contentsOf: sourceURL.appending(path: file), encoding: .utf8)
            #expect(text.contains(expectedSymbol), "\(file) non contiene \(expectedSymbol)")
            #expect(text.contains("///"), "\(file) deve mantenere DocC inline sui simboli pubblici")
        }

        // I due file-lapide — `Devices.swift` e `HardwareRegistry.swift` —
        // contenevano solo un commento su dove il codice si era spostato. Questo
        // test ne pretendeva l'esistenza, ed è il modo in cui una lapide resta
        // in piedi: qualcuno ci si appoggia. Ora pretende il contrario.
        for tombstone in ["Devices.swift", "HardwareRegistry.swift"] {
            #expect(
                !FileManager.default.fileExists(atPath: sourceURL.appending(path: tombstone).path),
                "\(tombstone) è un file che dice solo dove sta il codice: va cancellato, non conservato"
            )
        }
    }
}
