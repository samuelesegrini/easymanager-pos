internal import SwiftUI
internal import EMHardwareKit

extension PaymentMethodDB {
    var displayTitle: String {
        switch self {
        case .contanti:
            "Contanti"
        case .pos:
            "Elettronico"
        case .altro:
            "Altro"
        case .buonoPasto:
            "Buoni pasto"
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
        modifier(CheckoutPrimaryActionStyle())
    }
}
