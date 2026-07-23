import SwiftUI

/// Le costanti visive condivise dal design system «da sala».
///
/// Raccoglie le misure che tengono coerenti i componenti e le rendono comode al
/// tocco rapido tipico del servizio.
public enum EMTheme {
    /// Il raggio degli angoli arrotondati, condiviso da bottoni e riquadri.
    public static let cornerRadius: CGFloat = 12
    /// Altezza minima dei bottoni "da sala": si preme di fretta, con le dita bagnate.
    public static let tapTargetMinHeight: CGFloat = 56
}
