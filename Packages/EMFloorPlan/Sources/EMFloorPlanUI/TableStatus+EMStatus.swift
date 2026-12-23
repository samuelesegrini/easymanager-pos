public import EMFloorPlan
public import EMDesignSystem

/// Quale stato vince, quando su un tavolo ne valgono due.
///
/// Era una catena di `if` dentro la view. Qui è una costante pubblica, quindi si
/// può provare — e infatti il caso che sbagliava era proprio quello che nessuno
/// aveva mai potuto asserire.
public enum PrecedenzaTavolo {
    /// Ha piatti pronti al passe: è la sola informazione che chiede un'azione
    /// immediata, quindi passa davanti a tutto.
    public static let daServire = 5
    /// Ha il preconto sul tavolo: chi passa deve incassare, non riproporre il
    /// dolce. Cede solo ai piatti che si raffreddano al passe.
    public static let contoChiesto = 4
    /// C'è gente che mangia: servizio in corso.
    public static let occupato = 3
    /// Se ne sono andati e va sparecchiato. Viene prima della prenotazione: chi
    /// arriva fra poco non si siede fra i piatti di chi c'era.
    public static let daPulire = 2
    /// Attende qualcuno più tardi.
    public static let prenotato = 1
    /// Nessuno e niente.
    public static let libero = 0
}

public extension EMStatus {
    /// Lo stato di un tavolo, come va mostrato in mappa.
    ///
    /// «Da servire» è uno stato **a sé** e non un badge appiccicato sopra
    /// «occupato»: due segnali sulla stessa piastrella competono, ed è così che
    /// nasceva il tavolo mezzo arancione e mezzo blu.
    init(table: FloorTable) {
        if table.readyCount > 0 {
            self.init(role: .richiamo, symbol: "bell.badge.fill",
                      label: String(localized: "Da servire", bundle: .module),
                      priority: PrecedenzaTavolo.daServire)
        } else if table.occupied, table.billRequestedAt != nil {
            self.init(role: .attesa, symbol: "eurosign.circle.fill",
                      label: String(localized: "Conto chiesto", bundle: .module),
                      priority: PrecedenzaTavolo.contoChiesto)
        } else if table.occupied {
            self.init(role: .corso, symbol: "person.2.fill",
                      label: String(localized: "Occupato", bundle: .module),
                      priority: PrecedenzaTavolo.occupato)
        } else if table.cleaningSince != nil {
            self.init(role: .attesa, symbol: "sparkles",
                      label: String(localized: "Da pulire", bundle: .module),
                      priority: PrecedenzaTavolo.daPulire)
        } else if table.reservedAt != nil {
            self.init(role: .programmato, symbol: "calendar.badge.clock",
                      label: String(localized: "Prenotato", bundle: .module),
                      priority: PrecedenzaTavolo.prenotato)
        } else {
            self.init(role: .quiete, symbol: "checkmark",
                      label: String(localized: "Libero", bundle: .module),
                      priority: PrecedenzaTavolo.libero)
        }
    }
}
