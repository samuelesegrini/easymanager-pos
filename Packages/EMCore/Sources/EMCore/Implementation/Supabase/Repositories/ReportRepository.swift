internal import EMCoreDomain
internal import Foundation
internal import Supabase

/// I numeri del titolare, dalle due funzioni di report del database.
struct SupabaseReports: ReportsBackend {
    let client: SupabaseClient

    init(client: SupabaseClient) { self.client = client }

    /// Chiama `report_day` (migrazioni `00030` e `00035`).
    /// - Throws: `42501` da una postazione che non è cassa o admin.
    func day(_ day: Date?) async throws(EMCoreError) -> DayReport {
        try await SupabaseFailureTranslation.read(client: client, operation: "reports.day") {
            try await client.rpc("report_day", params: RPCParams.postgres([
                "giorno": day.map(Reports.dayString),
            ]))
                .execute().value
        }
    }

    /// Chiama `report_range` (migrazione `00035`).
    /// - Throws: `42501` da una postazione che non è cassa o admin, `22023`
    ///   per un periodo al contrario o oltre l'anno.
    func period(from: Date, through: Date) async throws(EMCoreError) -> [PeriodDay] {
        try await SupabaseFailureTranslation.read(client: client, operation: "reports.period") {
            try await client.rpc("report_range", params: RPCParams.postgres([
                "dal": Reports.dayString(from),
                "al": Reports.dayString(through),
            ]))
                .execute().value
        }
    }

    /// Chiama `vat_report` (migrazione `00043`).
    func vat(from: Date, through: Date) async throws(EMCoreError) -> [VATDay] {
        try await SupabaseFailureTranslation.read(client: client, operation: "reports.vat") {
            try await client.rpc("vat_report", params: RPCParams.postgres([
                "dal": Reports.dayString(from),
                "al": Reports.dayString(through),
            ]))
                .execute().value
        }
    }
}

extension Reports {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseReports(client: client))
    }
}
