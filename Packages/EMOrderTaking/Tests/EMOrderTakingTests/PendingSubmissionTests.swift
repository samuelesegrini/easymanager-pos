import Foundation
import Testing
import EMHardwareKit
import EMMoney
@testable import EMOrderTaking
@testable import EMOrderTakingUI

/// Un invio fallito non dice se il server ha salvato: queste prove coprono i
/// modi in cui l'app potrebbe perdere quell'informazione e far uscire la
/// stessa comanda due volte.

@MainActor
private func recordingService(
    failFirst: Bool,
    recorder: SubmissionRecorder,
    attempts: SubmissionAttemptCounter,
    printFailure: (any Error)? = nil
) -> OrderSubmissionService {
    OrderSubmissionService(dependencies: .init(
        submit: { submissionID, tableID, _, _, lines in
            let attempt = await attempts.next()
            await recorder.appendSubmission(submissionID, lineCount: lines.count)
            await recorder.append("table:\(tableID)")
            if failFirst, attempt == 1 { throw SubmissionStubError.database }
            return lines.map { line in
                authoritativeLine(
                    orderID: UUID(), itemName: "srv",
                    unitPriceCents: 100, department: "bar",
                    quantity: line.quantity
                )
            }
        },
        print: { _, _ in
            if let printFailure { throw printFailure }
        }
    ))
}

@MainActor @Test
func clearingTheDraftKeepsTheSubmissionIdentityOfAFailedSend() async throws {
    let draft = OrderDraft()
    let tableId = UUID()
    draft.add(item("Caffè", 150, "bar"))
    let recorder = SubmissionRecorder()
    let service = recordingService(failFirst: true, recorder: recorder,
                                   attempts: SubmissionAttemptCounter())

    await #expect(throws: SubmissionStubError.database) {
        _ = try await service.send(draft: draft, tableId: tableId, tableName: "5",
                                   covers: 2, waiterId: nil, waiterName: "Mario",
                                   time: "12:00")
    }

    // La sala tocca un tavolo sulla mappa: SalaHomeView svuota la bozza.
    draft.clear()
    #expect(draft.isEmpty)
    #expect(draft.pendingSubmissionQuantity(for: tableId) == 1,
            "l'invio in sospeso deve sopravvivere allo svuotamento")
    #expect(draft.hasSomethingToSend(for: tableId),
            "il tasto invia deve restare attivo, altrimenti il sospeso è irrecuperabile")

    _ = try await service.send(draft: draft, tableId: tableId, tableName: "5",
                               covers: 2, waiterId: nil, waiterName: "Mario",
                               time: "12:00")

    let ids = await recorder.snapshot().submissionIDs
    #expect(ids.count == 2)
    #expect(ids[0] == ids[1], "reinvio con identità nuova = comanda doppia")
    #expect(draft.pendingSubmissionQuantity(for: tableId) == 0)
}

@MainActor @Test
func aPendingSendIsResentUnchangedAndTheDraftSaysSo() async throws {
    let draft = OrderDraft()
    let tableId = UUID()
    draft.add(item("Caffè", 150, "bar"), quantity: 2)
    let recorder = SubmissionRecorder()
    let service = recordingService(failFirst: true, recorder: recorder,
                                   attempts: SubmissionAttemptCounter())

    await #expect(throws: SubmissionStubError.database) {
        _ = try await service.send(draft: draft, tableId: tableId, tableName: "5",
                                   covers: 2, waiterId: nil, waiterName: "Mario",
                                   time: "12:00")
    }

    // Il cameriere cambia idea e riscrive la bozza.
    for line in draft.items { draft.remove(line.id) }
    draft.add(item("Pizza", 900, "pizzeria"))

    // La UI deve dichiarare che parte il sospeso, non quello che si vede.
    #expect(draft.pendingSubmissionQuantity(for: tableId) == 2)
    #expect(OrderTakingViewState.pendingSubmissionNotice(2).contains("2 righe già partite"))

    _ = try await service.send(draft: draft, tableId: tableId, tableName: "5",
                               covers: 2, waiterId: nil, waiterName: "Mario",
                               time: "12:00")

    let snapshot = await recorder.snapshot()
    #expect(snapshot.submissionIDs[0] == snapshot.submissionIDs[1])
    #expect(snapshot.events.filter { $0.hasPrefix("submit:") } == ["submit:1", "submit:1"])
    // La pizza non è partita: resta in bozza da inviare.
    #expect(draft.items.map(\.name) == ["Pizza"])
}

