import EMHardwareKit
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// La rete vera verso una RT Custom.
enum CustomHTTP {
    static let send: CustomFiscalDevice.Transport = { request in
        #if canImport(Darwin)
        let (data, response) = try await URLSession.shared.data(for: request, delegate: SelfSignedTrust())
        #else
        let (data, response) = try await URLSession.shared.data(for: request)
        #endif
        guard let text = String(data: data, encoding: .utf8) else {
            throw HardwareIssue.malformedResponse("risposta non testuale")
        }
        return .init(statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0, body: text)
    }
}

#if canImport(Darwin)
/// Alcune RT rispondono solo cifrate, con un certificato fatto da loro.
///
/// Lo si accetta: nessuna autorità può certificare `192.168.1.90`, e
/// l'alternativa che la RT offre è parlare in chiaro. Vale solo per le richieste
/// di questo driver.
private final class SelfSignedTrust: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            return (.performDefaultHandling, nil)
        }
        return (.useCredential, URLCredential(trust: trust))
    }
}
#endif
