import Foundation
import EMCoreDomain
@testable import EasyManager

/// Il registro dei documenti fiscali in memoria: ricorda le chiusure annotate e
/// gli esiti scritti, e può fallire le prime volte.
actor RegistroFinto: FiscalDocumentData {
    private(set) var annotate: [(id: UUID, fromPanel: Bool)] = []
    private(set) var esiti: [(closingID: UUID, status: TransmissionStatus, detail: String?)] = []
    private let chiusure: [FiscalClosing]
    private let quanti: Int
    private var guasti: Int

    init(chiusure: [FiscalClosing] = [], quanti: Int = 3, guasti: Int = 0) {
        self.chiusure = chiusure
        self.quanti = quanti
        self.guasti = guasti
    }

    func documents(from: Date, to: Date) async throws(AdminDataFailure) -> [FiscalDocument] { [] }

    func recordClosing(id: UUID, secondsAgo: Int, fromPanel: Bool) async throws(AdminDataFailure) -> Int {
        annotate.append((id, fromPanel))
        guard guasti == 0 else {
            guasti -= 1
            throw .unavailable(nil)
        }
        return quanti
    }

    func latestClosings(limit: Int) async throws(AdminDataFailure) -> [FiscalClosing] {
        Array(chiusure.prefix(limit))
    }

    func setTransmission(
        closingID: UUID, status: TransmissionStatus, detail: String?, raw: String?
    ) async throws(AdminDataFailure) -> Int {
        esiti.append((closingID, status, detail))
        return quanti
    }

    func record(
        kind: FiscalDocumentKind, orderID: UUID?, parentDocumentID: UUID?,
        docNumber: String?, totalCents: Int, transmissionStatus: TransmissionStatus,
        transmissionDetail: String?, rawResponse: String?, staffID: UUID?
    ) async throws(AdminDataFailure) -> UUID { UUID() }
}
