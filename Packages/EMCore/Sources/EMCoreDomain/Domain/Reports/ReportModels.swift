public import Foundation

/// I numeri di una giornata, come li restituisce `report_day`.
///
/// Solo aggregati: il confine lo tiene il database (la funzione rifiuta le
/// postazioni che non sono cassa o admin), e qui non arriva mai una riga grezza.
///
/// Il **venduto** e l'**incassato** sono due numeri diversi per costruzione: un
/// sospeso è venduto oggi e incassato quando il cliente salda, un saldo di
/// sospeso il contrario. Mostrarne uno solo farebbe cercare un ammanco che non
/// c'è (migrazione `00030`).
public struct DayReport: Decodable, Sendable, Equatable {
    /// La giornata fiscale, nel fuso del locale.
    public let day: Date
    /// Righe più coperto meno sconto, degli ordini chiusi nella giornata.
    public let soldCents: Int
    /// Pagamenti meno resi registrati nella giornata.
    public let collectedCents: Int
    /// Conti chiusi.
    public let bills: Int
    /// Coperti dei conti chiusi.
    public let covers: Int
    /// Venduto diviso conti; `nil` in una giornata senza conti.
    public let averageBillCents: Int?
    public let discountsCents: Int
    public let tipsCents: Int
    public let refundsCents: Int
    /// Lo stesso giorno della settimana prima; `nil` se quel giorno non c'è
    /// stata attività (che non è «zero venduto»).
    public let previousWeek: DaySummary?
    /// L'incasso per metodo, dal più grande.
    public let byMethod: [MethodTotal]
    /// Il venduto per ora di chiusura del conto.
    public let byHour: [HourSales]
    /// I venti piatti che hanno reso di più.
    public let topItems: [ItemSales]
    /// La resa per cameriere, dal più alto.
    public let waiters: [WaiterSales]
    /// I tempi di cucina per reparto.
    public let prepTimes: [PrepTime]

    public init(day: Date, soldCents: Int, collectedCents: Int, bills: Int, covers: Int,
                averageBillCents: Int?, discountsCents: Int = 0, tipsCents: Int = 0,
                refundsCents: Int = 0, previousWeek: DaySummary? = nil,
                byMethod: [MethodTotal] = [], byHour: [HourSales] = [],
                topItems: [ItemSales] = [], waiters: [WaiterSales] = [],
                prepTimes: [PrepTime] = []) {
        self.day = day
        self.soldCents = soldCents
        self.collectedCents = collectedCents
        self.bills = bills
        self.covers = covers
        self.averageBillCents = averageBillCents
        self.discountsCents = discountsCents
        self.tipsCents = tipsCents
        self.refundsCents = refundsCents
        self.previousWeek = previousWeek
        self.byMethod = byMethod
        self.byHour = byHour
        self.topItems = topItems
        self.waiters = waiters
        self.prepTimes = prepTimes
    }

    // Le chiavi arrivano già convertite da snake_case dal decoder del pacchetto.
    private enum CodingKeys: String, CodingKey {
        case day = "giornata", soldCents = "vendutoCents", collectedCents = "incassatoCents"
        case bills = "conti", covers = "coperti", averageBillCents = "scontrinoMedioCents"
        case discountsCents = "scontiCents", tipsCents = "manceCents", refundsCents = "resiCents"
        case previousWeek = "settimanaPrima", byMethod = "perMetodo", byHour = "perOra"
        case topItems = "piatti", waiters = "camerieri", prepTimes = "tempi"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try PostgresDay<RomeDay>.date(c.decode(String.self, forKey: .day))
        soldCents = try c.decode(Int.self, forKey: .soldCents)
        collectedCents = try c.decode(Int.self, forKey: .collectedCents)
        bills = try c.decode(Int.self, forKey: .bills)
        covers = try c.decode(Int.self, forKey: .covers)
        averageBillCents = try c.decodeIfPresent(Int.self, forKey: .averageBillCents)
        // Le tre voci nuove della 00035: assenti su un database alla 00030.
        discountsCents = try c.decodeIfPresent(Int.self, forKey: .discountsCents) ?? 0
        tipsCents = try c.decodeIfPresent(Int.self, forKey: .tipsCents) ?? 0
        refundsCents = try c.decodeIfPresent(Int.self, forKey: .refundsCents) ?? 0
        previousWeek = try c.decodeIfPresent(DaySummary.self, forKey: .previousWeek)
        byMethod = try c.decodeIfPresent([MethodTotal].self, forKey: .byMethod) ?? []
        byHour = try c.decodeIfPresent([HourSales].self, forKey: .byHour) ?? []
        topItems = try c.decodeIfPresent([ItemSales].self, forKey: .topItems) ?? []
        waiters = try c.decodeIfPresent([WaiterSales].self, forKey: .waiters) ?? []
        prepTimes = try c.decodeIfPresent([PrepTime].self, forKey: .prepTimes) ?? []
    }
}

