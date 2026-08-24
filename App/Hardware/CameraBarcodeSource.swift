import EMHardwareKit
import EMFiscalIT
import EMMoney
import Foundation
#if canImport(VisionKit)
import UIKit
import VisionKit

/// La fotocamera come ``ScanDevice``: VisionKit legge i codici e li consegna
/// come flusso, così il pacchetto `InventoryManager` non sa nulla di UIKit.
///
/// Vive nell'app perché VisionKit è solo iOS; il magazzino vede solo il protocollo.
/// Chiamare ``scan()`` **apre** lo scanner: la vista lo fa quando l'operatore tocca
/// «Scansiona», legge un codice e chiude. Se il dispositivo non supporta la
/// scansione (simulatore, hardware vecchio) il flusso finisce subito e la vista
/// ricade sull'inserimento manuale del codice.
///
/// Era una proprietà calcolata, `codes`, e non era un dettaglio di stile: questa
/// classe tiene **una sola** continuation, e un secondo accesso la sovrascriveva
/// uccidendo in silenzio il primo lettore. Da metodo si vede che apre qualcosa.
@MainActor
final class CameraScanDevice: NSObject, ScanDevice {
    /// `true` se questo dispositivo può scansionare davvero.
    static var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    private var scanner: DataScannerViewController?
    private var continuation: AsyncStream<String>.Continuation?

    /// Identificativo stabile: la fotocamera del dispositivo, una sola.
    nonisolated let id = HardwareDeviceID("camera-scanner")

    /// Se questo iPad può davvero scansionare.
    ///
    /// Sul simulatore e sull'hardware vecchio la risposta è no, e dirlo è meglio
    /// che far aprire una fotocamera che non si accende: la vista legge lo stato
    /// e propone subito il codice a mano.
    nonisolated func status() async -> HardwareStatus {
        await MainActor.run {
            Self.isAvailable ? .ready : .unavailable(.unknown("questo dispositivo non sa scansionare"))
        }
    }

    nonisolated func scan() -> AsyncStream<String> {
        AsyncStream { continuation in
            Task { @MainActor in
                self.start(continuation)
            }
            continuation.onTermination = { _ in
                Task { @MainActor in self.stop() }
            }
        }
    }

    private func start(_ continuation: AsyncStream<String>.Continuation) {
        guard Self.isAvailable, let presenter = Self.topViewController() else {
            continuation.finish()   // niente camera: la vista passa al codice a mano
            return
        }
        self.continuation = continuation

        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode()],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true)
        scanner.delegate = self
        self.scanner = scanner

        presenter.present(scanner, animated: true) {
            try? scanner.startScanning()
        }
    }

    private func stop() {
        scanner?.stopScanning()
        scanner?.dismiss(animated: true)
        scanner = nil
        continuation = nil
    }

    /// Il controller in cima, da cui presentare lo scanner.
    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

extension CameraScanDevice: DataScannerViewControllerDelegate {
    nonisolated func dataScanner(_ dataScanner: DataScannerViewController,
                                 didAdd addedItems: [RecognizedItem],
                                 allItems: [RecognizedItem]) {
        for case let .barcode(barcode) in addedItems {
            guard let value = barcode.payloadStringValue else { continue }
            Task { @MainActor in self.continuation?.yield(value) }
        }
    }

    nonisolated func dataScannerDidZoom(_ dataScanner: DataScannerViewController) {}
}
#endif
