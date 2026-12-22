internal import EMCoreDomain
import Foundation
import Supabase

/// L'accesso agli incassi: legge i pagamenti di un ordine e ne registra di nuovi.
///
/// La registrazione passa dall'RPC `record_payment`, che chiude l'ordine (libera
/// il tavolo) quando la somma dei pagamenti raggiunge il totale: la verità del
/// "è pagato?" vive nel database, non nel client.
struct SupabaseCheckoutLedger: CheckoutLedgerBackend {
    let client: SupabaseClient
    init(client: SupabaseClient) { self.client = client }

    /// I pagamenti registrati su un ordine, dal più vecchio.
    /// - Parameter orderId: L'ordine di cui leggere gli incassi.
    /// - Returns: I ``Payment`` dell'ordine, ordinati per creazione.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    func payments(orderId: UUID) async throws(EMCoreError) -> [Payment] {
        try await SupabaseFailureTranslation.read(client: client, operation: "checkout.payments") {
            try await client.query("payments").select()
                .eq("order_id", value: orderId)
                .order("created_at").execute().value
        }
    }

    /// Registra un pagamento; ritorna l'id creato. L'ordine si chiude da sé quando
    /// la somma dei pagamenti copre il totale.
    /// - Throws: Un errore di rete o dell'RPC (ordine non aperto, ruolo non autorizzato).
    @discardableResult
    func recordPayment(orderId: UUID, method: PaymentMethodDB, amountCents: Int,
                              posReference: String?, fiscalDocument: String?,
                              staffId: UUID?, customerId: UUID?) async throws(EMCoreError) -> UUID {
        try await SupabaseFailureTranslation.call(
            operation: "checkout.recordPayment",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("record_payment", params: RPCParams.postgres([
                "order_id": orderId,
                "method": method,
                "amount_cents": amountCents,
                "pos_reference": posReference,
                "fiscal_document": fiscalDocument,
                "staff_id": staffId,
                "customer_id": customerId,
            ])).execute().value
        }
    }

    /// Timbra il numero di documento fiscale sull'ultimo pagamento dell'ordine,
    /// dopo che la RT lo ha assegnato.
    /// - Throws: Un errore di rete o dell'RPC.
    func stampFiscalDocument(orderId: UUID, document: String) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "checkout.stampFiscalDocument",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("stamp_fiscal_document", params: RPCParams.postgres([
                "order_id": orderId,
                "document": document,
            ])).execute()
        }
    }

    /// Lascia il conto in sospeso in capo a un cliente: l'ordine si chiude, il
    /// tavolo si libera, il debito resta.
    ///
    /// Il documento fiscale con l'importo **non riscosso** va battuto *prima* di
    /// chiamarla: la vendita si registra il giorno del pasto, e l'incasso di
    /// giorni dopo non è una seconda vendita.
    /// - Parameters:
    ///   - orderId: Il conto da lasciare in sospeso.
    ///   - customerId: Il cliente a cui intestarlo.
    /// - Throws: Un errore di rete o dell'RPC (`42501` da una postazione che non
    ///   incassa, `23503` se il cliente non esiste, `23514` se il conto è già
    ///   saldato o non è aperto).
    func suspendOrder(orderId: UUID, customerId: UUID) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "checkout.suspendOrder",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("suspend_order", params: RPCParams.postgres([
                "order_id": orderId,
                "customer_id": customerId,
            ])).execute()
        }
    }

    /// Applica uno sconto manuale all'intero conto.
    ///
    /// Lo sconto abbatte il dovuto **anche per il server**: è `record_payment` a
    /// decidere quando il conto è coperto, e se lo sconto vivesse solo in cassa
    /// l'ordine non si chiuderebbe mai e il tavolo resterebbe occupato.
    ///
    /// Si applica solo a conto aperto: su un conto già battuto cambierebbe
    /// l'imponibile di un documento fiscale già uscito dalla RT, e quello si
    /// corregge con un reso, non con un `update`.
    /// - Parameters:
    ///   - orderId: Il conto da scontare.
    ///   - discountCents: Lo sconto in centesimi; `0` lo rimuove.
    ///   - staffId: Chi lo applica, timbrato sull'ordine.
    ///   - reason: La motivazione, se data.
    /// - Throws: Un errore di rete o dell'RPC (`42501` senza ruolo di cassa,
    ///   `23514` se il conto non è aperto, se lo sconto supera il totale o se
    ///   scenderebbe sotto quanto già incassato).
    func applyDiscount(
        orderId: UUID,
        discountCents: Int,
        staffId: UUID?,
        reason: String?
    ) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "checkout.applyDiscount",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("apply_order_discount", params: RPCParams.postgres([
                "order_id": orderId,
                "discount_cents": discountCents,
                "staff_id": staffId,
                "reason": reason,
            ])).execute()
        }
    }

    /// Registra una mancia sul conto e ne materializza subito la distribuzione.
    ///
    /// La mancia **non** è un incasso dell'ordine: non entra fra i `payments`, non
    /// compare sul documento commerciale e non genera IVA. Non è il prezzo di
    /// niente — è una liberalità verso il personale — ed è per questo che vive in
    /// un campo suo e in `tip_allocations`.
    ///
    /// È però reddito di chi la riceve, e va quindi attribuita a una persona: la
    /// distribuzione (al cameriere del conto o divisa fra il personale attivo)
    /// segue `tip_settings` e viene **congelata al momento dell'incasso**, così
    /// cambiare la regola domani non riscrive le buste paga di ieri.
    /// - Parameters:
    ///   - orderId: Il conto su cui è stata lasciata.
    ///   - amountCents: L'importo della mancia, in centesimi.
    ///   - staffId: Chi sta incassando; riceve la mancia se l'ordine non ha un
    ///     cameriere e la regola è «al cameriere».
    /// - Throws: Un errore di rete o dell'RPC (`42501` senza ruolo di cassa,
    ///   `23514` per importo non valido o nessun destinatario).
    func recordTip(orderId: UUID, amountCents: Int, staffId: UUID?) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "checkout.recordTip",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("record_tip", params: RPCParams.postgres([
                "order_id": orderId,
                "amount_cents": amountCents,
                "staff_id": staffId,
            ])).execute()
        }
    }

    /// Registra nel registro fiscale un documento appena emesso dalla RT.
    ///
    /// Distinto da ``stampFiscalDocument(orderId:document:)``, che lega il numero
    /// all'incasso: qui si conserva **il documento** — cosa era, quanto valeva,
    /// se è stato trasmesso e la risposta grezza del dispositivo.
    /// - Returns: L'identificativo del documento creato.
    /// - Throws: Un errore di rete o dell'RPC (`42501` da una postazione che non
    ///   è cassa o admin, `23514` per un reso senza documento originale).
    @discardableResult
    func recordFiscalDocument(
        kind: FiscalDocumentKind, orderId: UUID?, parentDocumentId: UUID?,
        docNumber: String?, totalCents: Int, transmissionStatus: TransmissionStatus,
        transmissionDetail: String?, rawResponse: String?, staffId: UUID?,
        vatBreakdown: [VATAmount]?, refundMethod: RefundMethod?,
        refundedItems: [RefundedItem]?
    ) async throws(EMCoreError) -> UUID {
        try await SupabaseFailureTranslation.call(
            operation: "checkout.recordFiscalDocument",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("record_fiscal_document", params: RPCParams.postgres([
                "kind": kind,
                "order_id": orderId,
                "parent_document_id": parentDocumentId,
                "doc_number": docNumber,
                "total_cents": totalCents,
                "transmission_status": transmissionStatus,
                "transmission_detail": transmissionDetail,
                "raw_response": rawResponse,
                "staff_id": staffId,
                "vat_breakdown": vatBreakdown,
                "refund_method": refundMethod,
                "refunded_items": refundedItems,
            ])).execute().value
        }
    }

    /// I documenti emessi per un ordine, dal più recente.
    ///
    /// Serve al saldo di un sospeso, che deve richiamare gli estremi del
    /// documento con cui l'operazione era stata registrata.
    /// - Parameter orderId: L'ordine di cui cercare i documenti.
    /// - Throws: Un errore di rete o di decodifica.
    func fiscalDocuments(orderId: UUID) async throws(EMCoreError) -> [FiscalDocument] {
        try await SupabaseFailureTranslation.read(client: client, operation: "checkout.fiscalDocuments") {
            try await client.query("fiscal_documents").select()
                .eq("order_id", value: orderId)
                .order("created_at", ascending: false).execute().value
        }
    }

    /// I documenti emessi in un intervallo di giornate fiscali, dal più recente.
    /// - Parameters:
    ///   - from: La prima giornata da includere.
    ///   - to: L'ultima giornata da includere.
    /// - Throws: Un errore di rete o di decodifica.
    func fiscalDocuments(from: Date, to: Date) async throws(EMCoreError) -> [FiscalDocument] {
        try await SupabaseFailureTranslation.read(client: client, operation: "checkout.fiscalDocumentsRange") {
            try await client.query("fiscal_documents").select()
                .gte("doc_date", value: FiscalDocument.day(from))
                .lte("doc_date", value: FiscalDocument.day(to))
                .order("created_at", ascending: false).execute().value
        }
    }

    /// Chiama `record_fiscal_closing` (`00053`).
    func recordFiscalClosing(
        id: UUID, secondsAgo: Int, fromPanel: Bool
    ) async throws(EMCoreError) -> Int {
        try await SupabaseFailureTranslation.call(
            operation: "checkout.recordFiscalClosing",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("record_fiscal_closing", params: RPCParams.postgres([
                "id": id,
                "seconds_ago": secondsAgo,
                "from_panel": fromPanel,
            ])).execute().value
        }
    }

    func latestFiscalClosings(limit: Int) async throws(EMCoreError) -> [FiscalClosing] {
        try await SupabaseFailureTranslation.read(client: client, operation: "checkout.latestFiscalClosings") {
            try await client.query("fiscal_closings").select()
                .order("closed_at", ascending: false).limit(limit).execute().value
        }
    }

    /// Scrive l'esito dell'invio su una chiusura e sui suoi documenti.
    ///
    /// La trasmissione dei corrispettivi è per chiusura, non per scontrino: la
    /// RT dice com'è andato l'ultimo invio, e quell'esito vale per i documenti
    /// che la chiusura ha portato via.
    /// - Returns: Quanti documenti sono stati timbrati.
    /// - Throws: Un errore di rete o dell'RPC.
    func setTransmissionStatus(closingId: UUID, status: TransmissionStatus,
                               detail: String?, raw: String?) async throws(EMCoreError) -> Int {
        try await SupabaseFailureTranslation.call(
            operation: "checkout.setTransmissionStatus",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("set_transmission_status", params: RPCParams.postgres([
                "closing_id": closingId,
                "status": status,
                "detail": detail,
                "raw": raw,
            ])).execute().value
        }
    }

    /// Il tentativo ancora aperto su un conto: ce n'è al più uno, lo garantisce
    /// un indice.
    func openPosAttempt(orderId: UUID) async throws(EMCoreError) -> PosAttempt? {
        try await SupabaseFailureTranslation.read(client: client, operation: "checkout.openPosAttempt") {
            let rows: [PosAttempt] = try await client.query("pos_attempts").select()
                .eq("order_id", value: orderId)
                .in("status", values: PosAttemptStatus.allCases.filter(\.isOpen).map(\.rawValue))
                .limit(1).execute().value
            return rows.first
        }
    }

    /// Chiama `begin_pos_attempt` (`00041`).
    func beginPosAttempt(
        id: UUID, orderId: UUID, amountCents: Int, terminal: String, staffId: UUID?
    ) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "checkout.beginPosAttempt",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("begin_pos_attempt", params: RPCParams.postgres([
                "id": id,
                "order_id": orderId,
                "amount_cents": amountCents,
                "terminal": terminal,
                "staff_id": staffId,
            ])).execute()
        }
    }

    /// Chiama `close_pos_attempt` (`00041`).
    func closePosAttempt(
        id: UUID, status: PosAttemptStatus, reference: String?, detail: String?,
        staffId: UUID?, customerId: UUID?
    ) async throws(EMCoreError) -> UUID? {
        try await SupabaseFailureTranslation.call(
            operation: "checkout.closePosAttempt",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("close_pos_attempt", params: RPCParams.postgres([
                "id": id,
                "status": status,
                "reference": reference,
                "detail": detail,
                "staff_id": staffId,
                "customer_id": customerId,
            ])).execute().value
        }
    }

    /// Le vendite in emergenza senza `regularized_at`.
    func documentsToRegularize() async throws(EMCoreError) -> [FiscalDocument] {
        try await SupabaseFailureTranslation.read(client: client, operation: "checkout.toRegularize") {
            try await client.query("fiscal_documents").select()
                .eq("kind", value: FiscalDocumentKind.emergenza.rawValue)
                .is("regularized_at", value: nil)
                .order("created_at").execute().value
        }
    }

    /// Chiama `regularize_fiscal_document` (`00043`).
    func regularize(documentId: UUID, reference: String) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "checkout.regularize",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("regularize_fiscal_document", params: RPCParams.postgres([
                "id": documentId,
                "reference": reference,
            ])).execute()
        }
    }

    /// Chiama `unfiscalized_orders` (`00043`).
    func unfiscalizedOrders(from: Date, to: Date) async throws(EMCoreError) -> [UnfiscalizedOrder] {
        try await SupabaseFailureTranslation.read(client: client, operation: "checkout.unfiscalizedOrders") {
            try await client.rpc("unfiscalized_orders", params: RPCParams.postgres([
                "dal": FiscalDocument.day(from),
                "al": FiscalDocument.day(to),
            ])).execute().value
        }
    }
}

extension CheckoutLedger {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseCheckoutLedger(client: client))
    }
}
