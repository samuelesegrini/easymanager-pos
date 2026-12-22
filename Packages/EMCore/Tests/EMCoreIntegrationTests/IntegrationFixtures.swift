import Foundation
import Supabase
import Testing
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

/// Apre il turno del Titolare del seed (PIN `9999`) sulla postazione già
/// autenticata: dalla 00036 le RPC sensibili prendono la persona dal turno, e
/// una postazione senza turno non incassa né annulla.
func enterShift(_ client: SupabaseClient) async throws {
    struct Persona: Decodable { let id: UUID }
    let titolare: [Persona] = try await client.from("staff").select("id")
        .eq("name", value: "Titolare").execute().value
    let id = try #require(titolare.first?.id)
    let aperto: Bool = try await client.rpc("verify_pin", params: RPCParams.postgres([
        "staff_id": id, "pin": "9999",
    ])).execute().value
    #expect(aperto)
}
