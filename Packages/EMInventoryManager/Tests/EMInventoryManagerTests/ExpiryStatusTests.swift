import Testing
import EMDesignSystem
@testable import EMInventoryManager

struct ExpiryStatusTests {
    /// Lo stesso semaforo dell'attesa in cucina: era una coincidenza fra due file
    /// `+Color`, adesso è la stessa tavolozza per costruzione.
    @Test func expiryUsesTheSameTrafficLightAsTheKitchen() {
        #expect(ExpiryLevel.ok.status.role == .quiete)
        #expect(ExpiryLevel.vicina.status.role == .attesa)
        #expect(ExpiryLevel.scaduta.status.role == .urgenza)
    }

    @Test func symbolsAreDistinct() {
        let simboli = ExpiryLevel.allCases.map(\.status.symbol)
        #expect(Set(simboli).count == ExpiryLevel.allCases.count)
    }
}
