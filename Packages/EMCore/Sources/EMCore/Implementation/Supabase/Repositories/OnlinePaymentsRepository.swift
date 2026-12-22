internal import EMCoreDomain
import Foundation
import Supabase

/// La risposta della funzione `pagamenti`. `stato` manca quando al dispositivo
/// non è mai stato mandato niente.
struct OnlinePaymentRecord: Decodable, Sendable {
    let stato: OnlinePaymentState?
    let riferimento: String?
    let dettaglio: String?
    let qr: String?
    let iniziato: Date?

    var domain: OnlinePayment? {
        stato.map {
            OnlinePayment(state: $0, reference: riferimento, detail: dettaglio,
                          qrText: qr, startedAt: iniziato)
        }
    }
}

struct OnlineReadersRecord: Decodable, Sendable {
    struct Reader: Decodable, Sendable {
        let id: String
        let nome: String
    }
    let lettori: [Reader]

    var domain: [OnlineReader] { lettori.map { OnlineReader(id: $0.id, name: $0.nome) } }
}

/// Le chiavi dei servizi stanno nella funzione `pagamenti`, e questo è solo il
/// filo che la chiama.
struct SupabaseOnlinePayments: OnlinePaymentsBackend {
    let client: SupabaseClient

    private struct Request: Encodable, Sendable {
        let azione: String
        var dispositivo: UUID?
        var fornitore: String?
        var codice: String?
        var nome: String?
    }

    private struct ReadyRecord: Decodable, Sendable {
        let pronto: Bool
        let dettaglio: String?
    }

    private func call<Response: Decodable & Sendable>(
        _ request: Request, disposition: MutationDisposition = .notSent
    ) async throws(EMCoreError) -> Response {
        try await SupabaseFailureTranslation.call(
            operation: "payments.\(request.azione)", disposition: disposition
        ) {
            try await client.functions.invoke(
                "pagamenti",
                options: FunctionInvokeOptions(body: request)
            ) { data, _ in try EMJSON.decoder.decode(Response.self, from: data) }
        }
    }

    func start(deviceID: UUID) async throws(EMCoreError) -> OnlinePayment {
        let record: OnlinePaymentRecord = try await call(
            Request(azione: "avvia", dispositivo: deviceID), disposition: .mayHaveCommitted)
        guard let payment = record.domain else {
            throw .invalidResponse(ResponseFailure(diagnosticCode: "missing-state"))
        }
        return payment
    }

    func latest(deviceID: UUID) async throws(EMCoreError) -> OnlinePayment? {
        let record: OnlinePaymentRecord = try await call(Request(azione: "stato", dispositivo: deviceID))
        return record.domain
    }

    func cancel(deviceID: UUID) async throws(EMCoreError) -> OnlinePayment? {
        let record: OnlinePaymentRecord = try await call(
            Request(azione: "annulla", dispositivo: deviceID), disposition: .mayHaveCommitted)
        return record.domain
    }

    func problem(deviceID: UUID) async throws(EMCoreError) -> String? {
        let record: ReadyRecord = try await call(Request(azione: "prova", dispositivo: deviceID))
        return record.pronto ? nil : record.dettaglio ?? ""
    }

    func readers(provider: String) async throws(EMCoreError) -> [OnlineReader] {
        let record: OnlineReadersRecord = try await call(Request(azione: "lettori", fornitore: provider))
        return record.domain
    }

    func pair(provider: String, code: String, name: String) async throws(EMCoreError) -> OnlineReader? {
        let record: OnlineReadersRecord = try await call(
            Request(azione: "abbina", fornitore: provider, codice: code, nome: name),
            disposition: .mayHaveCommitted)
        return record.domain.first
    }
}

extension OnlinePayments {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseOnlinePayments(client: client))
    }
}
