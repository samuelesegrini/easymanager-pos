import EMLoyalty
import EMLoyaltyTesting
@testable import EMLoyaltyUI
import Foundation
import Testing

/// La scheda del cliente: le allergie si scrivono solo con il suo consenso.
@MainActor
@Suite("Scheda del cliente")
struct CustomerProfileTests {
    private let giulia = CustomerPoints(customerId: UUID(), name: "Giulia", punti: 12)

    @Test("Un testo nuovo sulle allergie aspetta il consenso")
    func newAllergiesNeedConsent() {
        var draft = ProfileDraft(CustomerProfile(customerId: giulia.id))
        #expect(!draft.canSave)
        draft.allergies = "noci"
        #expect(draft.needsConsent && !draft.canSave)
        draft.consent = true
        #expect(draft.canSave)
    }

    @Test("Cambiare solo la nota non lo richiede, cancellare nemmeno")
    func consentIsNotAskedTwice() {
        let saved = CustomerProfile(customerId: giulia.id, allergies: "noci", allergiesConsentAt: Date())
        var draft = ProfileDraft(saved)
        draft.note = "vicino alla finestra"
        #expect(!draft.needsConsent && draft.canSave)
        draft.allergies = ""
        #expect(!draft.needsConsent && draft.canSave)
        draft.allergies = "noci e sesamo"
        #expect(draft.needsConsent && !draft.canSave)
    }

    @Test("Le etichette si ripuliscono da spazi e doppioni")
    func tagsAreCleaned() {
        var draft = ProfileDraft()
        draft.tagText = " abituale, VIP ,, Abituale"
        #expect(draft.tags == ["abituale", "VIP"])
    }

    @Test("Salvata, la scheda si rilegge; senza consenso si dice perché")
    func savingReadsBack() async {
        let store = InMemoryLoyaltyStore(customers: [giulia])
        let model = LoyaltyModel(data: await store.data)

        #expect(await model.saveProfile(
            of: giulia, note: "", tags: [], allergies: "noci", consent: false) == nil)
        // «consenso» in italiano, «consent» in inglese: la lingua è quella della macchina.
        #expect(model.lastError?.contains("consen") == true)

        let saved = await model.saveProfile(
            of: giulia, note: "finestra", tags: ["abituale"], allergies: "noci", consent: true)
        #expect(saved?.allergies == "noci" && saved?.allergiesConsentAt != nil)
        #expect(saved?.tags == ["abituale"])
        #expect(model.lastError == nil)
    }
}
