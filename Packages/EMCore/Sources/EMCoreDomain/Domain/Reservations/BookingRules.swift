/// Quando si prenota, quanto si resta e che cosa può fare la pagina pubblica.
///
/// Si legge e si salva intero (`booking_rules`, `save_booking_rules`): orari
/// vecchi e nuovi mescolati aprirebbero la pagina in un'ora sbagliata.
public struct BookingRules: Codable, Sendable, Equatable {
    /// Un servizio di un giorno della settimana.
    public struct Service: Codable, Sendable, Equatable {
        /// 1 = lunedì, 7 = domenica.
        public var weekday: Int
        /// La prima prenotazione accettata, come `19:30`.
        public var firstSeating: String
        /// L'ultima, compresa.
        public var lastSeating: String

        public init(weekday: Int, firstSeating: String, lastSeating: String) {
            self.weekday = weekday
            self.firstSeating = firstSeating
            self.lastSeating = lastSeating
        }
    }

    /// Quanto resta un gruppo da ``minCovers`` coperti in su.
    public struct Stay: Codable, Sendable, Equatable {
        public var minCovers: Int
        public var minutes: Int

        public init(minCovers: Int, minutes: Int) {
            self.minCovers = minCovers
            self.minutes = minutes
        }
    }

    public var onlineEnabled: Bool
    /// Il gruppo più grande che prenota da solo.
    public var onlineMaxParty: Int
    /// I coperti lasciati alla pagina, dentro la capienza; `nil` = tutti.
    public var onlineMaxCovers: Int?
    public var onlineNoticeMinutes: Int
    public var onlineDaysAhead: Int
    /// Ogni quanti minuti si offre un orario: 15, 30 o 60.
    public var slotMinutes: Int
    public var venueName: String
    public var venuePhone: String
    public var venueAddress: String
    public var hours: [Service]
    public var durations: [Stay]
    /// I giorni di chiusura da oggi in poi, come `2026-12-25`.
    public var closedDays: [String]

    public init(
        onlineEnabled: Bool = false, onlineMaxParty: Int = 8, onlineMaxCovers: Int? = nil,
        onlineNoticeMinutes: Int = 120, onlineDaysAhead: Int = 60, slotMinutes: Int = 30,
        venueName: String = "", venuePhone: String = "", venueAddress: String = "",
        hours: [Service] = [], durations: [Stay] = [Stay(minCovers: 1, minutes: 120)],
        closedDays: [String] = []
    ) {
        self.onlineEnabled = onlineEnabled
        self.onlineMaxParty = onlineMaxParty
        self.onlineMaxCovers = onlineMaxCovers
        self.onlineNoticeMinutes = onlineNoticeMinutes
        self.onlineDaysAhead = onlineDaysAhead
        self.slotMinutes = slotMinutes
        self.venueName = venueName
        self.venuePhone = venuePhone
        self.venueAddress = venueAddress
        self.hours = hours
        self.durations = durations
        self.closedDays = closedDays
    }
}
