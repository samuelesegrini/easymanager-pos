import Foundation
import Supabase

/// La fabbrica del client Supabase condiviso dall'app.
///
/// Costruisce il `SupabaseClient` puntando al backend locale di default e agli
/// endpoint di produzione via variabili d'ambiente. Gestisce anche gli ambienti
/// «sandboxed» (test d'integrazione, preview di Xcode) dove il Keychain può
/// bloccarsi, sostituendolo con uno storage in memoria.
public enum SupabaseConfig {
    /// Valori del Supabase locale (`supabase start`); la chiave anon locale è
    /// la demo-key fissa del CLI. In produzione si sovrascrive via variabili
    /// d'ambiente EM_SUPABASE_URL / EM_SUPABASE_ANON_KEY nello scheme.
    public static func makeClient() -> SupabaseClient {
        let env = ProcessInfo.processInfo.environment
        let url = URL(string: env["EM_SUPABASE_URL"] ?? "http://127.0.0.1:54321")!
        let key = env["EM_SUPABASE_ANON_KEY"] ?? localAnonKey
        // Sul dispositivo la sessione va nel Keychain. Nei test di integrazione no:
        // in ambiente CLI sandboxed SecItemCopyMatching si blocca a intermittenza
        // (visto con uno stack sample: l'heartbeat di Realtime rilegge la sessione,
        // più thread finiscono dentro SecurityServer e affamano il pool cooperativo).
        // Stesso discorso per il processo delle preview di Xcode, altrettanto
        // sandboxed: una preview che tocca la rete leggerebbe la sessione.
        let sandboxed = env["EM_IT"] == "1" || env["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        // emitLocalSessionAsInitialSession: adottiamo subito il comportamento che
        // diventerà il default nella prossima major di supabase-swift — la sessione
        // salvata viene emessa così com'è, senza tentare prima un refresh. Oggi non
        // ci cambia nulla perché leggiamo `auth.session`, non lo stream
        // authStateChanges; se un domani ci iscriveremo allo stream, lì va
        // controllato `session.isExpired` prima di considerare l'utente dentro.
        guard sandboxed else {
            return SupabaseClient(
                supabaseURL: url, supabaseKey: key,
                options: .init(auth: .init(emitLocalSessionAsInitialSession: true))
            )
        }
        return SupabaseClient(
            supabaseURL: url, supabaseKey: key,
            options: .init(auth: .init(
                storage: InMemoryAuthStorage(),
                emitLocalSessionAsInitialSession: true
            ))
        )
    }

    static let localAnonKey =
        "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"
}

/// Sessione in memoria, usata solo dai test: sostituisce il Keychain, che negli
/// ambienti CLI sandboxed può bloccarsi indefinitamente.
final class InMemoryAuthStorage: AuthLocalStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]

    func store(key: String, value: Data) throws {
        lock.lock(); defer { lock.unlock() }
        items[key] = value
    }

    func retrieve(key: String) throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        return items[key]
    }

    func remove(key: String) throws {
        lock.lock(); defer { lock.unlock() }
        items[key] = nil
    }
}