/// Il riassunto di una giornata: quello che serve a confrontarla con un'altra.
public struct DaySummary: Decodable, Sendable, Equatable {
    public let day: Date
    public let soldCents: Int
    public let collectedCents: Int
    public let bills: Int
    public let covers: Int

    public init(day: Date, soldCents: Int, collectedCents: Int, bills: Int, covers: Int) {
        self.day = day
        self.soldCents = soldCents
        self.collectedCents = collectedCents
        self.bills = bills
        self.covers = covers
    }

    private enum CodingKeys: String, CodingKey {
        case day = "giornata", soldCents = "vendutoCents", collectedCents = "incassatoCents"
        case bills = "conti", covers = "coperti"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try PostgresDay<RomeDay>.date(c.decode(String.self, forKey: .day))
        soldCents = try c.decode(Int.self, forKey: .soldCents)
        collectedCents = try c.decode(Int.self, forKey: .collectedCents)
        bills = try c.decode(Int.self, forKey: .bills)
        covers = try c.decode(Int.self, forKey: .covers)
    }
}

/// Una giornata del periodo, come la restituisce `report_range`: una riga del
/// registro dei corrispettivi.
public struct PeriodDay: Decodable, Sendable, Equatable, Identifiable {
    public let day: Date
    public let soldCents: Int
    public let collectedCents: Int
    public let bills: Int
    public let covers: Int
    public let refundsCents: Int
    public let byMethod: [MethodTotal]

    public var id: Date { day }

    public init(day: Date, soldCents: Int, collectedCents: Int, bills: Int, covers: Int,
                refundsCents: Int, byMethod: [MethodTotal]) {
        self.day = day
        self.soldCents = soldCents
        self.collectedCents = collectedCents
        self.bills = bills
        self.covers = covers
        self.refundsCents = refundsCents
        self.byMethod = byMethod
    }

    /// L'incasso di un metodo nella giornata; zero se non è stato usato.
    public func collected(by method: PaymentMethodDB) -> Int {
        byMethod.first { $0.method == method }?.totalCents ?? 0
    }

    private enum CodingKeys: String, CodingKey {
        case day = "giornata", soldCents = "vendutoCents", collectedCents = "incassatoCents"
        case bills = "conti", covers = "coperti", refundsCents = "resiCents"
        case byMethod = "perMetodo"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try PostgresDay<RomeDay>.date(c.decode(String.self, forKey: .day))
        soldCents = try c.decode(Int.self, forKey: .soldCents)
        collectedCents = try c.decode(Int.self, forKey: .collectedCents)
        bills = try c.decode(Int.self, forKey: .bills)
        covers = try c.decode(Int.self, forKey: .covers)
        refundsCents = try c.decode(Int.self, forKey: .refundsCents)
        byMethod = try c.decode([MethodTotal].self, forKey: .byMethod)
    }
}

/// L'incasso di un metodo di pagamento.
public struct MethodTotal: Decodable, Sendable, Equatable {
    public let method: PaymentMethodDB
    public let totalCents: Int
    /// Quanti pagamenti: per i buoni pasto è il numero da mettere in distinta.
    public let movements: Int

    public init(method: PaymentMethodDB, totalCents: Int, movements: Int) {
        self.method = method
        self.totalCents = totalCents
        self.movements = movements
    }

    private enum CodingKeys: String, CodingKey {
        case method = "metodo", totalCents = "totaleCents", movements = "movimenti"
    }
}

/// Il venduto di un'ora del giorno (0-23, ora di Roma).
public struct HourSales: Decodable, Sendable, Equatable {
    public let hour: Int
    public let soldCents: Int
    public let bills: Int

    public init(hour: Int, soldCents: Int, bills: Int) {
        self.hour = hour
        self.soldCents = soldCents
        self.bills = bills
    }

    private enum CodingKeys: String, CodingKey {
        case hour = "ora", soldCents = "vendutoCents", bills = "conti"
    }
}

/// Un piatto e quanto ha reso.
public struct ItemSales: Decodable, Sendable, Equatable {
    public let name: String
    public let pieces: Int
    public let soldCents: Int

