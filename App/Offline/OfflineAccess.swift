import Foundation
import EMCoreDomain

/// Dove si tiene ciò che non deve finire in un file: in produzione il portachiavi.
protocol SecretStore: Sendable {
    func load() -> Data?
    func save(_ data: Data)
}

/// Aprire la postazione quando il server non risponde.
///
/// Ricorda la postazione e, per ogni persona, l'impronta dell'ultimo PIN che
/// **il server ha accettato su questo dispositivo**. Senza rete si entra solo
/// così: chi non è mai entrato qui, o non entra da più di sedici ore (la durata
/// di un turno, come sul server), aspetta la rete.
///
/// Un PIN di quattro cifre si indovina in diecimila tentativi, qualunque sia
/// l'impronta: la difesa vera è che la chiave sta nel portachiavi del
/// dispositivo e che dopo cinque errori si torna a chiedere al server. Senza
/// rete, poi, si battono solo comande: incassi, storni e sconti li autorizza il
/// server, che di questo ingresso non si fida.
@MainActor
final class OfflineAccess {
    enum Verdict: Equatable { case accepted, wrongPIN, needsNetwork }

    static let validity: TimeInterval = 16 * 60 * 60
    static let maximumFailures = 5

    private struct Entry: Codable {
        var fingerprint: Data
        var acceptedAt: Date
        var failures: Int
    }

    private struct Vault: Codable {
        var key: Data
        var entries: [UUID: Entry]
    }

    private let cache: any LocalCache
    private let secrets: any SecretStore
    private let fingerprint: @Sendable (_ message: Data, _ key: Data) -> Data
    private let now: @Sendable () -> Date

    init(
        cache: any LocalCache,
        secrets: any SecretStore,
        fingerprint: @escaping @Sendable (_ message: Data, _ key: Data) -> Data,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.cache = cache
        self.secrets = secrets
        self.fingerprint = fingerprint
        self.now = now
    }

    var station: Station? { cache.read(Station.self, for: "postazione") }

    /// Ricorda la postazione. Se è un'altra, i PIN di quella di prima decadono.
    func remember(_ station: Station) {
        if let known = self.station, known.id != station.id {
            save(Vault(key: Self.newKey(), entries: [:]))
        }
        cache.write(station, for: "postazione")
    }

    /// Il server ha accettato questo PIN: da adesso vale anche senza rete.
    func accept(pin: String, staffID: UUID) {
        var vault = load()
        vault.entries[staffID] = Entry(
            fingerprint: digest(pin, staffID, vault.key), acceptedAt: now(), failures: 0)
        save(vault)
    }

    /// Il server ha rifiutato questo PIN: se era quello ricordato, è cambiato.
    func reject(pin: String, staffID: UUID) {
        var vault = load()
        guard let entry = vault.entries[staffID],
              entry.fingerprint == digest(pin, staffID, vault.key) else { return }
        vault.entries[staffID] = nil
        save(vault)
    }

    func verify(pin: String, staffID: UUID) -> Verdict {
        var vault = load()
        guard var entry = vault.entries[staffID],
              entry.failures < Self.maximumFailures,
              (0..<Self.validity).contains(now().timeIntervalSince(entry.acceptedAt))
        else { return .needsNetwork }

        let matches = entry.fingerprint == digest(pin, staffID, vault.key)
        entry.failures = matches ? 0 : entry.failures + 1
        vault.entries[staffID] = entry
        save(vault)
        return matches ? .accepted : .wrongPIN
    }

    private func digest(_ pin: String, _ staffID: UUID, _ key: Data) -> Data {
        // La persona entra nell'impronta: due PIN uguali non si riconoscono.
        fingerprint(Data("\(staffID.uuidString):\(pin)".utf8), key)
    }

    private func load() -> Vault {
        secrets.load().flatMap { try? JSONDecoder().decode(Vault.self, from: $0) }
            ?? Vault(key: Self.newKey(), entries: [:])
    }

    private func save(_ vault: Vault) {
        guard let data = try? JSONEncoder().encode(vault) else { return }
        secrets.save(data)
    }

    private static func newKey() -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }
}
