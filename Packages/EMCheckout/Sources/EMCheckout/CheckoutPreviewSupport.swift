#if PreviewSupport
internal import Foundation
public import SwiftUI
internal import EMDesignSystem
public import EMCore
public import EMMoney

/// Dati deterministici per mostrare la cassa in preview e nella documentazione.
public struct CheckoutPreviewFixture: Sendable, Equatable {
    public let title: String
    public let bill: Bill
    public let payments: [Payment]
    public let note: String?

    public init(title: String, bill: Bill, payments: [Payment] = [], note: String? = nil) {
        self.title = title
        self.bill = bill
        self.payments = payments
        self.note = note
    }

    /// Residuo calcolato dagli stessi helper usati dal modello reale.
    public var outstanding: Money {
        EMCheckout.outstanding(total: bill.total, payments: payments)
    }

    /// Conto aperto con coperto, righe cucina/bar e nessun pagamento registrato.
    public static let openTable = CheckoutPreviewFixture(
        title: "Tavolo 12",
        bill: Bill(
            lines: [
                orderLine("Margherita", cents: 800, quantity: 2, department: "pizzeria", id: stableUUID("000000000101")),
                orderLine("Acqua naturale", cents: 250, quantity: 1, department: "bar", vatRate: 22.00, id: stableUUID("000000000102")),
                orderLine("Tiramisù", cents: 600, quantity: 1, department: "cucina", id: stableUUID("000000000103")),
            ],
            covers: 2,
            coverChargeCents: 250,
            discountCents: 0
        ),
        note: "Conto dimostrativo senza Supabase, RT o POS reali."
    )

    /// Conto quasi saldato, utile per documentare stati intermedi.
    public static let partiallyPaid = CheckoutPreviewFixture(
        title: "Tavolo 7",
        bill: Bill(
            lines: [
                orderLine("Risotto", cents: 1200, quantity: 2, department: "cucina", id: stableUUID("000000000111")),
                orderLine("Calice vino", cents: 500, quantity: 2, department: "bar", vatRate: 22.00, id: stableUUID("000000000112")),
            ],
            covers: 2,
            coverChargeCents: 250,
            discountCents: 0
        ),
        payments: [
            payment(cents: 1500, method: .contanti, id: stableUUID("000000000201")),
            payment(cents: 800, method: .pos, id: stableUUID("000000000202")),
        ],
        note: "Esempio con pagamenti misti già registrati."
    )

    /// Conto saldato, usato per mostrare l'azione finale senza leggere Supabase.
    public static let settled = CheckoutPreviewFixture(
        title: "Tavolo 12",
        bill: openTable.bill,
        payments: [
            payment(cents: openTable.bill.total.cents, method: .contanti, id: stableUUID("000000000203")),
        ],
        note: "Esempio pronto per battere il documento fiscale."
    )

    private static func orderLine(
        _ name: String,
        cents: Int,
        quantity: Int,
        department: String,
        vatRate: Double = 10.00,
        id: UUID,
        orderId: UUID = stableUUID("000000000001")
    ) -> OrderLine {
        OrderLine(
            id: id,
            orderId: orderId,
            menuItemId: id,
            itemName: name,
            unitPriceCents: cents,
            department: department,
            vatRate: vatRate,
            quantity: quantity,
            variants: [],
            note: nil,
            course: 1,
            status: .inviata,
            createdAt: Date(timeIntervalSince1970: 1)
        )
    }

    private static func payment(cents: Int, method: PaymentMethodDB, id: UUID) -> Payment {
        Payment(
            id: id,
            orderId: stableUUID("000000000001"),
            method: method,
            amountCents: cents,
            posReference: method == .pos ? "POS-PREVIEW" : nil,
            fiscalDocument: nil,
            customerId: nil,
            staffId: nil,
            createdAt: Date(timeIntervalSince1970: 2)
        )
    }

    private static func stableUUID(_ suffix: String) -> UUID {
        // Stable IDs keep DocC screenshots and canvas reloads visually comparable.
        UUID(uuidString: "00000000-0000-0000-0000-\(suffix)") ?? UUID()
    }
}

private enum CheckoutPreviewStoreFailure: Error {
    case unavailable
}

