import Foundation
import Testing
import EMCore
import EMCoreDomain
@testable import EasyManager

/// L'app è un consumatore di EMCore come i pacchetti: traduce al confine, e la
/// traduzione va provata come la loro.
@Suite("Superfici di amministrazione")
struct AdminDataTests {
    /// Ogni caso di ``EMCoreError`` ha una risposta esplicita. Il test è una
    /// tabella perché è quello che impedisce a un `default` di tornare: un caso
    /// nuovo di EMCore deve rompere qui, non sparire in una stringa.
    @Test("Ogni fallimento di EMCore ha una traduzione dichiarata", arguments: [
        (EMCoreError.unauthenticated, AdminDataFailure.unauthenticated),
        (.forbidden, .rejected("forbidden")),
        (.configuration(.missingPublicKey), .unavailable("configuration")),
        (.cancelled(.notSent), .cancelled),
        (.cancelled(.mayHaveCommitted), .mutationMayHaveCommitted("cancelled")),
        (.validation(ValidationFailure(diagnosticCode: "nome")), .rejected("nome")),
        (.conflict(ConflictFailure(diagnosticCode: "duplicato")), .rejected("duplicato")),
        (.notFound(ResourceReference(kind: "piatto")), .notFound("piatto")),
        (.invalidResponse(ResponseFailure(diagnosticCode: "json")), .invalidResponse("json")),
        (.backend(BackendFailure(operation: "op", diagnosticCode: "500")), .backend("500")),
        (.connectivity(ConnectivityFailure(disposition: .notSent, diagnosticCode: "dns")),
         .unavailable("dns")),
        (.connectivity(ConnectivityFailure(disposition: .mayHaveCommitted, diagnosticCode: "t")),
         .mutationMayHaveCommitted("t")),
    ])
    func everyCoreFailureHasADeclaredTranslation(
        core: EMCoreError, expected: AdminDataFailure
    ) {
        #expect(AdminDataFailure(core) == expected)
    }

    /// L'incertezza è l'unica cosa che l'operatore non può dedurre da solo: se
    /// si perdesse qui, riprovare potrebbe fare il danno due volte.
    @Test("Solo l'esito incerto si dichiara tale")
    func onlyUncertainOutcomesReportMayHaveCommitted() {
        #expect(AdminDataFailure.mutationMayHaveCommitted(nil).mutationDisposition
                == .mayHaveCommitted)
        #expect(AdminDataFailure.unavailable("x").mutationDisposition == .notSent)
        #expect(AdminDataFailure.cancelled.mutationDisposition == .notSent)
    }

    @Test("Ogni fallimento sa dirsi all'operatore")
    func everyFailureExplainsItself() {
        let all: [AdminDataFailure] = [
            .cancelled, .mutationMayHaveCommitted(nil), .unavailable(nil), .unauthenticated,
            .notFound("piatto"), .rejected("codice"), .invalidResponse("json"), .backend(nil),
        ]
        for failure in all { #expect(!failure.displayMessage.isEmpty) }
    }

    // MARK: - Adapter su EMCore

    @Test("Gli adapter EMCore traducono invece di lasciar passare l'errore")
    func emCoreAdaptersTranslate() async {
        let client = EMCoreClient.unavailable
        let expected = AdminDataFailure.unavailable("unavailable")

        await expect(expected) { try await EMCoreMenuAdminData(menu: client.menu).catalog() }
        await expect(expected) {
            try await EMCoreFloorAdminData(tables: client.tables, menu: client.menu).layout()
        }
        await expect(expected) { try await EMCoreHardwareAdminData(devices: client.devices).all() }
        await expect(expected) { try await EMCoreWorkforceAdminData(workforce: client.workforce).all() }
        await expect(expected) { try await EMCoreRegisterData(orders: client.orders, loyalty: client.loyalty).todayRevenueCents() }
        await expect(expected) { try await EMCoreRecipeData(inventory: client.inventory).sheet(menuItemID: UUID()) }
        await expect(expected) {
            try await EMCoreIntegrationLogData(integrations: client.integrations).recent(limit: 10)
        }
        await expect(expected) {
            try await EMCoreIntegrationLogData(integrations: client.integrations).itemsToMap()
        }
        await expect(expected) {
            try await EMCoreReservationCapacityData(reservations: client.reservations).capacity()
        }
        await expect(expected) {
            try await EMCoreFiscalDocumentData(ledger: client.checkout)
                .documents(from: .distantPast, to: .distantFuture)
        }
    }

    // MARK: - Sostituibilità

    /// La ragione per cui la seam esiste: le stesse schermate girano su dati
    /// deterministici, senza configurazione e senza rete.
    @Test("Le dipendenze di preview rispondono con dati, non con un errore")
    func previewDependenciesAnswerWithData() async throws {
        let data = AppData.preview

        let catalog = try await data.menuAdmin.catalog()
        #expect(!catalog.items.isEmpty)
        #expect(!catalog.categories.isEmpty)

        let layout = try await data.floor.layout()
        #expect(!layout.rooms.isEmpty)

        #expect(!(try await data.staff.all()).isEmpty)
        #expect(!(try await data.hardware.all()).isEmpty)
        #expect(try await data.register.todayRevenueCents() > 0)
    }

    @Test("Le stesse schermate si possono guidare anche sul fallimento")
    func previewDependenciesCanBeDrivenFailing() async {
        let data = AppData.preview(failing: .unauthenticated)
        do {
            _ = try await data.menuAdmin.catalog()
            Issue.record("la lettura doveva fallire")
        } catch {
            #expect(error == .unauthenticated)
        }
    }

    private func expect(
        _ expected: AdminDataFailure,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ operation: () async throws -> Void
    ) async {
        do {
            try await operation()
            Issue.record("l'operazione doveva fallire", sourceLocation: sourceLocation)
        } catch let failure as AdminDataFailure {
            #expect(failure == expected, sourceLocation: sourceLocation)
        } catch {
            Issue.record("errore non tradotto: \(error)", sourceLocation: sourceLocation)
        }
    }
}
