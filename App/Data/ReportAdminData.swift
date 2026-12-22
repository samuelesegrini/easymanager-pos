import Foundation
import EMCore
import EMCoreDomain

/// I numeri del titolare, come superficie posseduta dall'app.
///
/// Non ha un pacchetto proprio: il report è una schermata dell'app, e i suoi
/// valori sono quelli di EMCore (`DayReport`, `PeriodDay`), come per la ricetta.
protocol ReportData: Sendable {
    /// La giornata; `nil` per quella in corso, decisa dal database.
    func day(_ day: Date?) async throws(AdminDataFailure) -> DayReport
    /// Una riga per giornata con attività, estremi compresi.
    func period(from: Date, through: Date) async throws(AdminDataFailure) -> [PeriodDay]
    /// Una riga per giornata e aliquota, estremi compresi.
    func vat(from: Date, through: Date) async throws(AdminDataFailure) -> [VATDay]
}

struct EMCoreReportData: ReportData {
    let reports: Reports

    func day(_ day: Date?) async throws(AdminDataFailure) -> DayReport {
        try await admin { try await reports.day(day) }
    }

    func period(from: Date, through: Date) async throws(AdminDataFailure) -> [PeriodDay] {
        try await admin { try await reports.period(from: from, through: through) }
    }

    func vat(from: Date, through: Date) async throws(AdminDataFailure) -> [VATDay] {
        try await admin { try await reports.vat(from: from, through: through) }
    }
}

#if DEBUG
/// Una serata credibile, per le preview e i test della schermata.
extension DayReport {
    static func preview(day: Date = Date()) -> DayReport {
        DayReport(
            day: day, soldCents: 284_350, collectedCents: 271_900, bills: 41, covers: 112,
            averageBillCents: 6_935, discountsCents: 4_200, tipsCents: 3_150,
            refundsCents: 1_850,
            previousWeek: DaySummary(day: day.addingTimeInterval(-7 * 86_400),
                                     soldCents: 251_000, collectedCents: 249_300,
                                     bills: 38, covers: 101),
            byMethod: [
                MethodTotal(method: .pos, totalCents: 168_400, movements: 27),
                MethodTotal(method: .contanti, totalCents: 89_250, movements: 12),
                MethodTotal(method: .buonoPasto, totalCents: 16_100, movements: 23),
            ],
            byHour: [
                HourSales(hour: 12, soldCents: 41_200, bills: 9),
                HourSales(hour: 13, soldCents: 58_900, bills: 11),
                HourSales(hour: 14, soldCents: 12_300, bills: 3),
                HourSales(hour: 20, soldCents: 61_700, bills: 7),
                HourSales(hour: 21, soldCents: 84_150, bills: 8),
                HourSales(hour: 22, soldCents: 26_100, bills: 3),
            ],
            topItems: [
                ItemSales(name: "Fiorentina", pieces: 9, soldCents: 49_500),
                ItemSales(name: "Margherita", pieces: 31, soldCents: 24_800),
                ItemSales(name: "Tagliere", pieces: 14, soldCents: 19_600),
                ItemSales(name: "Spritz", pieces: 22, soldCents: 15_400),
            ],
            waiters: [
                WaiterSales(name: "Mario", bills: 17, covers: 52, soldCents: 131_200),
                WaiterSales(name: "Anna", bills: 15, covers: 47, soldCents: 112_650),
                WaiterSales(name: nil, bills: 9, covers: 13, soldCents: 40_500),
            ],
            prepTimes: [
                PrepTime(department: "cucina", lines: 96, waitSeconds: 1_140,
                         prepSeconds: 780, maxWaitSeconds: 2_460),
                PrepTime(department: "pizzeria", lines: 58, waitSeconds: 720,
                         prepSeconds: nil, maxWaitSeconds: 1_380),
            ]
        )
    }
}

struct PreviewReportData: ReportData {
    var failure: AdminDataFailure?

    func day(_ day: Date?) async throws(AdminDataFailure) -> DayReport {
        if let failure { throw failure }
        return .preview(day: day ?? Date())
    }

    func period(from: Date, through: Date) async throws(AdminDataFailure) -> [PeriodDay] {
        if let failure { throw failure }
        let report = DayReport.preview(day: through)
        return [PeriodDay(day: through, soldCents: report.soldCents,
                          collectedCents: report.collectedCents, bills: report.bills,
                          covers: report.covers, refundsCents: report.refundsCents,
                          byMethod: report.byMethod)]
    }

    func vat(from: Date, through: Date) async throws(AdminDataFailure) -> [VATDay] {
        if let failure { throw failure }
        return [
            VATDay(day: through, rate: 10, salesCents: 240_000, refundsCents: 1_850,
                   netCents: 238_150, taxableCents: 216_500),
            VATDay(day: through, rate: 22, salesCents: 31_900, emergencyCents: 4_700,
                   toRegularizeCents: 4_700, netCents: 36_600, taxableCents: 30_000),
        ]
    }
}
#endif
