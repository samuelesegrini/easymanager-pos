public import EMCoreDomain
public import EMDesignSystem

public extension EMStatus {
    /// Lo stato di una riga di comanda, come lo vede la cucina.
    ///
    /// «Pronta» è `richiamo` e non `quiete`: dal punto di vista della cucina il
    /// lavoro è finito, ma il piatto è al passe che si raffredda, e quello è
    /// esattamente uno stato che chiede a qualcuno di muoversi.
    init(line: OrderLineStatus) {
        switch line {
        case .inviata:
            self.init(role: .attesa, symbol: "tray.and.arrow.down",
                      label: String(localized: "Inviata", bundle: .module))
        case .inPreparazione:
            self.init(role: .corso, symbol: "flame",
                      label: String(localized: "In preparazione", bundle: .module))
        case .pronta:
            self.init(role: .richiamo, symbol: "bell.badge.fill",
                      label: String(localized: "Pronta", bundle: .module))
        case .servita:
            self.init(role: .neutro, symbol: "checkmark.circle",
                      label: String(localized: "Servita", bundle: .module))
        }
    }
}


// La conformanza e' @retroactive perche' il tipo viene da EMCore e il
// protocollo da EMDesignSystem: nessuno dei due e' di questo pacchetto. E' il
// posto giusto lo stesso — la conversione vive qui, e la conformanza deve
// stare dove sta la conversione.
extension OrderLineStatus: @retroactive VocabolarioDiStato {
    public var status: EMStatus { EMStatus(line: self) }
}
