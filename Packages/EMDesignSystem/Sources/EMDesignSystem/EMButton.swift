public import SwiftUI

/// Un bottone «da sala»: grande, ad alto contrasto, si preme senza guardare.
///
/// Occupa tutta la larghezza disponibile e usa la scala ``EMTapTarget/primario``,
/// che scala col Dynamic Type invece di restare fissa, così resta comodo anche
/// con le dita bagnate e di fretta. Usa lo stile prominente di sistema; passa
/// `role: .destructive` per le azioni pericolose.
public struct EMButton: View {
    let title: String
    let role: ButtonRole?
    let action: () -> Void

    /// Crea un bottone da sala.
    /// - Parameters:
    ///   - title: L'etichetta del bottone.
    ///   - role: Il ruolo semantico (per esempio `.destructive`); `nil` di default.
    ///   - action: L'azione da eseguire al tocco.
    public init(_ title: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }

    public var body: some View {
        Button(role: role, action: action) {
            Text(title)
                .font(.title3.weight(.semibold))
                .emTapTarget(.primario, allargaInLarghezza: true)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: EMTheme.cornerRadius))
    }
}

#Preview("Varianti", traits: .sizeThatFitsLayout) {
    VStack(spacing: 12) {
        EMButton("Invia comanda") {}
        EMButton("Annulla", role: .destructive) {}
    }.padding()
}

// emTapTarget scala col Dynamic Type invece di restare fisso: qui si vede che
// la scritta resta dentro il bottone anche al testo più grande. È il contesto
// che conta davvero in sala.
#Preview("Dynamic Type massimo", traits: .sizeThatFitsLayout) {
    VStack(spacing: 12) {
        EMButton("Invia comanda") {}
        EMButton("Annulla", role: .destructive) {}
    }
    .padding()
    .environment(\.dynamicTypeSize, .accessibility5)
}
