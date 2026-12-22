internal import EMCoreDomain
internal import Foundation
import Supabase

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
                    auth: .init(emitLocalSessionAsInitialSession: true)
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
                )
            )
        )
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
