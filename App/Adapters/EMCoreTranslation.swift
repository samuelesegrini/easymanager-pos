import EMCoreDomain
import EMEssentials

// Dalla 0.1 di EasyManagerKit i pacchetti di funzionalita' non conoscono EMCore:
// ognuno ha il proprio vocabolario e il proprio protocollo di persistenza. Il
// ponte tra i due vive qui, nell'app, che e' l'unica a costruire un
// `EMCoreClient`. Ogni adattatore fa due cose sole: chiama il modulo di EMCore
// e traduce valori e fallimenti nel vocabolario del pacchetto.

extension AsyncStream {
    /// Traduce un flusso di aggiornamenti di EMCore nel `ResourceUpdate` di
    /// EMEssentials, che e' quello che i pacchetti di funzionalita' leggono.
    ///
    /// Stesso contratto del flusso d'origine: tiene solo l'ultimo valore e
    /// smette di ascoltare quando chi legge se ne va.
    func bridgedToEssentials<Value: Sendable, MappedValue: Sendable, MappedFailure: Error & Sendable>(
        value transformValue: @escaping @Sendable (Value) -> MappedValue,
        failure transformFailure: @escaping @Sendable (EMCoreError) -> MappedFailure
    ) -> AsyncStream<EMEssentials.ResourceUpdate<MappedValue, MappedFailure>>
    where Element == EMCoreDomain.ResourceUpdate<Value, EMCoreError> {
        let (stream, continuation) = AsyncStream<
            EMEssentials.ResourceUpdate<MappedValue, MappedFailure>
        >.makeStream(bufferingPolicy: .bufferingNewest(1))
        let upstream = self
        let pump = Task {
            // Senza uscita anticipata se il task è annullato: a chiudere il flusso
            // d'origine è `next()`, e uscendo dal ciclo resterebbe aperto.
            for await update in upstream {
                switch update {
                case .current(let value):
                    continuation.yield(.current(transformValue(value)))
                case .stale(let value, let failure):
                    continuation.yield(.stale(value.map(transformValue), transformFailure(failure)))
                }
            }
            continuation.finish()
        }
        continuation.onTermination = { @Sendable _ in pump.cancel() }
        return stream
    }
}

/// I fallimenti di persistenza che magazzino, fidelizzazione e prenotazioni
/// dichiarano con la stessa forma: otto casi, gli stessi nomi.
///
/// Il protocollo esiste perche' la traduzione da ``EMCoreError`` sia scritta una
/// volta sola e valga per tutti e tre: se un pacchetto cambia forma, il
/// compilatore lo dice qui.
protocol EMCorePersistenceFailure: Error, Sendable {
    static var cancelled: Self { get }
    static func mutationMayHaveCommitted(_ code: String?) -> Self
    static func unavailable(_ code: String?) -> Self
    static var unauthenticated: Self { get }
    static func notFound(_ kind: String) -> Self
    static func rejected(_ code: String) -> Self
    static func invalidResponse(_ code: String) -> Self
    static func backend(_ code: String?) -> Self
}

extension EMCorePersistenceFailure {
    init(_ error: EMCoreError) {
        switch error {
        case .cancelled(.mayHaveCommitted):
            self = .mutationMayHaveCommitted("cancelled")
        case .connectivity(let failure) where failure.disposition == .mayHaveCommitted:
            self = .mutationMayHaveCommitted(failure.diagnosticCode)
        case .cancelled:
            self = .cancelled
        case .connectivity(let failure):
            self = .unavailable(failure.diagnosticCode)
        case .configuration:
            self = .unavailable("configuration")
        case .unauthenticated:
            self = .unauthenticated
        case .forbidden:
            self = .rejected("forbidden")
        case .validation(let failure):
            self = .rejected(failure.diagnosticCode)
        case .conflict(let failure):
            self = .rejected(failure.diagnosticCode)
        case .notFound(let reference):
            self = .notFound(reference.kind)
        case .invalidResponse(let failure):
            self = .invalidResponse(failure.diagnosticCode)
        case .backend(let failure):
            self = .backend(failure.diagnosticCode)
        }
    }

    /// Esegue un'operazione di EMCore traducendone il fallimento.
    ///
    /// Le operazioni di EMCore lanciano solo ``EMCoreError``; la chiusura e'
    /// tipizzata `any Error` perche' Swift non ne deduce ancora il tipo, e il
    /// ramo di riserva non dovrebbe mai scattare.
    static func translating<Value: Sendable>(
        _ operation: () async throws -> Value
    ) async throws(Self) -> Value {
        do {
            return try await operation()
        } catch let error as EMCoreError {
            throw Self(error)
        } catch {
            throw .unavailable(String(describing: error))
        }
    }
}