/// A non-live dependency used only by the preview model initializer.
///
/// Preview state is installed directly from ``CheckoutPreviewFixture``. These
/// operations deliberately fail if a preview accidentally attempts live I/O.
struct CheckoutPreviewStore:
    CheckoutOrderDataStore,
    CheckoutPaymentDataStore,
    CheckoutLoyaltyDataStore
{
    func order(id: UUID) async throws -> Order { throw CheckoutPreviewStoreFailure.unavailable }
    func lines(orderId: UUID) async throws -> [OrderLine] { throw CheckoutPreviewStoreFailure.unavailable }
    func payments(orderId: UUID) async throws -> [Payment] { throw CheckoutPreviewStoreFailure.unavailable }
    func recordPayment(
        orderId: UUID,
        method: PaymentMethodDB,
        amountCents: Int,
        posReference: String?,
        fiscalDocument: String?,
        staffId: UUID?,
        customerId: UUID?
    ) async throws -> UUID { throw CheckoutPreviewStoreFailure.unavailable }
    func stampFiscalDocument(orderId: UUID, document: String) async throws {
        throw CheckoutPreviewStoreFailure.unavailable
    }
    func suspendOrder(orderId: UUID, customerId: UUID) async throws {
        throw CheckoutPreviewStoreFailure.unavailable
    }
    func recordFiscalDocument(
        kind: FiscalDocumentKind,
        orderId: UUID?,
        parentDocumentId: UUID?,
        docNumber: String?,
        totalCents: Int,
        transmissionStatus: TransmissionStatus,
        transmissionDetail: String?,
        rawResponse: String?,
        staffId: UUID?
    ) async throws -> UUID { throw CheckoutPreviewStoreFailure.unavailable }
    func fiscalDocuments(orderId: UUID) async throws -> [FiscalDocument] {
        throw CheckoutPreviewStoreFailure.unavailable
    }
    func byCard(_ code: String) async throws -> CustomerPoints? {
        throw CheckoutPreviewStoreFailure.unavailable
    }
    func byId(_ id: UUID) async throws -> CustomerPoints? {
        throw CheckoutPreviewStoreFailure.unavailable
    }
    func settings() async throws -> LoyaltySettings {
        throw CheckoutPreviewStoreFailure.unavailable
    }
    func redeemAsPayment(
        customerId: UUID,
        orderId: UUID,
        points: Int,
        staffId: UUID?
    ) async throws -> Int { throw CheckoutPreviewStoreFailure.unavailable }
}

/// Schermata dimostrativa della cassa, senza dipendenze da Supabase o hardware.
///
/// Usa gli stessi tipi di dominio della cassa reale, ma non registra pagamenti e
/// non batte documenti. Serve per preview, screenshot DocC e integrazioni UI.
public struct CheckoutPreviewView: View {
    private let fixture: CheckoutPreviewFixture

    public init(fixture: CheckoutPreviewFixture = .openTable) {
        self.fixture = fixture
    }

    public var body: some View {
        List {
            CheckoutBillSection(bill: fixture.bill)
            CheckoutPreviewPaymentsSection(payments: fixture.payments)
            CheckoutOutstandingSection(outstanding: fixture.outstanding)
            if let note = fixture.note {
                Section {
                    Text(note)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(String(localized: "Cassa", bundle: .module))
    }
}

private struct CheckoutPreviewPaymentsSection: View {
    let payments: [Payment]

    var body: some View {
        if !payments.isEmpty {
            ForEach(payments) { payment in
                HStack {
                    Text(payment.method.rawValue)
                    Spacer()
                    EMMoneyText(cents: payment.amountCents)
                }
            }
        }
    }
}

#if DEBUG
#Preview("Cassa - aperta") {
    NavigationStack {
        CheckoutPreviewView(fixture: .openTable)
    }
}

#Preview("Cassa - parziale") {
    NavigationStack {
        CheckoutPreviewView(fixture: .partiallyPaid)
    }
}

#Preview("Cassa - saldata") {
    NavigationStack {
        CheckoutPreviewView(fixture: .settled)
    }
}

#Preview("Errore fiscale") {
    List {
        CheckoutFailureSection(message: "Il documento fiscale non pareggia il totale del conto.")
    }
}
#endif
#endif
