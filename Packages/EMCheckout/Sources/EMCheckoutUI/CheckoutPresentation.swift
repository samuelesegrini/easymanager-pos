internal import SwiftUI
internal import EMCheckout

extension CheckoutPaymentMethod {
    var displayTitle: String {
        switch self {
        case .contanti:
            String(localized: "Contanti", bundle: .module)
        case .pos:
            String(localized: "Elettronico", bundle: .module)
        case .altro:
            String(localized: "Altro", bundle: .module)
        case .buonoPasto:
            String(localized: "Buoni pasto", bundle: .module)
        }
    }

    var systemImage: String {
        switch self {
        case .contanti:
            "banknote"
        case .pos:
            "creditcard"
        case .altro:
            "giftcard"
        case .buonoPasto:
            "ticket"
        }
    }
}

private struct CheckoutPrimaryActionStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, macOS 26, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
    }
}

extension View {
    func checkoutPrimaryActionStyle() -> some View {
        // In una List l'icona prende il colore d'accento, lo stesso del fondo del
        // pulsante: resterebbe solo un buco davanti al testo.
        labelStyle(.titleOnly)
            .modifier(CheckoutPrimaryActionStyle())
    }
}
