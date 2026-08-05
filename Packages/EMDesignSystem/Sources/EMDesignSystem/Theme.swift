import SwiftUI

/// Le costanti visive condivise dal design system «da sala».
public enum EMTheme {
    /// Il raggio degli angoli arrotondati, condiviso da bottoni e riquadri.
    public static let cornerRadius: CGFloat = 12

    /// Altezza minima di un'azione grossa.
    ///
    /// - Note: resta per compatibilità; il modo previsto è
    ///   ``EMTapTarget`` con il modifier `emTapTarget(_:allargaInLarghezza:)`,
    ///   che scala anche col Dynamic Type.
    public static let tapTargetMinHeight: CGFloat = EMTapTarget.primario.base
}
