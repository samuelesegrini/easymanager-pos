import Foundation
import Observation
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMMoney

/// La prima nota: apertura con il fondo, versamenti e prelievi, quadratura.
///
/// Quanto dovrebbe esserci lo calcola il database, che vede gli incassi di tutte
/// le postazioni; qui si raccoglie quello che si è contato e si mostra la
/// differenza prima che diventi definitiva.
@Observable
@MainActor
final class PrimaNotaModel {
    private(set) var sessione: CashSession?
    private(set) var totali: CashSessionTotals?
    private(set) var movimenti: [CashMovement] = []
    /// Le sessioni già chiuse, dalla più recente.
    private(set) var chiuse: [CashSession] = []
    private(set) var persone: [UUID: String] = [:]
    private(set) var caricata = false
    private(set) var inCorso = false
    private(set) var haCassetto = false
    var avviso: EMNoticeState?

    private let data: any PrimaNotaData
    private let workforce: any WorkforceAdminData
    private let devices: any HardwareAdminData
    private let registro: (@MainActor ([DeviceConfiguration]) async -> HardwareHub)
    private var cassetto: (@Sendable () async throws -> Void)?

    init(
        data: any PrimaNotaData,
        workforce: any WorkforceAdminData,
        devices: any HardwareAdminData,
        registro: @escaping @MainActor ([DeviceConfiguration]) async -> HardwareHub
            = { await HardwareComposer.buildRegistry(from: $0) }
    ) {
        self.data = data
        self.workforce = workforce
        self.devices = devices
        self.registro = registro
    }

    /// L'importo digitato, in centesimi. Senza il tetto dei prezzi: un incasso
    /// di serata lo supera, e non è un errore di battitura.
    nonisolated static func cents(_ testo: String) -> Int? {
        Money(euroText: testo, maximum: nil)?.cents
    }

    func nome(_ persona: UUID?) -> String? { persona.flatMap { persone[$0] } }

    func carica() async {
        do {
            let aperta = try await data.sessione()
            // Tutto insieme o niente: totali di una sessione accanto ai
            // movimenti di un'altra direbbero un ammanco che non c'è.
            let nuoviTotali = aperta == nil ? nil : try await data.totali()
            let nuoviMovimenti: [CashMovement] = if let aperta {
                try await data.movimenti(sessionID: aperta.id)
            } else { [] }
            let recenti = try await data.recenti()
            sessione = aperta
            totali = nuoviTotali
            movimenti = nuoviMovimenti
            chiuse = recenti.filter { $0.closedAt != nil }
            caricata = true
        } catch {
            avviso = EMNoticeState(.errore, error.displayMessage)
        }
        if persone.isEmpty, let tutti = try? await workforce.all() {
            persone = Dictionary(tutti.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        }
        if cassetto == nil, let rows = try? await devices.active() {
            cassetto = await CheckoutHardware.from(await registro(rows)).cassetto
            haCassetto = cassetto != nil
        }
    }

    @discardableResult
    func apri(fondoCents: Int) async -> Bool {
        await esegui(String(localized: "Cassa aperta.")) { data throws(AdminDataFailure) in
            try await data.apri(fondoCents: fondoCents)
        }
    }

    @discardableResult
    func registra(_ tipo: CashMovement.Kind, cents: Int, motivo: String) async -> Bool {
        let motivo = motivo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cents > 0, !motivo.isEmpty else { return false }
        return await esegui(tipo == .versamento
            ? String(localized: "Versamento registrato.")
            : String(localized: "Prelievo registrato.")) { data throws(AdminDataFailure) in
            try await data.registra(tipo, cents: cents, motivo: motivo)
        }
    }

    @discardableResult
    func chiudi(_ conteggio: CashCount) async -> Bool {
        guard let sessione else { return false }
        return await esegui(String(localized: "Cassa chiusa e quadratura salvata.")) {
            data throws(AdminDataFailure) in
            try await data.chiudi(sessionID: sessione.id, conteggio: conteggio)
        }
    }

    func apriCassetto() async {
        guard let cassetto, !inCorso else { return }
        inCorso = true
        defer { inCorso = false }
        do {
            try await data.annotaCassetto(motivo: String(localized: "Dalla prima nota"))
            try await cassetto()
        } catch {
            avviso = EMNoticeState(.errore, error.messaggioPerOperatore)
        }
    }

    private func esegui(
        _ conferma: String,
        _ corpo: (any PrimaNotaData) async throws(AdminDataFailure) -> Void
    ) async -> Bool {
        guard !inCorso else { return false }
        inCorso = true
        defer { inCorso = false }
        do {
            try await corpo(data)
            await carica()
            avviso = EMNoticeState(.conferma, conferma)
            return true
        } catch {
            // Un altro iPad può aver aperto o chiuso la cassa nel frattempo.
            await carica()
            avviso = EMNoticeState(.errore, Self.messaggio(error))
            return false
        }
    }

    nonisolated static func messaggio(_ failure: AdminDataFailure) -> String {
        switch failure {
        case .backend("55006"):
            String(localized: "C'è un pagamento con carta da verificare: aprilo da Conti prima di chiudere la cassa.")
        case .rejected("23505"):
            String(localized: "La cassa è già aperta.")
        case .rejected("23514"):
            String(localized: "La cassa è già stata chiusa da un'altra postazione.")
        default:
            failure.displayMessage
        }
    }
}
