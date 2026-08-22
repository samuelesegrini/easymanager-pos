import Testing
import Foundation
import EMCore
import EMHardwareKit
import EMMoney
@testable import EMOrderTaking

/// Un rifiuto che si ripeterà identico non deve lasciare la comanda in sospeso.
///
/// La coda in sospeso esiste per la rete che cade: là il reinvio ha senso e
/// riusare la stessa submission evita il doppione. Ma un `42501` non cambia
/// idea: parcheggiare quel batch significa che il tavolo rispedisce per sempre
/// la stessa comanda rifiutata, ignorando la bozza a schermo, e non riesce più
/// a inviare nemmeno una riga nuova.
@Suite("Rifiuto definitivo del server")
@MainActor
struct RifiutoDefinitivoTests {
    private func piatto() -> MenuItem {
        MenuItem(id: UUID(), categoryId: UUID(), name: "Tagliata",
                 priceCents: 1000, vatRate: 10, department: "cucina",
                 variants: [], allergens: [], soldOut: false, soldOutAt: nil, sort: 0)
    }

    @Test("Un permesso mancante è definitivo, la rete che cade no")
    func classifiesRejections() {
        #expect(OrderSubmissionService.isDefinitiveRejection(
            PostgrestError(detail: nil, hint: nil, code: "42501",
                           message: "permesso mancante per il prezzo libero")))
        #expect(OrderSubmissionService.isDefinitiveRejection(
            PostgrestError(detail: nil, hint: nil, code: "22003",
                           message: "valore fuori intervallo")))
        #expect(OrderSubmissionService.isDefinitiveRejection(
            PostgrestError(detail: nil, hint: nil, code: "23514",
                           message: "vincolo violato")))
        // Un errore di rete non porta codice Postgres: si ritenta.
        #expect(!OrderSubmissionService.isDefinitiveRejection(URLError(.timedOut)))
        // Un errore del server che potrebbe passare al retry non è definitivo.
        #expect(!OrderSubmissionService.isDefinitiveRejection(
            PostgrestError(detail: nil, hint: nil, code: "40001",
                           message: "serialization failure")))
    }

    @Test("Dopo un rifiuto definitivo il tavolo può inviare di nuovo")
    func definitiveRejectionFreesTheTable() throws {
        let draft = OrderDraft()
        let tavolo = UUID()
        draft.add(piatto(), quantity: 1)

        let batch = try draft.beginSubmission(tableId: tavolo)
        draft.discardSubmission(batch)

        // Niente resta in sospeso: il prossimo invio parte dalla bozza corretta,
        // non da quella che il server ha già rifiutato.
        #expect(draft.pendingSubmissionQuantity(for: tavolo) == 0)
        // E la bozza a schermo è intatta: il cameriere corregge la riga e reinvia.
        #expect(draft.items.count == 1)
        let secondo = try draft.beginSubmission(tableId: tavolo)
        #expect(secondo.id != batch.id)
    }

    @Test("Dopo un errore ritentabile la comanda resta in sospeso, com'era")
    func retryableRejectionKeepsThePendingBatch() throws {
        let draft = OrderDraft()
        let tavolo = UUID()
        draft.add(piatto(), quantity: 2)

        let batch = try draft.beginSubmission(tableId: tavolo)
        draft.cancelSubmission(batch)

        #expect(draft.pendingSubmissionQuantity(for: tavolo) == 2)
        // Il reinvio riusa la stessa submission: è ciò che evita il doppione.
        let secondo = try draft.beginSubmission(tableId: tavolo)
        #expect(secondo.id == batch.id)
    }
}
