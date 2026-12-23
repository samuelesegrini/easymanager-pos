import UIKit

/// Porta un foglio alla stampa di sistema, da dove si può anche salvare in PDF.
@MainActor
enum Stampa {
    /// - Returns: `false` se il pannello non si può aprire.
    @discardableResult
    static func foglio(_ html: String, nome: String) -> Bool {
        guard UIPrintInteractionController.isPrintingAvailable else { return false }
        let formatter = UIMarkupTextPrintFormatter(markupText: html)
        formatter.perPageContentInsets = UIEdgeInsets(top: 36, left: 36, bottom: 36, right: 36)
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = nome
        let pannello = UIPrintInteractionController.shared
        pannello.printInfo = info
        pannello.printFormatter = formatter

        // Su iPad il pannello è un popover e vuole un punto da cui uscire.
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            return pannello.present(animated: true)
        }
        guard let vista = vistaInPrimoPiano else { return false }
        let centro = CGRect(x: vista.bounds.midX, y: vista.bounds.midY, width: 1, height: 1)
        return pannello.present(from: centro, in: vista, animated: true)
    }

    private static var vistaInPrimoPiano: UIView? {
        let finestra = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
        var controller = finestra?.rootViewController
        while let sopra = controller?.presentedViewController { controller = sopra }
        return controller?.view
    }
}
