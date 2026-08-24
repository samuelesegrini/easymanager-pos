import Foundation
import EMIntegrationsKit

/// Il driver dell'hub **Deliverect**, che porta Glovo, Deliveroo e JustEat con una
/// sola integrazione (spec §9: nemmeno i concorrenti li integrano uno per uno).
///
/// Fa due cose sole, come i driver hardware: traduce il payload del portale in un
/// ordine del nostro dominio, e rimanda indietro lo stato. Non conosce il database
/// e non scrive niente: chi importa è l'Edge Function, che è l'unica ad avere le
/// credenziali di servizio.
public struct DeliverectProvider: DeliveryProvider {
    /// Dove chiamare e con quale token. Le credenziali arrivano dall'ambiente,
    /// mai dal repository.
    public struct Configuration: Sendable {
        public let apiBase: URL
        public let token: String
        public init(apiBase: URL, token: String) {
            self.apiBase = apiBase
            self.token = token
        }
    }

    public let source = "deliverect"
    private let configuration: Configuration
    private let session: URLSession

    public init(configuration: Configuration, session: URLSession = .shared) {
        self.configuration = configuration
        self.session = session
    }

    // La forma del payload Deliverect che ci interessa. Deliberatamente parziale:
    // di un ordine servono identità, cliente e righe — il resto lo ignoriamo invece
    // di modellarlo e doverlo mantenere.
    private struct Payload: Decodable {
        struct Customer: Decodable { let name: String? }
        struct Item: Decodable {
            let plu: String?
            let quantity: Int?
            let remark: String?
        }
        let channelOrderId: String?
        let customer: Customer?
        let pickupTime: String?
        let items: [Item]?
    }

    public func parseOrder(_ payload: Data) throws -> ExternalOrder {
        let decoded: Payload
        do {
            decoded = try JSONDecoder().decode(Payload.self, from: payload)
        } catch {
            throw IntegrationError.malformedPayload("JSON non leggibile")
        }
        guard let ref = decoded.channelOrderId, !ref.isEmpty else {
            throw IntegrationError.malformedPayload("manca channelOrderId")
        }
        guard let items = decoded.items, !items.isEmpty else {
            // Un ordine senza righe non è un ordine: in cucina arriverebbe un
            // ticket vuoto e nessuno saprebbe cosa preparare.
            throw IntegrationError.malformedPayload("ordine senza righe")
        }

        let lines = try items.map { item -> ExternalOrderLine in
            guard let plu = item.plu, !plu.isEmpty else {
                throw IntegrationError.malformedPayload("riga senza codice piatto (plu)")
            }
            return ExternalOrderLine(externalItemRef: plu,
                                     quantity: max(item.quantity ?? 1, 1),
                                     note: item.remark?.isEmpty == false ? item.remark : nil)
        }

        return ExternalOrder(
            source: source,
            externalRef: ref,
            customerName: decoded.customer?.name,
            covers: 1,                                   // il delivery non ha coperti
            lines: lines,
            scheduledAt: decoded.pickupTime.flatMap { ISO8601DateFormatter().date(from: $0) })
    }

    public func send(_ state: ExternalOrderState, for externalRef: String) async throws {
        var request = URLRequest(url: configuration.apiBase
            .appendingPathComponent("orders")
            .appendingPathComponent(externalRef)
            .appendingPathComponent("status"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["status": state.rawValue])

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw IntegrationError.notReachable(configuration.apiBase.host() ?? "deliverect")
        }
        guard let http = response as? HTTPURLResponse else {
            throw IntegrationError.malformedPayload("risposta senza stato HTTP")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw IntegrationError.rejected(
                "HTTP \(http.statusCode): \(String(decoding: data, as: UTF8.self).prefix(120))")
        }
    }
}
