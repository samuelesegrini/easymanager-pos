import Foundation
import EMCore
import EMCoreDomain

/// Resolves process and bundle configuration at the executable boundary.
/// EMCore itself receives only explicit, already-resolved values.
enum EMCoreHostConfiguration {
    /// La configurazione di un ambiente. Se quello di prova non c'è, vale il locale.
    static func resolve(
        ambiente: Ambiente = .corrente,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleValues: [String: String] = Bundle.main.infoDictionary?
            .compactMapValues { $0 as? String } ?? [:]
    ) -> EMCoreConfiguration {
        if ambiente == .prova, let prova = prova(bundleValues: bundleValues) { return prova }

        func value(_ environmentKey: String, _ bundleKey: String) -> String? {
            for candidate in [environment[environmentKey], bundleValues[bundleKey]] {
                guard let candidate,
                      !candidate.isEmpty,
                      !candidate.hasPrefix("$(") else { continue }
                return candidate
            }
            return nil
        }

        let rawEndpoint = value("EM_SUPABASE_URL", "EMSupabaseURL")
            ?? "http://127.0.0.1:54321"
        let endpoint = URL(string: rawEndpoint)
            ?? URL(string: "http://127.0.0.1:54321")!
        let publicKey = value("EM_SUPABASE_ANON_KEY", "EMSupabaseAnonKey")
            ?? localDevelopmentKey
        let usesEphemeralSession = environment["EM_IT"] == "1"
            || environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
            || environment["XCODE_RUNNING_FOR_PLAYGROUNDS"] == "1"

        #if !DEBUG
        precondition(
            !isLocal(endpoint),
            "EMCore backend is not configured for production: \(endpoint.absoluteString)"
        )
        #endif

        return EMCoreConfiguration(
            endpoint: endpoint,
            publicKey: publicKey,
            sessionPersistence: usesEphemeralSession ? .memory : .persistent
        )
    }

    /// Il progetto di prova scritto nella build, `nil` se non ne porta uno.
    static func prova(
        bundleValues: [String: String] = Bundle.main.infoDictionary?
            .compactMapValues { $0 as? String } ?? [:]
    ) -> EMCoreConfiguration? {
        guard let endpoint = bundleValues["EMProvaSupabaseURL"].flatMap(URL.init(string:)),
              endpoint.scheme == "https", endpoint.host() != nil,
              let publicKey = bundleValues["EMProvaSupabaseAnonKey"],
              !publicKey.isEmpty, !publicKey.hasPrefix("$(") else { return nil }
        return EMCoreConfiguration(
            endpoint: endpoint, publicKey: publicKey, sessionPersistence: .persistent)
    }

    static func isLocal(_ url: URL) -> Bool {
        guard let host = url.host() else { return false }
        return ["127.0.0.1", "localhost", "::1"].contains(host)
    }

    private static let localDevelopmentKey =
        "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"
}
