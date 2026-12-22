public import Foundation

package protocol ReportsBackend: Sendable {
    func day(_ day: Date?) async throws(EMCoreError) -> DayReport
    func period(from: Date, through: Date) async throws(EMCoreError) -> [PeriodDay]
    func vat(from: Date, through: Date) async throws(EMCoreError) -> [VATDay]
}

/// I numeri del titolare: la giornata e il periodo.
///
/// Sola lettura, e solo per cassa e admin: il confine è nelle funzioni del
/// database (`report_day`, `report_range`), che rispondono `42501` a ogni
/// altra postazione.
public struct Reports: Sendable {
    private let backend: any ReportsBackend

    package init(backend: any ReportsBackend) {
        self.backend = backend
    }

    /// I numeri di una giornata fiscale.
    /// - Parameter day: La giornata; `nil` per quella in corso, decisa dal
    ///   database (`giornata_fiscale()`), non dall'orologio del dispositivo.
    public func day(_ day: Date? = nil) async throws(EMCoreError) -> DayReport {
        try await backend.day(day)
    }

    /// Una riga per ogni giornata con attività fra due date, estremi compresi.
    ///
    /// Il database rifiuta (`22023`) un periodo al contrario o più lungo di un
    /// anno.
    public func period(from: Date, through: Date) async throws(EMCoreError) -> [PeriodDay] {
        try await backend.period(from: from, through: through)
    }

    /// I corrispettivi per giornata e aliquota, resi compresi (`vat_report`).
    public func vat(from: Date, through: Date) async throws(EMCoreError) -> [VATDay] {
        try await backend.vat(from: from, through: through)
    }

    /// La forma della giornata che il database si aspetta (`"2026-08-05"`).
    public static func dayString(_ date: Date) -> String { PostgresDay<RomeDay>.stringa(date) }
}
