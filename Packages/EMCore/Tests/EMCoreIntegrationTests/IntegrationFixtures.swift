import Foundation
import Supabase
@testable import EMCore
@testable import EMCoreDomain

let integrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"

func makeTestVendorClient() -> SupabaseClient {
    let environment = ProcessInfo.processInfo.environment
    let endpoint = URL(
        string: environment["EM_SUPABASE_URL"] ?? "http://127.0.0.1:54321"
    )!
    let key = environment["EM_SUPABASE_ANON_KEY"]
        ?? "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"
    return SupabaseConfig.makeClient(configuration: EMCoreConfiguration(
        endpoint: endpoint,
        publicKey: key,
        sessionPersistence: .memory
    ))
}

/// Entra come postazione admin sul Supabase locale. Credenziali del seed
/// (vedi ledger): i test d'integrazione girano solo con `EM_IT=1` e
/// `supabase start`.
func signInAdmin(_ client: SupabaseClient) async throws {
    try await client.auth.signIn(email: "admin@dev.local", password: "dev-password")
}
