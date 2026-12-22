import EMCoreDomain
import Testing

@Suite("Versione dell'app")
struct AppVersionTests {
    @Test("Si confrontano i numeri, non il testo")
    func ordering() throws {
        let nine = try #require(AppVersion("0.9.0")), ten = try #require(AppVersion("0.10.0"))
        #expect(nine < ten)
        #expect(try #require(AppVersion("0.9.12")) < ten)
        #expect(try #require(AppVersion("1.0.0")) > ten)
        #expect(AppVersion("0.7") == AppVersion("0.7.0"))
        #expect(ten.description == "0.10.0")
    }

    @Test("Ciò che non è una versione non lo diventa", arguments: [
        "", "1", "0.7.", "0.7.0.1", "0.7-beta", "v0.7.0", "0.-7.0", "+0.7.0", "$(MARKETING_VERSION)",
    ])
    func unreadable(_ text: String) {
        #expect(AppVersion(text) == nil)
    }
}