    public init(name: String, pieces: Int, soldCents: Int) {
        self.name = name
        self.pieces = pieces
        self.soldCents = soldCents
    }

    private enum CodingKeys: String, CodingKey {
        case name = "nome", pieces = "pezzi", soldCents = "vendutoCents"
    }
}

/// La resa di un cameriere.
public struct WaiterSales: Decodable, Sendable, Equatable {
    /// `nil` per i conti senza cameriere: banco, asporto, portali.
    public let name: String?
    public let bills: Int
    public let covers: Int
    public let soldCents: Int

    public init(name: String?, bills: Int, covers: Int, soldCents: Int) {
        self.name = name
        self.bills = bills
        self.covers = covers
        self.soldCents = soldCents
    }

    private enum CodingKeys: String, CodingKey {
        case name = "nome", bills = "conti", covers = "coperti", soldCents = "vendutoCents"
    }
}

/// I tempi di cucina di un reparto, in secondi.
public struct PrepTime: Decodable, Sendable, Equatable {
    public let department: String
    public let lines: Int
    /// Da quando la riga è partita a quando è pronta: l'attesa del cliente.
    public let waitSeconds: Int?
    /// Da quando la cucina l'ha presa a quando è pronta; `nil` se nessuno ha
    /// usato il primo tap.
    public let prepSeconds: Int?
    public let maxWaitSeconds: Int?

    public init(department: String, lines: Int, waitSeconds: Int?, prepSeconds: Int?,
                maxWaitSeconds: Int?) {
        self.department = department
        self.lines = lines
        self.waitSeconds = waitSeconds
        self.prepSeconds = prepSeconds
        self.maxWaitSeconds = maxWaitSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case department = "reparto", lines = "righe", waitSeconds = "attesaSecondi"
        case prepSeconds = "preparazioneSecondi", maxWaitSeconds = "attesaMassimaSecondi"
    }
}

/// I corrispettivi di una giornata a un'aliquota: una riga del registro.
public struct VATDay: Decodable, Sendable, Equatable, Identifiable {
    public let day: Date
    /// L'aliquota in percentuale; `nil` per i documenti precedenti la 0.5, di
    /// cui non si è conservata la scomposizione.
    public let rate: Double?
    /// Scontrini usciti dal registratore.
    public let salesCents: Int
    /// Vendite chiuse con il registratore fermo, regolarizzate o no.
    public let emergencyCents: Int
    /// La parte di ``emergencyCents`` che aspetta ancora il suo documento.
    public let toRegularizeCents: Int
    public let refundsCents: Int
    /// Vendite ed emergenze meno resi, IVA compresa.
    public let netCents: Int
    /// Il netto senza IVA; `nil` quando l'aliquota non è nota.
    public let taxableCents: Int?

    public var id: String { "\(day.timeIntervalSinceReferenceDate)-\(rate ?? -1)" }

    /// L'IVA compresa nel netto; `nil` quando l'aliquota non è nota.
    public var vatCents: Int? { taxableCents.map { netCents - $0 } }

    public init(day: Date, rate: Double?, salesCents: Int, emergencyCents: Int = 0,
                toRegularizeCents: Int = 0, refundsCents: Int = 0, netCents: Int,
                taxableCents: Int?) {
        self.day = day
        self.rate = rate
        self.salesCents = salesCents
        self.emergencyCents = emergencyCents
        self.toRegularizeCents = toRegularizeCents
        self.refundsCents = refundsCents
        self.netCents = netCents
        self.taxableCents = taxableCents
    }

    private enum CodingKeys: String, CodingKey {
        case day = "giornata", rate = "aliquota", salesCents = "venditeCents"
        case emergencyCents = "emergenzaCents", toRegularizeCents = "daRegolarizzareCents"
        case refundsCents = "resiCents", netCents = "nettoCents", taxableCents = "imponibileCents"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try PostgresDay<RomeDay>.date(c.decode(String.self, forKey: .day))
        rate = try c.decodeIfPresent(Double.self, forKey: .rate)
        salesCents = try c.decode(Int.self, forKey: .salesCents)
        emergencyCents = try c.decode(Int.self, forKey: .emergencyCents)
        toRegularizeCents = try c.decode(Int.self, forKey: .toRegularizeCents)
        refundsCents = try c.decode(Int.self, forKey: .refundsCents)
        netCents = try c.decode(Int.self, forKey: .netCents)
        taxableCents = try c.decodeIfPresent(Int.self, forKey: .taxableCents)
    }
}
