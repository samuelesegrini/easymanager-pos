import Foundation
import Network
import Observation

/// Una stampante trovata sulla rete del locale.
struct DispositivoTrovato: Identifiable, Equatable, Sendable {
    let nome: String
    let indirizzo: String
    var id: String { indirizzo }
}

/// Cerca le stampanti che si annunciano con Bonjour.
///
/// È un aiuto a scrivere l'indirizzo, non l'unica strada: molti dispositivi (i
/// POS soprattutto) non si annunciano, e il campo dell'indirizzo resta lì.
@Observable
@MainActor
final class RicercaDispositivi {
    /// Gli stessi di `NSBonjourServices`: iOS ignora in silenzio gli altri.
    nonisolated static let servizi = ["_pdl-datastream._tcp", "_printer._tcp", "_ipp._tcp"]

    private(set) var trovati: [DispositivoTrovato] = []
    /// iOS ha negato la rete locale, o la rete non c'è.
    private(set) var bloccata = false
    private var browsers: [NWBrowser] = []
    private var risolti: Set<String> = []

    func avvia() {
        ferma()
        trovati = []
        bloccata = false
        for servizio in Self.servizi {
            let browser = NWBrowser(for: .bonjour(type: servizio, domain: nil), using: .tcp)
            browser.stateUpdateHandler = { [weak self] stato in
                if case .waiting = stato { Task { @MainActor in self?.bloccata = true } }
            }
            browser.browseResultsChangedHandler = { [weak self] risultati, _ in
                let servizi = risultati.compactMap { risultato -> (String, NWEndpoint)? in
                    guard case .service(let nome, _, _, _) = risultato.endpoint else { return nil }
                    return (nome, risultato.endpoint)
                }
                Task { @MainActor in
                    for (nome, endpoint) in servizi { self?.risolvi(nome, endpoint) }
                }
            }
            browser.start(queue: .main)
            browsers.append(browser)
        }
    }

    func ferma() {
        browsers.forEach { $0.cancel() }
        browsers = []
        risolti = []
    }

    /// Bonjour dice un nome; il driver vuole un indirizzo. Lo si chiede aprendo
    /// una connessione e guardando dove è arrivata.
    private func risolvi(_ nome: String, _ endpoint: NWEndpoint) {
        // La stessa stampante si annuncia con più servizi: basta il primo.
        guard risolti.insert(nome).inserted else { return }
        Task {
            guard let indirizzo = await Self.indirizzo(di: endpoint) else {
                risolti.remove(nome)
                return
            }
            guard !trovati.contains(where: { $0.indirizzo == indirizzo }) else { return }
            trovati.append(DispositivoTrovato(nome: nome, indirizzo: indirizzo))
            trovati.sort { $0.nome.localizedStandardCompare($1.nome) == .orderedAscending }
        }
    }

    private nonisolated static func indirizzo(di endpoint: NWEndpoint) async -> String? {
        let parametri = NWParameters.tcp
        // Si salva un IPv4: quello IPv6 locale cambia interfaccia per interfaccia.
        if let ip = parametri.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let connessione = NWConnection(to: endpoint, using: parametri)
        defer { connessione.cancel() }
        let stati = AsyncStream<NWConnection.State> { continuation in
            connessione.stateUpdateHandler = { continuation.yield($0) }
            connessione.start(queue: .global(qos: .userInitiated))
        }
        let limite = Task {
            try await Task.sleep(for: .seconds(5))
            connessione.cancel()
        }
        defer { limite.cancel() }
        for await stato in stati {
            switch stato {
            case .ready:
                guard case .hostPort(let host, _) = connessione.currentPath?.remoteEndpoint else { return nil }
                return testo(host)
            case .failed, .cancelled: return nil
            default: continue
            }
        }
        return nil
    }

    /// L'indirizzo senza l'interfaccia (`192.168.1.50%en0`).
    nonisolated static func testo(_ host: NWEndpoint.Host) -> String? {
        "\(host)".split(separator: "%").first.map(String.init)
    }
}
