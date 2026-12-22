public import EMReservations
public import EMDesignSystem

public extension EMStatus {
    /// Lo stato di una prenotazione.
    ///
    /// «Confermata» è `programmato` e non `quiete`: è una cosa che deve ancora
    /// succedere, e la mappa la mostra col colore delle cose future.
    init(reservation: ReservationStatus) {
        switch reservation {
        case .attesa:
            self.init(role: .attesa, symbol: "questionmark.circle",
                      label: String(localized: "Da confermare", bundle: .module))
        case .confermata:
            self.init(role: .programmato, symbol: "calendar.badge.checkmark",
                      label: String(localized: "Confermata", bundle: .module))
        case .arrivata:
            self.init(role: .corso, symbol: "person.fill.checkmark",
                      label: String(localized: "Arrivata", bundle: .module))
        case .noShow:
            self.init(role: .neutro, symbol: "person.slash",
                      label: String(localized: "Non presentato", bundle: .module))
        case .disdetta:
            self.init(role: .neutro, symbol: "calendar.badge.minus",
                      label: String(localized: "Disdetta", bundle: .module))
        }
    }
}


extension ReservationStatus: VocabolarioDiStato {
    public var status: EMStatus { EMStatus(reservation: self) }
}
