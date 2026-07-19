import SwiftUI

/// Bottone "da sala": grande, alto contrasto, si preme senza guardare.
public struct EMButton: View {
    let title: String
    let role: ButtonRole?
    let action: () -> Void

    public init(_ title: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }

    public var body: some View {
        Button(role: role, action: action) {
            Text(title)
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: EMTheme.tapTargetMinHeight)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: EMTheme.cornerRadius))
    }
}

#Preview {
    VStack {
        EMButton("Invia comanda") {}
        EMButton("Annulla", role: .destructive) {}
    }.padding()
}

