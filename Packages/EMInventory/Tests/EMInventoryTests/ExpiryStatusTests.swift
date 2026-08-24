import Testing
import EMDesignSystem
@testable import EMInventory
@testable import EMInventoryUI

struct ExpiryStatusTests {
    /// Lo stesso semaforo dell'attesa in cucina: era una coincidenza fra due file
    /// `+Color`, adesso è la stessa tavolozza per costruzione.
    @Test func expiryUsesTheSameTrafficLightAsTheKitchen() {
        #expect(ExpiryLevel.ok.status.role == .quiete)
        #expect(ExpiryLevel.vicina.status.role == .attesa)
        #expect(ExpiryLevel.scaduta.status.role == .urgenza)
    }

    // La distinzione dei simboli non si asserisce piu' qui: vale per tutti i
    // vocabolari insieme in AppTests/VocabolariDiStatoTests.
}
