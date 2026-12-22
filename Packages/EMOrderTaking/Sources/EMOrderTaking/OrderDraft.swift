public import Foundation
public import Observation
public import EMMoney

/// La bozza di comanda in sala: le righe scelte prima dell'invio.
///
/// Accumula i piatti scelti come ``DraftLine``, sommandone il totale in `Money`
/// (in `EMMoney`) con controlli di overflow a ogni passo: una quantità
/// assurda non manda in crash il conto, viene rifiutata. Righe identiche si
/// fondono in una sola con quantità maggiore.
///
/// Il pezzo delicato è l'invio: una submission parte con un'identità stabile e,
/// se la risposta del server si perde, quelle righe restano «in sospeso» per il
/// tavolo così il reinvio non crea un doppione. Vedi ``pendingSubmissionQuantity(for:)``
/// e ``hasSomethingToSend(for:)``.
@Observable
@MainActor
public final class OrderDraft {
    /// Le righe correnti della bozza, nell'ordine di inserimento.
    public private(set) var items: [DraftLine] = []
    private var draftTotal = Money.zero
    private var activeSubmissionID: UUID?

    /// Invii partiti e non ancora confermati, per tavolo. Sopravvivono a
    /// `clear()` e al cambio tavolo: se la risposta del server si perde non
    /// sappiamo se la comanda è stata salvata, e riusare la stessa identità è
    /// l'unica cosa che impedisce al server di crearne una seconda.
    /// ponytail: dizionario in memoria, sparisce col processo. Se servisse
    /// sopravvivere a un crash dell'app, viene persistita da ``OrderDelivery``.
    private var pendingBatches: [UUID: SubmissionBatch] = [:]

    /// Crea una bozza vuota.
    public init() {}

    /// Una riga della bozza: un piatto con la sua quantità, le varianti e il totale.
    ///
    /// La controparte «modificabile» di `OrderLine` (di `EMCore`): qui quantità e
    /// totale cambiano finché la comanda non parte; il prezzo unitario è già
    /// comprensivo delle varianti scelte.
    public struct DraftLine: Identifiable, Sendable, Equatable {
        public let id: UUID
        /// Il `MenuItem` ordinato.
        public let menuItemId: UUID
        /// Il nome del piatto.
        public let name: String
        /// Il prezzo unitario in centesimi, varianti incluse.
        public let unitPriceCents: Int
        /// Il reparto di produzione, che indirizza la comanda alla stampante.
        public let department: String
        /// Il numero di unità di questa riga.
        public fileprivate(set) var quantity: Int
        /// Il totale della riga (prezzo unitario per quantità).
        public fileprivate(set) var total: Money
        /// Le varianti scelte per la riga.
        public let variants: [OrderVariant]
        /// Una nota libera per la cucina, se presente.
        public let note: String?
        /// La portata di appartenenza.
        public let course: Int
        /// Il nome concordato per questa riga soltanto, se il cameriere l'ha
        /// riscritto; `nil` se vale quello di listino.
        public fileprivate(set) var nameOverride: String?
        /// Il prezzo concordato per questa riga soltanto, in centesimi; `nil` se
        /// vale il listino. Richiede il permesso `prezzo_libero`, che però
        /// verifica il server: qui non si controlla nulla.
        public fileprivate(set) var priceOverrideCents: Int?
        /// Le scelte fatte su un menù composto; vuoto per un piatto normale.
        public let choices: [ComboChoice]

        /// Il prezzo unitario che fa fede: il concordato se c'è, altrimenti il listino.
        public var effectiveUnitPriceCents: Int {
            priceOverrideCents ?? unitPriceCents
        }

        /// Il nome che fa fede: il concordato se c'è, altrimenti quello di listino.
        public var effectiveName: String {
            nameOverride ?? name
        }
    }

    struct SubmissionBatch: Sendable {
        let id: UUID
        let tableId: UUID
        let lines: [DraftLine]

        var newLines: [NewOrderLine] {
            lines.map {
                NewOrderLine(menuItemId: $0.menuItemId, quantity: $0.quantity,
                             variants: $0.variants, note: $0.note, course: $0.course,
                             nameOverride: $0.nameOverride,
                             priceOverrideCents: $0.priceOverrideCents,
                             choices: $0.choices)
            }
        }
    }

