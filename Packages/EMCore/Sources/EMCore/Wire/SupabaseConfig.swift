import Foundation
import Supabase

/// La fabbrica del client Supabase condiviso dall'app.
///
/// Costruisce il `SupabaseClient` puntando al backend locale di default e agli
/// endpoint di produzione via variabili d'ambiente. Gestisce anche gli ambienti
/// «sandboxed» (test d'integrazione, preview di Xcode) dove il Keychain può
/// bloccarsi, sostituendolo con uno storage in memoria.
public enum SupabaseConfig {
    /// Risolve endpoint e chiave: prima l'ambiente (test d'integrazione e
    /// sviluppo da Xcode), poi i valori compilati nel bundle (build reali),
    /// poi il Supabase locale.
    ///
    /// Un valore che è ancora un placeholder `$(...)` o è vuoto conta come
    /// assente: senza questo, una build con la variabile non impostata
    /// partirebbe con un URL letteralmente `$(EM_SUPABASE_URL)`.
    static func endpoint(
        environment: [String: String],
        bundleValues: [String: String]
    ) -> (url: URL, key: String) {
        func value(_ envKey: String, _ bundleKey: String) -> String? {
            for candidate in [environment[envKey], bundleValues[bundleKey]] {
                guard let candidate, !candidate.isEmpty, !candidate.hasPrefix("$(") else { continue }
                return candidate
            }
            return nil
        }
        let raw = value("EM_SUPABASE_URL", "EMSupabaseURL") ?? "http://127.0.0.1:54321"
        let key = value("EM_SUPABASE_ANON_KEY", "EMSupabaseAnonKey") ?? localAnonKey
        return (URL(string: raw) ?? URL(string: "http://127.0.0.1:54321")!, key)
    }

    /// Valori del Supabase locale (`supabase start`); la chiave anon locale è
    /// la demo-key fissa del CLI. Nelle build reali (TestFlight, App Store)
    /// l'ambiente di processo è vuoto — le variabili di build settings di
    /// Xcode esistono solo quando è Xcode a lanciare l'app — quindi
    /// l'endpoint arriva dall'Info.plist, compilato nel binario. Vedi
    /// `endpoint(environment:bundleValues:)`.
    /// `true` se questo endpoint punta alla macchina locale.
    ///
    /// In sviluppo è la normalità; in una build di produzione è un errore di
    /// configurazione, e va detto forte invece di far partire una postazione
    /// che non troverà mai niente.
    static func isLocal(_ url: URL) -> Bool {
        guard let host = url.host() else { return false }
        return ["127.0.0.1", "localhost", "::1"].contains(host)
    }

    public static func makeClient() -> SupabaseClient {
        let env = ProcessInfo.processInfo.environment
        let bundle = Bundle.main.infoDictionary?.compactMapValues { $0 as? String } ?? [:]
        let (url, key) = endpoint(environment: env, bundleValues: bundle)

        // Le build settings mettono un `http://127.0.0.1:54321` di comodo per lo
        // sviluppo: è un valore plausibile, quindi la guardia sul placeholder
        // non lo intercetta. Senza questo controllo una build TestFlight senza
        // override partirebbe puntando alla macchina di chi l'ha compilata — che
        // è esattamente il difetto per cui l'endpoint è stato spostato nel
        // bundle. Meglio non partire, con scritto perché.
        #if !DEBUG
        precondition(
            !isLocal(url),
            """
            Supabase non configurato per la produzione: l'endpoint è \(url.absoluteString).
            Compila con EM_SUPABASE_URL e EM_SUPABASE_ANON_KEY dei valori veri
            (xcodebuild EM_SUPABASE_URL=… EM_SUPABASE_ANON_KEY=…, o un .xcconfig).
            """
        )
        #endif
        // Sul dispositivo la sessione va nel Keychain. Nei test di integrazione no:
        // in ambiente CLI sandboxed SecItemCopyMatching si blocca a intermittenza
        // (visto con uno stack sample: l'heartbeat di Realtime rilegge la sessione,
        // più thread finiscono dentro SecurityServer e affamano il pool cooperativo).
        // Stesso discorso per il processo delle preview di Xcode, altrettanto
        // sandboxed: una preview che tocca la rete leggerebbe la sessione.
        let sandboxed = env["EM_IT"] == "1"
            || env["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
            || env["XCODE_RUNNING_FOR_PLAYGROUNDS"] == "1"
        // emitLocalSessionAsInitialSession: adottiamo subito il comportamento che
        // diventerà il default nella prossima major di supabase-swift — la sessione
        // salvata viene emessa così com'è, senza tentare prima un refresh. Oggi non
        // ci cambia nulla perché leggiamo `auth.session`, non lo stream
        // authStateChanges; se un domani ci iscriveremo allo stream, lì va
        // controllato `session.isExpired` prima di considerare l'utente dentro.
        guard sandboxed else {
            return SupabaseClient(
                supabaseURL: url, supabaseKey: key,
                options: .init(
                    db: .init(encoder: EMJSON.encoder, decoder: EMJSON.decoder),
                    auth: .init(emitLocalSessionAsInitialSession: true)
                )
            )
        }
        return SupabaseClient(
            supabaseURL: url, supabaseKey: key,
            options: .init(
                db: .init(encoder: EMJSON.encoder, decoder: EMJSON.decoder),
                auth: .init(
                    storage: InMemoryAuthStorage(),
                    emitLocalSessionAsInitialSession: true
                )
            )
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
