import Foundation
import EMIntegrationsKit

/// Il driver di **TheFork**, che copre anche TripAdvisor (stesso gruppo, stessa API).
///
/// Traduce e basta: la prenotazione entra nel locale attraverso l'Edge Function, che
/// è l'unica ad avere le credenziali di servizio. Il tavolo non lo assegna — un
/// portale non conosce la sala.
public struct TheForkProvider: BookingProvider {
    public let source = "thefork"

    public init() {}

    private struct Payload: Decodable {
        struct Guest: Decodable {
            let firstName: String?
            let lastName: String?
            let phone: String?
        }
        let reservationId: String?
        let guest: Guest?
        let partySize: Int?
        let dateTime: String?
        let durationMinutes: Int?
        let specialRequest: String?
    }

    public func parseReservation(_ payload: Data) throws -> ExternalReservation {
        let decoded: Payload
        do {
            decoded = try JSONDecoder().decode(Payload.self, from: payload)
        } catch {
            throw IntegrationError.malformedPayload("JSON non leggibile")
        }
        guard let ref = decoded.reservationId, !ref.isEmpty else {
            throw IntegrationError.malformedPayload("manca reservationId")
        }
        guard let start = decoded.dateTime.flatMap({ ISO8601DateFormatter().date(from: $0) }) else {
            throw IntegrationError.malformedPayload("data e ora non valide")
        }

        let name = [decoded.guest?.firstName, decoded.guest?.lastName]
            .compactMap { $0 }.joined(separator: " ")
        // Una prenotazione senza nome è comunque una prenotazione: si tiene il posto
        // col nome del portale, invece di rifiutare e perdere un tavolo occupato.
        let displayName = name.isEmpty ? "Prenotazione TheFork" : name

        return ExternalReservation(
            source: source,
            externalRef: ref,
            customerName: displayName,
            phone: decoded.guest?.phone,
            startsAt: start,
            endsAt: start.addingTimeInterval(TimeInterval((decoded.durationMinutes ?? 120) * 60)),
            covers: max(decoded.partySize ?? 2, 1),
            note: decoded.specialRequest)
    }
}
