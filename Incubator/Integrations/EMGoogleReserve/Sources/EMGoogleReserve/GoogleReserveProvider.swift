import Foundation
import EMIntegrationsKit

/// Il driver di **Reserve with Google**.
///
/// Google manda gli istanti come secondi epoch **in stringa**: è la differenza
/// pratica più fastidiosa rispetto a TheFork, ed è tutta qui dentro — chi sta sopra
/// vede solo `ExternalReservation`.
public struct GoogleReserveProvider: BookingProvider {
    public let source = "google"

    public init() {}

    private struct Payload: Decodable {
        struct User: Decodable {
            let givenName: String?
            let familyName: String?
            let telephone: String?
        }
        let bookingId: String?
        let userInformation: User?
        let partySize: Int?
        let startSec: String?
        let durationSec: String?
    }

    public func parseReservation(_ payload: Data) throws -> ExternalReservation {
        let decoded: Payload
        do {
            decoded = try JSONDecoder().decode(Payload.self, from: payload)
        } catch {
            throw IntegrationError.malformedPayload("JSON non leggibile")
        }
        guard let ref = decoded.bookingId, !ref.isEmpty else {
            throw IntegrationError.malformedPayload("manca bookingId")
        }
        guard let startSec = decoded.startSec.flatMap(TimeInterval.init) else {
            throw IntegrationError.malformedPayload("startSec non valido")
        }
        let duration = decoded.durationSec.flatMap(TimeInterval.init) ?? 7200

        let name = [decoded.userInformation?.givenName, decoded.userInformation?.familyName]
            .compactMap { $0 }.joined(separator: " ")

        return ExternalReservation(
            source: source,
            externalRef: ref,
            customerName: name.isEmpty ? "Prenotazione Google" : name,
            phone: decoded.userInformation?.telephone,
            startsAt: Date(timeIntervalSince1970: startSec),
            endsAt: Date(timeIntervalSince1970: startSec + duration),
            covers: max(decoded.partySize ?? 2, 1),
            note: nil)
    }
}
