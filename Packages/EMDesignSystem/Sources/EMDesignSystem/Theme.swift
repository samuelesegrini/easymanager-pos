public import SwiftUI

/// Le costanti visive condivise dal design system «da sala».
public enum EMTheme {
    /// Il raggio degli angoli arrotondati, condiviso da bottoni e riquadri.
    public static let cornerRadius: CGFloat = 12

    /// Altezza minima di un controllo che si tocca in servizio.
    ///
    /// Vale ``EMTapTarget/riga``, cioè **esattamente i 56 pt che valeva prima**:
    /// è un alias di compatibilità, e un alias che cambia il numero sotto ai
    /// chiamanti non convertiti non è compatibilità, è una regressione muta.
    ///
    /// - Note: resta solo per i chiamanti non ancora convertiti; il modo
    ///   previsto è ``EMTapTarget`` col modifier
    ///   `emTapTarget(_:allargaInLarghezza:)`, che scala anche col Dynamic Type.
    public static let tapTargetMinHeight: CGFloat = EMTapTarget.riga.base
}
