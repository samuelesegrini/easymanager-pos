import Foundation
import Supabase
@testable import EMCore

extension MenuItem {
    /// Un piatto di comodo per i test di logica pura.
    static func sample(
        soldOut: Bool = false,
        soldOutAt: Date? = nil,
        priceCents: Int = 1000,
        allergens: [Allergen] = []
    ) -> MenuItem {
        MenuItem(id: UUID(), categoryId: UUID(), name: "Piatto",
                 priceCents: priceCents, vatRate: 0.10, department: "cucina",
                 variants: [], allergens: allergens,
                 soldOut: soldOut, soldOutAt: soldOutAt, sort: 0)
    }
}

extension MenuItemDraft {
    /// Una bozza valida, da sporcare campo per campo nei test.
    static var sample: MenuItemDraft {
        MenuItemDraft(id: nil, categoryId: UUID(), name: "Piatto",
                      priceCents: 1000, vatRate: 0.10, department: "cucina",
                      variants: [], allergens: [], sort: 0)
    }
}

/// Entra come postazione admin sul Supabase locale. Credenziali del seed
/// (vedi ledger): i test d'integrazione girano solo con `EM_IT=1` e
/// `supabase start`.
func signInAdmin(_ client: SupabaseClient) async throws {
    try await client.auth.signIn(email: "admin@dev.local", password: "dev-password")
}
