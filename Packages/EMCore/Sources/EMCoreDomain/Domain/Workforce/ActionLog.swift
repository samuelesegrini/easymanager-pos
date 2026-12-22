public import Foundation

/// Che cosa è successo, nel registro delle azioni sensibili (migrazione `00036`).
public enum ActionKind: String, Codable, Sendable, CaseIterable {
    case turnoAperto = "turno_aperto"
    case turnoChiuso = "turno_chiuso"
    case pinErrato = "pin_errato"
    case annullamento
    case sconto
    case reso
    case prezzoLibero = "prezzo_libero"
    case cambioListino = "cambio_listino"
    case riscattoPunti = "riscatto_punti"
    /// Un conto uscito senza essere pagato, intestato a un cliente (`00038`).
    case sospeso
    /// Una riga tolta da un conto aperto (`00039`).
    case storno
    /// Un conto passato a un altro tavolo (`00039`).
    case spostamento
    /// Due conti diventati uno (`00039`).
    case unione
    /// Un pagamento con carta di cui non si conosce l'esito (`00041`).
    case posIncerto = "pos_incerto"
    /// Com'è finito, dopo averlo verificato sul terminale (`00041`).
    case posVerificato = "pos_verificato"
    /// Un preconto stampato (`00042`).
    case preconto
    /// Il cassetto aperto senza un incasso (`00044`).
    case cassetto
    case cassaAperta = "cassa_aperta"
    case movimentoCassa = "movimento_cassa"
    case cassaChiusa = "cassa_chiusa"
    /// Una vendita chiusa con il registratore fermo (`00043`).
    case emergenzaFiscale = "emergenza_fiscale"
    case regolarizzazione
    /// I dati di un cliente consegnati a chi li ha chiesti (`00050`).
    case clienteEsportato = "cliente_esportato"
    /// Un cliente reso anonimo (`00050`).
    case clienteCancellato = "cliente_cancellato"
    /// La giornata chiusa sul registratore fiscale (`00053`).
    case chiusuraFiscale = "chiusura_fiscale"
}

/// Una riga del registro delle azioni sensibili.
///
/// Il registro non si modifica e non si cancella (un trigger lo rifiuta anche
/// al proprietario), e lo legge solo una postazione admin. La persona è quella
/// del turno aperto lato server, non quella che il client ha dichiarato.
public struct ActionLogEntry: Decodable, Sendable, Identifiable, Equatable {
    public let id: Int
    public let at: Date
    public let action: ActionKind
    public let staffId: UUID?
    /// Il nome della persona, per chi legge; `nil` se l'azione non ne ha una.
    public let staffName: String?
    /// Il ruolo della postazione da cui è partita.
    public let stationRole: String?
    public let orderId: UUID?
    public let amountCents: Int?
    /// I dettagli dell'azione (motivo dello sconto, punti riscattati, piatto a
    /// prezzo libero…), come testo.
    public let detail: [String: String]

    public init(id: Int, at: Date, action: ActionKind, staffId: UUID?, staffName: String?,
                stationRole: String?, orderId: UUID?, amountCents: Int?,
                detail: [String: String] = [:]) {
        self.id = id
        self.at = at
        self.action = action
        self.staffId = staffId
        self.staffName = staffName
        self.stationRole = stationRole
        self.orderId = orderId
        self.amountCents = amountCents
        self.detail = detail
    }

    private enum CodingKeys: String, CodingKey {
        case id, at, action, staffId, staffName, stationRole, orderId, amountCents, detail
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        at = try c.decode(Date.self, forKey: .at)
        action = try c.decode(ActionKind.self, forKey: .action)
        staffId = try c.decodeIfPresent(UUID.self, forKey: .staffId)
        staffName = try c.decodeIfPresent(String.self, forKey: .staffName)
        stationRole = try c.decodeIfPresent(String.self, forKey: .stationRole)
        orderId = try c.decodeIfPresent(UUID.self, forKey: .orderId)
        amountCents = try c.decodeIfPresent(Int.self, forKey: .amountCents)
        let grezzo = try c.decodeIfPresent([String: DetailValue].self, forKey: .detail) ?? [:]
        detail = grezzo.compactMapValues(\.testo)
    }

    /// Un valore del `jsonb` di dettaglio: testo, numero, vero/falso o nullo.
    private struct DetailValue: Decodable {
        let testo: String?

        init(from decoder: any Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { testo = nil }
            else if let s = try? c.decode(String.self) { testo = s }
            else if let n = try? c.decode(Int.self) { testo = String(n) }
            else if let d = try? c.decode(Double.self) { testo = String(d) }
            else if let b = try? c.decode(Bool.self) { testo = b ? "sì" : "no" }
            else { testo = nil }
        }
    }
}
