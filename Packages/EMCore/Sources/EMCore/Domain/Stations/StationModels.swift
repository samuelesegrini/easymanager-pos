public import Foundation

/// Il ruolo operativo di una postazione, che ne determina le schermate disponibili.
public enum StationRole: String, Codable, Sendable, CaseIterable {
    /// Cassa: conti, incassi e chiusure.
    case cassa
    /// Sala: presa comande ai tavoli.
    case sala
    /// Cucina: monitor delle comande in preparazione.
    case cucina
    /// Amministrazione: configurazione di menù, dispositivi e personale.
    case admin
}

/// Una postazione fisica del locale (un iPad in cassa, in sala, in cucina…).
///
/// Corrisponde a una riga della tabella `stations`. Il suo ``role`` decide cosa
/// mostra l'app; l'associazione con l'utente di autenticazione è in ``authUserId``.
public struct Station: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// Il nome mostrato all'operatore (per esempio `"Cassa 1"`).
    public let name: String
    /// Il ruolo operativo della postazione.
    public let role: StationRole
    /// Il reparto di competenza, quando il ruolo ne prevede uno (per esempio la cucina).
    public let department: String?
    /// L'utente di autenticazione legato a questa postazione, se accreditata.
    public let authUserId: UUID?
    /// L'istante di creazione della postazione.
    public let createdAt: Date
    /// Se questa postazione fa sentire i suoni di avviso.
    public let soundEnabled: Bool
    /// Se questa postazione vibra — dove c'è un motore che lo permetta.
    public let hapticsEnabled: Bool
    /// Il volume degli avvisi, da 0 a 100.
    public let soundVolume: Int

    /// Crea una postazione.
    ///
    /// I tre parametri del feedback hanno un default: chi costruisce una
    /// `Station` senza pensarci (preview, test) non deve sapere che esistono.
    public init(id: UUID, name: String, role: StationRole, department: String?,
                authUserId: UUID?, createdAt: Date,
                soundEnabled: Bool = true, hapticsEnabled: Bool = true,
                soundVolume: Int = 80) {
        self.id = id
        self.name = name
        self.role = role
        self.department = department
        self.authUserId = authUserId
        self.createdAt = createdAt
        self.soundEnabled = soundEnabled
        self.hapticsEnabled = hapticsEnabled
        self.soundVolume = soundVolume
    }

    /// Le tre colonne del feedback sono arrivate con la migrazione `00027`:
    /// contro un database non ancora migrato mancano dal payload, e la
    /// postazione deve partire lo stesso invece di non configurarsi affatto.
    ///
    /// - Note: i default sono `true`, `true` e `80`, non i valori neutri dei
    ///   rispettivi tipi. La decodifica esplicita evita di spegnere gli avvisi
    ///   quando legge un payload prodotto prima della migrazione.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        role = try c.decode(StationRole.self, forKey: .role)
        department = try c.decodeIfPresent(String.self, forKey: .department)
        authUserId = try c.decodeIfPresent(UUID.self, forKey: .authUserId)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        soundEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? true
        hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        soundVolume = try c.decodeIfPresent(Int.self, forKey: .soundVolume) ?? 80
    }
}

#if DEBUG
// Dati finti per le preview. Vivono qui perché il memberwise init di queste
// struct è internal: senza, il target App non potrebbe costruirsele.
public extension Station {
    static let previewCassa = Station(
        id: UUID(), name: "Cassa 1", role: .cassa, department: nil,
        authUserId: nil, createdAt: Date())
    static let previewSala = Station(
        id: UUID(), name: "Sala 1", role: .sala, department: nil,
        authUserId: nil, createdAt: Date())
    static let previewAdmin = Station(
        id: UUID(), name: "Admin", role: .admin, department: nil,
        authUserId: nil, createdAt: Date())
}

#endif