@MainActor @Test
func pendingSendsAreKeptPerTableSoAnotherTableIsNotBlocked() async throws {
    let draft = OrderDraft()
    let tableFive = UUID()
    let tableSeven = UUID()
    draft.add(item("Caffè", 150, "bar"))
    let recorder = SubmissionRecorder()
    let attempts = SubmissionAttemptCounter()
    let service = recordingService(failFirst: true, recorder: recorder,
                                   attempts: attempts)

    await #expect(throws: SubmissionStubError.database) {
        _ = try await service.send(draft: draft, tableId: tableFive, tableName: "5",
                                   covers: 2, waiterId: nil, waiterName: "Mario",
                                   time: "12:00")
    }

    draft.clear()
    draft.add(item("Pizza", 900, "pizzeria"))
    _ = try await service.send(draft: draft, tableId: tableSeven, tableName: "7",
                               covers: 2, waiterId: nil, waiterName: "Mario",
                               time: "12:05")

    let ids = await recorder.snapshot().submissionIDs
    #expect(ids[0] != ids[1], "il tavolo 7 non deve riusare la submission del 5")
    #expect(draft.pendingSubmissionQuantity(for: tableFive) == 1,
            "il sospeso del tavolo 5 resta in attesa")
    #expect(draft.pendingSubmissionQuantity(for: tableSeven) == 0)
}

@MainActor @Test
func failedTicketsCanBeReprintedWithoutResubmitting() async throws {
    let draft = OrderDraft()
    draft.add(item("Caffè", 150, "bar"))
    let recorder = SubmissionRecorder()
    let service = recordingService(
        failFirst: false, recorder: recorder,
        attempts: SubmissionAttemptCounter(),
        printFailure: HardwareIssue.paperOut
    )

    let outcome = try await service.send(draft: draft, tableId: UUID(), tableName: "5",
                                         covers: 2, waiterId: nil, waiterName: "Mario",
                                         time: "12:00")
    let failure = try #require(outcome.printFailures.first)
    #expect(failure.diagnosticCode == "order-print-failed")
    #expect(failure.diagnosticDetail == "paperOut")
    #expect(failure.job.title == "TAVOLO 5", "la comanda va conservata per ristamparla")

    // Carta sostituita: la stampante ora funziona.
    let working = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in [] },
        print: { department, _ in await recorder.append("reprint:\(department)") }
    ))
    let stillFailing = await working.reprint(outcome.printFailures)

    #expect(stillFailing.isEmpty)
    let events = await recorder.snapshot().events
    #expect(events.contains("reprint:bar"))
    #expect(events.filter { $0.hasPrefix("submit:") }.count == 1,
            "la ristampa non deve reinviare la comanda al server")
}

@MainActor @Test func addReportsWhenALineIsRejectedInsteadOfDoingNothing() {
    let draft = OrderDraft()
    let free = item("Coperto", 200, "bar")
    let discount = MenuItem.Variant(name: "Sconto", priceDeltaCents: -500)

    #expect(draft.add(free) == true)
    #expect(draft.add(free, variants: [discount]) == false,
            "prezzo finale negativo: va segnalato, non ignorato")
    #expect(draft.add(free, quantity: 0) == false)
    #expect(draft.items.count == 1)
}
