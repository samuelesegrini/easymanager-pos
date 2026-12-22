internal import EMCoreDomain
internal import Foundation
internal import Supabase

/// La prima nota, sulle tabelle e sulle funzioni della migrazione `00044`.
struct SupabaseCashRegister: CashRegisterBackend {
    let client: SupabaseClient

    init(client: SupabaseClient) { self.client = client }

    func openSession() async throws(EMCoreError) -> CashSession? {
        try await SupabaseFailureTranslation.read(client: client, operation: "cashRegister.openSession") {
            let rows: [CashSession] = try await client.query("cash_sessions").select()
                .is("closed_at", value: nil)
                .limit(1).execute().value
            return rows.first
        }
    }

    func recentSessions(limit: Int) async throws(EMCoreError) -> [CashSession] {
        try await SupabaseFailureTranslation.read(client: client, operation: "cashRegister.sessions") {
            try await client.query("cash_sessions").select()
                .order("opened_at", ascending: false)
                .limit(limit).execute().value
        }
    }

    func movements(sessionId: UUID) async throws(EMCoreError) -> [CashMovement] {
        try await SupabaseFailureTranslation.read(client: client, operation: "cashRegister.movements") {
            try await client.query("cash_movements").select()
                .eq("session_id", value: sessionId)
                .order("created_at", ascending: false).execute().value
        }
    }

    func totals() async throws(EMCoreError) -> CashSessionTotals? {
        try await SupabaseFailureTranslation.read(client: client, operation: "cashRegister.totals") {
            try await client.rpc("cash_session_totals").execute().value
        }
    }

    func open(floatCents: Int) async throws(EMCoreError) -> UUID {
        try await SupabaseFailureTranslation.call(
            operation: "cashRegister.open",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("open_cash_session", params: RPCParams.postgres([
                "float_cents": floatCents,
            ])).execute().value
        }
    }

    func recordMovement(
        kind: CashMovement.Kind, amountCents: Int, reason: String
    ) async throws(EMCoreError) -> UUID {
        try await SupabaseFailureTranslation.call(
            operation: "cashRegister.recordMovement",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("record_cash_movement", params: RPCParams.postgres([
                "kind": kind,
                "amount_cents": amountCents,
                "reason": reason,
            ])).execute().value
        }
    }

    func close(sessionId: UUID, count: CashCount) async throws(EMCoreError) -> CashSessionTotals {
        try await SupabaseFailureTranslation.call(
            operation: "cashRegister.close",
            disposition: .mayHaveCommitted
        ) {
            try await client.rpc("close_cash_session", params: RPCParams.postgres([
                "id": sessionId,
                "counted_cash_cents": count.cashCents,
                "counted_pos_cents": count.posCents,
                "counted_fiscal_cents": count.fiscalCents,
                "z_number": count.zNumber,
                "note": count.note,
            ])).execute().value
        }
    }

    func logDrawerOpening(reason: String?) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "cashRegister.logDrawerOpening",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("log_drawer_opening", params: RPCParams.postgres([
                "reason": reason,
            ])).execute()
        }
    }
}

extension CashRegister {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseCashRegister(client: client))
    }
}