    /// Il totale corrente della bozza.
    public var total: Money {
        draftTotal
    }

    /// `true` se la bozza non ha righe.
    public var isEmpty: Bool {
        items.isEmpty
    }

    /// Aggiunge un piatto alla bozza, fondendolo con una riga identica se esiste.
    ///
    /// Applica gli scarti delle varianti al prezzo base e ricalcola i totali con
    /// controlli di overflow: se qualcosa non torna (quantità o prezzo non
    /// validi, overflow, una scelta obbligatoria mancante) la riga non entra e il metodo ritorna `false` — il
    /// chiamante deve dirlo, un tap che non fa niente sembra un tablet rotto.
    /// - Parameters:
    ///   - item: Il `MenuItem` da aggiungere.
    ///   - quantity: Il numero di unità; deve essere positivo. `1` di default.
    ///   - variants: Le varianti scelte; vuoto di default.
    ///   - note: Una nota per la cucina; `nil` di default.
    ///   - course: La portata; deve essere positiva. `1` di default.
    ///   - choices: Le scelte effettuate nei gruppi di un combo.
    ///   - deltaCents: Il supplemento totale delle scelte combo, in centesimi.
    /// - Returns: `true` se la riga è entrata in bozza, `false` se è stata rifiutata.
    @discardableResult
    public func add(_ item: MenuItem, quantity: Int = 1,
                    variants: [MenuItem.Variant] = [], note: String? = nil,
                    course: Int = 1, choices: [ComboChoice] = [],
                    deltaCents: Int = 0) -> Bool {
        guard quantity > 0, course > 0 else { return false }
        // Una tagliata senza cottura non deve nemmeno entrare in comanda.
        guard item.unsatisfiedVariantGroup(in: variants) == nil else { return false }

        let orderVariants = variants.map {
            OrderVariant(name: $0.name, priceDeltaCents: $0.priceDeltaCents)
        }
        let selected = orderVariants.sorted { lhs, rhs in
            lhs.name == rhs.name
                ? lhs.priceDeltaCents < rhs.priceDeltaCents
                : lhs.name < rhs.name
        }

        var finalPrice = item.priceCents
        for variant in selected {
            let (next, overflow) = finalPrice.addingReportingOverflow(variant.priceDeltaCents)
            guard !overflow else { return false }
            finalPrice = next
        }
        // Il supplemento delle scelte si somma come uno scarto di variante: il
        // server lo ricalcola da sé e rifiuta se non torna, qui serve solo perché
        // il totale a schermo sia quello vero.
        let (conCombo, comboOverflow) = finalPrice.addingReportingOverflow(deltaCents)
        guard !comboOverflow else { return false }
        finalPrice = conCombo
        guard finalPrice >= 0 else { return false }
        guard let lineTotal = Self.checkedLineTotal(
            unitPriceCents: finalPrice, quantity: quantity
        ) else { return false }

        let normalizedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let line = DraftLine(
            id: UUID(), menuItemId: item.id, name: item.name,
            unitPriceCents: finalPrice, department: item.department,
            quantity: quantity, total: lineTotal, variants: selected,
            note: normalizedNote?.isEmpty == true ? nil : normalizedNote,
            course: course, choices: choices
        )

        // Una riga con prezzo o nome concordato non si fonde con una a listino:
        // sono due cose diverse sul conto, e fonderle farebbe sparire l'accordo.
        if let index = items.firstIndex(where: {
            $0.menuItemId == line.menuItemId && $0.variants == line.variants
                && $0.note == line.note && $0.course == line.course
                && $0.priceOverrideCents == nil && $0.nameOverride == nil
                // Fondere due menù composti con scelte diverse darebbe alla
                // cucina un menù con due primi e all'altro nessuno.
                && $0.choices == line.choices
        }) {
            let (mergedQuantity, overflow) = items[index].quantity
                .addingReportingOverflow(quantity)
            guard !overflow,
                  let mergedTotal = Self.checkedLineTotal(
                      unitPriceCents: items[index].unitPriceCents,
                      quantity: mergedQuantity
                  ) else { return false }

            var prospectiveItems = items
            prospectiveItems[index].quantity = mergedQuantity
            prospectiveItems[index].total = mergedTotal
            guard let prospectiveTotal = Self.checkedAggregateTotal(for: prospectiveItems) else {
                return false
            }
            items = prospectiveItems
            draftTotal = prospectiveTotal
        } else {
            let prospectiveItems = items + [line]
            guard let prospectiveTotal = Self.checkedAggregateTotal(for: prospectiveItems) else {
                return false
            }
            items = prospectiveItems
            draftTotal = prospectiveTotal
        }
        return true
    }

