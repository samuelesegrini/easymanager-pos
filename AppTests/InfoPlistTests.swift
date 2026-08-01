// AppTests/InfoPlistTests.swift
import Testing
import Foundation
@testable import EasyManager

@Suite("Info.plist")
struct InfoPlistTests {
    @Test("ATS consente la rete locale, altrimenti le stampanti LAN non rispondono")
    func allowsLocalNetworking() {
        let ats = Bundle.main.object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Any]
        #expect(ats?["NSAllowsLocalNetworking"] as? Bool == true)
    }

    @Test("La descrizione d'uso della rete locale c'è e non è vuota")
    func hasLocalNetworkUsageDescription() {
        let text = Bundle.main.object(forInfoDictionaryKey: "NSLocalNetworkUsageDescription") as? String
        #expect(text?.isEmpty == false)
    }

    @Test("Bonjour dichiara i servizi di stampa, altrimenti la discovery non vede nulla")
    func declaresBonjourServices() {
        let services = Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") as? [String]
        #expect(services?.contains("_printer._tcp") == true)
        #expect(services?.contains("_ipp._tcp") == true)
    }
}
