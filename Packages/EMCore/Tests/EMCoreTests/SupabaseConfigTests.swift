import Testing
import Foundation
@testable import EMCore

@Suite("SupabaseConfig")
struct SupabaseConfigTests {
    @Test("Senza ambiente usa i valori compilati nel bundle: e' il caso TestFlight")
    func bundleWins() {
        let (url, key) = SupabaseConfig.endpoint(
            environment: [:],
            bundleValues: ["EMSupabaseURL": "https://abc.supabase.co", "EMSupabaseAnonKey": "chiave-prod"]
        )
        #expect(url.absoluteString == "https://abc.supabase.co")
        #expect(key == "chiave-prod")
    }

    @Test("L'ambiente vince sul bundle: serve ai test d'integrazione")
    func environmentOverridesBundle() {
        let (url, key) = SupabaseConfig.endpoint(
            environment: ["EM_SUPABASE_URL": "http://127.0.0.1:54321", "EM_SUPABASE_ANON_KEY": "chiave-locale"],
            bundleValues: ["EMSupabaseURL": "https://abc.supabase.co", "EMSupabaseAnonKey": "chiave-prod"]
        )
        #expect(url.absoluteString == "http://127.0.0.1:54321")
        #expect(key == "chiave-locale")
    }

    @Test("Un placeholder non sostituito vale come assente, non come URL valido")
    func placeholderIsIgnored() {
        let (url, _) = SupabaseConfig.endpoint(
            environment: [:],
            bundleValues: ["EMSupabaseURL": "$(EM_SUPABASE_URL)", "EMSupabaseAnonKey": ""]
        )
        #expect(url.absoluteString == "http://127.0.0.1:54321")
    }
}
