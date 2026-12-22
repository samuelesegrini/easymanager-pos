import Foundation
import Testing
import EMCore
@testable import EasyManager

/// L'ambiente di prova non deve mai toccare i dati del locale.
@Suite("Ambiente di prova")
struct AmbienteTests {
    private let build = [
        "EMSupabaseURL": "https://locale.supabase.co",
        "EMSupabaseAnonKey": "chiave-locale",
        "EMProvaSupabaseURL": "https://prova.supabase.co",
        "EMProvaSupabaseAnonKey": "chiave-prova",
    ]

    @Test("Ogni ambiente ha il suo progetto")
    func progetti() {
        let locale = EMCoreHostConfiguration.resolve(ambiente: .locale, environment: [:], bundleValues: build)
        let prova = EMCoreHostConfiguration.resolve(ambiente: .prova, environment: [:], bundleValues: build)
        #expect(locale.endpoint.host() == "locale.supabase.co")
        #expect(locale.publicKey == "chiave-locale")
        #expect(prova.endpoint.host() == "prova.supabase.co")
        #expect(prova.publicKey == "chiave-prova")
    }

    @Test("Senza un progetto di prova valido l'ambiente non c'è", arguments: [
        ["EMProvaSupabaseURL": "", "EMProvaSupabaseAnonKey": ""],
        ["EMProvaSupabaseURL": "$(EM_PROVA_SUPABASE_URL)", "EMProvaSupabaseAnonKey": "chiave"],
        ["EMProvaSupabaseURL": "https://prova.supabase.co", "EMProvaSupabaseAnonKey": ""],
        ["EMProvaSupabaseURL": "http://127.0.0.1:54321", "EMProvaSupabaseAnonKey": "chiave"],
    ])
    func assente(valori: [String: String]) {
        #expect(EMCoreHostConfiguration.prova(bundleValues: valori) == nil)
    }

    @Test("La scelta si ricorda, e decade se la build non porta più la prova")
    func scelta() throws {
        let nome = "ambiente-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: nome))
        defer { defaults.removePersistentDomain(forName: nome) }

        #expect(Ambiente.scelto(defaults: defaults, provaDisponibile: true) == .locale)
        Ambiente.prova.ricorda(in: defaults)
        #expect(Ambiente.scelto(defaults: defaults, provaDisponibile: true) == .prova)
        #expect(Ambiente.scelto(defaults: defaults, provaDisponibile: false) == .locale)
        Ambiente.locale.ricorda(in: defaults)
        #expect(Ambiente.scelto(defaults: defaults, provaDisponibile: true) == .locale)
    }

    @MainActor
    @Test("Solo nella prova si cambia postazione", arguments: [Ambiente.locale, .prova])
    func cambioPostazione(ambiente: Ambiente) async {
        let model = AppModel(session: PreviewStationSession(), orderDelivery: .preview,
                             data: .preview, ambiente: ambiente)
        await model.start()
        model.cambiaPostazione()
        #expect((model.phase == .needsSetup) == (ambiente == .prova))
    }

    @Test("Coda, copia offline e PIN sono separati")
    func separati() {
        #expect(Ambiente.prova.cartella != Ambiente.locale.cartella)
        #expect(FileCache.app(.prova).directory != FileCache.app(.locale).directory)
        #expect(Ambiente.prova.voceDeiPIN != Ambiente.locale.voceDeiPIN)
        // Gli iPad già in uso ritrovano i loro dati dove li hanno lasciati.
        #expect(Ambiente.locale.cartella.lastPathComponent == "EasyManager")
        #expect(Ambiente.locale.voceDeiPIN == "pin")
    }
}
