import Foundation
import Supabase

public enum SupabaseConfig {
    /// Valori del Supabase locale (`supabase start`); la chiave anon locale è
    /// la demo-key fissa del CLI. In produzione si sovrascrive via variabili
    /// d'ambiente EM_SUPABASE_URL / EM_SUPABASE_ANON_KEY nello scheme.
    public static func makeClient() -> SupabaseClient {
        let env = ProcessInfo.processInfo.environment
        let url = URL(string: env["EM_SUPABASE_URL"] ?? "http://127.0.0.1:54321")!
        let key = env["EM_SUPABASE_ANON_KEY"] ?? localAnonKey
        return SupabaseClient(supabaseURL: url, supabaseKey: key)
    }

    static let localAnonKey =
        "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"
}
