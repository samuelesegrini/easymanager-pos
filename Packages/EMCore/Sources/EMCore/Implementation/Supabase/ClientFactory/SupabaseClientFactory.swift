internal import EMCoreDomain
internal import Foundation
import Supabase
#if canImport(FoundationNetworking)
internal import FoundationNetworking
#endif

/// Internal vendor-client factory from explicit EMCore configuration.
enum SupabaseConfig {
    static func makeClient(configuration: EMCoreConfiguration) -> SupabaseClient {
        makeClient(
            endpoint: configuration.endpoint,
            publicKey: configuration.publicKey,
            sessionPersistence: configuration.sessionPersistence
        )
    }

    private static func makeClient(
        endpoint: URL,
        publicKey: String,
        sessionPersistence: SessionPersistence
    ) -> SupabaseClient {
        // La sessione persistente sta nel portachiavi, che su Linux non c'e'.
        #if canImport(Security)
        guard sessionPersistence == .memory else {
            return SupabaseClient(
                supabaseURL: endpoint,
                supabaseKey: publicKey,
                options: .init(
                    db: .init(encoder: EMJSON.encoder, decoder: EMJSON.decoder),
                    auth: .init(emitLocalSessionAsInitialSession: true),
                    global: .init(session: session),
                    realtime: .init(session: .shared)
                )
            )
        }
        #endif
        return SupabaseClient(
            supabaseURL: endpoint,
            supabaseKey: publicKey,
            options: .init(
                db: .init(encoder: EMJSON.encoder, decoder: EMJSON.decoder),
                auth: .init(
                    storage: InMemoryAuthStorage(),
                    emitLocalSessionAsInitialSession: true
                ),
                global: .init(session: session),
                realtime: .init(session: .shared)
            )
        )
    }

    /// Con il Wi-Fi agganciato e Internet che non risponde, il minuto di attesa
    /// di sistema blocca chi sta lavorando. Realtime resta sulla sessione di
    /// sistema: tace fra un battito e l'altro, e un limite breve lo farebbe cadere.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()
}

extension SupabaseClient {
    /// Una lettura che non si ripete da sola: i tentativi li conta
    /// ``SupabaseFailureTranslation``, e sommati a quelli della libreria
    /// tenevano ferma una schermata mezzo minuto a ogni caduta di rete.
    func query(_ table: String) -> PostgrestQueryBuilder {
        from(table).retry(enabled: false)
    }
}

/// Session storage selected by explicit `.memory` configuration.
final class InMemoryAuthStorage: AuthLocalStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]

    func store(key: String, value: Data) throws {
        lock.lock()
        defer { lock.unlock() }
        items[key] = value
    }

    func retrieve(key: String) throws -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return items[key]
    }

    func remove(key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        items[key] = nil
    }
}
