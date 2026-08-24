import Foundation
import Testing
import EMIntegrationsKit
@testable import EMDeliverect

/// Un finto trasporto HTTP: intercetta la richiesta e risponde come deciso dal test.
/// Più adatto di un socket vero per questo caso — qui contano i codici di stato, non
/// la semantica TCP (che invece serviva al server finto di `EMEpsonEPOS`).
final class StubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var body = Data("{}".utf8)
    nonisolated(unsafe) static var failure: Error?
    nonisolated(unsafe) static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lastRequest = request
        if let failure = Self.failure {
            client?.urlProtocol(self, didFailWithError: failure); return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status,
                                       httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: config)
    }
    static func reset(status: Int = 200, failure: Error? = nil) {
        self.status = status; self.failure = failure
        self.body = Data("{}".utf8); self.lastRequest = nil
    }
}

@Suite(.serialized)
struct DeliverectSendTests {
    func driver() -> DeliverectProvider {
        DeliverectProvider(configuration: .init(apiBase: URL(string: "https://api.example")!,
                                                token: "finto"),
                           session: StubProtocol.session())
    }

    @Test func sendsTheStateWithAuthorizationAndReference() async throws {
        StubProtocol.reset(status: 200)
        try await driver().send(.ready, for: "GLOVO-8871")

        let request = try #require(StubProtocol.lastRequest)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString.contains("GLOVO-8871") == true)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer finto")
    }

    @Test func aRefusalFromThePortalSurfacesWithItsReason() async throws {
        StubProtocol.reset(status: 409)
        StubProtocol.body = Data("{\"error\":\"order already finalized\"}".utf8)
        await #expect(throws: IntegrationError.self) {
            try await driver().send(.accepted, for: "GLOVO-1")
        }
    }

    @Test func anUnreachablePortalIsNotSilent() async throws {
        StubProtocol.reset(failure: URLError(.cannotConnectToHost))
        await #expect(throws: IntegrationError.self) {
            try await driver().send(.accepted, for: "GLOVO-2")
        }
    }
}