    /// Rimuove una riga dalla bozza.
    /// - Parameter id: L'identificativo della ``DraftLine`` da togliere.
    public func remove(_ id: DraftLine.ID) {
        let prospectiveItems = items.filter { $0.id != id }
        guard let prospectiveTotal = Self.checkedAggregateTotal(for: prospectiveItems) else {
            return
        }
        items = prospectiveItems
        draftTotal = prospectiveTotal
    }

    /// Cambia la quantità di una riga, rimuovendola se la nuova quantità è nulla o negativa.
    /// - Parameters:
    ///   - id: L'identificativo della ``DraftLine`` da aggiornare.
    ///   - quantity: La nuova quantità; `0` o meno rimuove la riga.
    public func changeQuantity(_ id: DraftLine.ID, to quantity: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }

        if quantity <= 0 {
            var prospectiveItems = items
            prospectiveItems.remove(at: index)
            guard let prospectiveTotal = Self.checkedAggregateTotal(for: prospectiveItems) else {
                return
            }
            items = prospectiveItems
            draftTotal = prospectiveTotal
        } else {
            guard let lineTotal = Self.checkedLineTotal(
                unitPriceCents: items[index].effectiveUnitPriceCents, quantity: quantity
            ) else { return }
            var prospectiveItems = items
            prospectiveItems[index].quantity = quantity
            prospectiveItems[index].total = lineTotal
            guard let prospectiveTotal = Self.checkedAggregateTotal(for: prospectiveItems) else {
                return
            }
            items = prospectiveItems
            draftTotal = prospectiveTotal
        }
    }

    /// Concorda un prezzo diverso dal listino per una riga, o torna al listino con `nil`.
    ///
    /// Il permesso `prezzo_libero` lo verifica il server dentro `submit_order`:
    /// qui non si controlla, perché un controllo lato client sarebbe una
    /// cortesia, non una difesa. Se la persona non ce l'ha, l'invio torna
    /// indietro con un errore e la UI lo mostra.
    /// - Parameters:
    ///   - id: L'identificativo della ``DraftLine`` da correggere.
    ///   - cents: Il prezzo concordato in centesimi, mai negativo; `nil` per tornare a listino.
    public func setPriceOverride(_ id: DraftLine.ID, cents: Int?) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        if let cents, cents < 0 { return }

        var prospectiveItems = items
        prospectiveItems[index].priceOverrideCents = cents
        guard let lineTotal = Self.checkedLineTotal(
            unitPriceCents: prospectiveItems[index].effectiveUnitPriceCents,
            quantity: prospectiveItems[index].quantity
        ) else { return }
        prospectiveItems[index].total = lineTotal
        guard let prospectiveTotal = Self.checkedAggregateTotal(for: prospectiveItems) else {
            return
        }
        items = prospectiveItems
        draftTotal = prospectiveTotal
    }

    /// Riscrive il nome di una riga per questa comanda soltanto.
    ///
    /// Non tocca il denaro, quindi non richiede permessi: serve al piatto fuori
    /// menù e alla richiesta particolare, che la cucina deve leggere sulla
    /// comanda e non dentro una nota.
    /// - Parameters:
    ///   - id: L'identificativo della ``DraftLine`` da rinominare.
    ///   - name: Il nome concordato; vuoto o di soli spazi torna al listino.
    public func setNameOverride(_ id: DraftLine.ID, name: String?) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        items[index].nameOverride = trimmed?.isEmpty == false ? trimmed : nil
    }

    /// Svuota solo la bozza a schermo. Gli invii in sospeso restano: buttarli
    /// via qui significava perdere l'identità della submission e far creare al
    /// server una seconda comanda al tentativo successivo.
    public func clear() {
        items.removeAll()
        draftTotal = .zero
    }

    /// Le righe correnti nella forma da inviare al server.
    /// - Returns: Un `NewOrderLine` (di `EMCore`) per ogni riga della bozza.
    public func newLines() -> [NewOrderLine] {
        items.map {
            NewOrderLine(menuItemId: $0.menuItemId, quantity: $0.quantity,
                         variants: $0.variants, note: $0.note, course: $0.course,
                         nameOverride: $0.nameOverride,
                         priceOverrideCents: $0.priceOverrideCents)
        }
    }

    func beginSubmission(tableId: UUID) throws -> SubmissionBatch {
        guard activeSubmissionID == nil else {
            throw OrderSubmissionError.inProgress
        }
        // Un invio in sospeso per questo tavolo va rispedito identico: cambiarne
        // le righe creerebbe una comanda diversa da quella che il server
        // potrebbe già avere salvato.
        let batch = pendingBatches[tableId]
            ?? SubmissionBatch(id: UUID(), tableId: tableId, lines: items)
        activeSubmissionID = batch.id
        return batch
    }

    /// Butta via un invio che il server ha rifiutato in modo definitivo,
    /// lasciando intatta la bozza a schermo.
    ///
    /// Diverso da ``cancelSubmission(_:)``, che il batch lo tiene: quello serve
    /// alla rete che cade, dove rispedire la stessa submission è ciò che evita
    /// il doppione. Qui invece il server ha già detto di no e lo ridirà uguale:
    /// tenere il batch bloccherebbe il tavolo, perché ogni invio successivo
    /// rispedirebbe la comanda rifiutata invece della bozza corretta.
    ///
    /// Il server valida prima di scrivere, quindi in questo caso non ha salvato
    /// niente e non c'è nessun doppione da temere.
    func discardSubmission(_ batch: SubmissionBatch) {
        guard activeSubmissionID == batch.id else { return }
        pendingBatches[batch.tableId] = nil
        activeSubmissionID = nil
    }

    func cancelSubmission(_ batch: SubmissionBatch) {
        guard activeSubmissionID == batch.id else { return }
        pendingBatches[batch.tableId] = batch
        activeSubmissionID = nil
    }

    func completeSubmission(_ batch: SubmissionBatch) {
        guard activeSubmissionID == batch.id else { return }
        var remainingItems = items
        var remainingTotalCents = draftTotal.cents
        for submittedLine in batch.lines {
            guard let index = remainingItems.firstIndex(where: {
                $0.id == submittedLine.id
            }) else { continue }

            if remainingItems[index].quantity <= submittedLine.quantity {
                remainingTotalCents -= remainingItems[index].total.cents
                remainingItems.remove(at: index)
            } else {
                let remainingQuantity = remainingItems[index].quantity - submittedLine.quantity
                let submittedCents = submittedLine.total.cents
                remainingTotalCents -= submittedCents
                remainingItems[index].quantity = remainingQuantity
                remainingItems[index].total = Money(
                    cents: remainingItems[index].total.cents - submittedCents
                )
            }
        }
        items = remainingItems
        draftTotal = Money(cents: remainingTotalCents)
        pendingBatches[batch.tableId] = nil
        activeSubmissionID = nil
    }

    /// Coperti già partiti verso il server e non ancora confermati per questo
    /// tavolo. Se è > 0 il prossimo invio rispedisce *quelle* righe, non la
    /// bozza a schermo: la UI deve dirlo, altrimenti il cameriere vede una
    /// comanda e ne parte un'altra.
    public func pendingSubmissionQuantity(for tableId: UUID) -> Int {
        pendingBatches[tableId]?.lines.reduce(0) { $0 + $1.quantity } ?? 0
    }

    /// C'è qualcosa da inviare per questo tavolo: la bozza a schermo oppure un
    /// invio in sospeso rimasto da confermare.
    public func hasSomethingToSend(for tableId: UUID) -> Bool {
        !isEmpty || pendingSubmissionQuantity(for: tableId) > 0
    }

    private static func checkedLineTotal(unitPriceCents: Int, quantity: Int) -> Money? {
        let (cents, overflow) = unitPriceCents.multipliedReportingOverflow(by: quantity)
        guard !overflow else { return nil }
        return Money(cents: cents)
    }

    private static func checkedAggregateTotal(for lines: [DraftLine]) -> Money? {
        var cents = 0
        for line in lines {
            let (next, overflow) = cents.addingReportingOverflow(line.total.cents)
            guard !overflow else { return nil }
            cents = next
        }
        return Money(cents: cents)
    }
}
