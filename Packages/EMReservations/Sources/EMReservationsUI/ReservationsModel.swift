public import EMReservations
public import Foundation
public import Observation

/// Il modello dell'agenda: le prenotazioni di un giorno, e le azioni su di esse.
///
/// Il salvataggio **prova e basta**: la sovrapposizione la rifiuta il database, e
/// l'errore che ne torna diventa un messaggio leggibile. Il controllo lato client
/// (`conflict(for:among:)`) serve solo a segnalare il problema in anticipo
/// nell'editor, mai a decidere se scrivere.
@MainActor
@Observable
public final class ReservationsModel {
    /// Il giorno mostrato in agenda.
    public var day: Date {
        didSet { Task { await load() } }
    }
    /// Le prenotazioni del giorno, in ordine di orario.
    public private(set) var reservations: [Reservation] = []
    /// I tavoli, per assegnare e per mostrare i nomi.
    public private(set) var tables: [ReservationTable] = []
    /// Quanto resta un gruppo, secondo il locale.
    public private(set) var stays: [ReservationStay] = []
    public private(set) var isLoading = false
    /// L'ultimo errore in forma leggibile (per esempio il tavolo già prenotato).
    public private(set) var lastError: String?

    private let data: any ReservationsData
    private let staffId: UUID?

    public init(data: any ReservationsData, staffID: UUID?, day: Date = Date()) {
        self.data = data
        self.staffId = staffID
        self.day = day
    }

    /// Carica prenotazioni e tavoli del giorno corrente.
    public func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await read()
            lastError = nil
        } catch {
            lastError = String(describing: error)
        }
        // Senza le durate l'agenda funziona lo stesso: si propongono due ore.
        if stays.isEmpty { stays = (try? await data.stays()) ?? [] }
    }

    /// Rilegge il giorno senza toccare quello che si sta leggendo a schermo: le
    /// prenotazioni arrivano anche da fuori, mentre l'agenda è aperta.
    public func refresh() async {
        try? await read()
    }

    private func read() async throws(ReservationsDataFailure) {
        let requested = day
        let agenda = try await data.agenda(day: requested)
        // Nel frattempo si è passati a un altro giorno: questa lettura è vecchia.
        guard requested == day else { return }
        reservations = agenda.reservations
        tables = agenda.tables
    }

    /// L'agenda divisa per fasce, coi buchi visibili.
    public func agenda(step: TimeInterval = 1800) -> [(slot: Date, items: [Reservation])] {
        guard let first = reservations.map(\.startsAt).min(),
              let last = reservations.map(\.startsAt).max() else { return [] }
        let from = agendaStart(for: first)
        let to = last.addingTimeInterval(step)
        return group(reservations, into: slots(from: from, to: to, step: step), step: step)
    }

    /// Il conflitto che il database rifiuterebbe, se c'è: per avvisare **prima** di provare.
    public func conflictPreview(for candidate: Reservation) -> Reservation? {
        conflict(for: candidate, among: reservations)
    }

    /// Salva (o aggiorna) una prenotazione e ricarica.
    /// - Returns: `true` se è andata; `false` se il database ha rifiutato
    ///   (il motivo finisce in ``lastError``).
    @discardableResult
    public func save(id: UUID?, customerName: String, phone: String?,
                     startsAt: Date, endsAt: Date, covers: Int,
                     tableId: UUID?, note: String?, customerId: UUID?) async -> Bool {
        do {
            _ = try await data.save(id: id, customerName: customerName, phone: phone,
                                    startsAt: startsAt, endsAt: endsAt, covers: covers,
                                    tableId: tableId, note: note, customerId: customerId)
            await load()
            return true
        } catch {
            lastError = Self.readable(error)
            return false
        }
    }

    /// Cambia lo stato di una prenotazione (confermata, no show…).
    public func setStatus(_ id: UUID, _ status: ReservationStatus) async {
        do {
            try await data.setStatus(id: id, status: status)
            await load()
        } catch { lastError = Self.readable(error) }
    }

    /// Fa accomodare: segna arrivata e apre il conto sul tavolo.
    /// - Returns: L'ordine aperto, se è riuscito.
    @discardableResult
    public func seat(_ id: UUID) async -> UUID? {
        do {
            let order = try await data.seat(id: id, waiterID: staffId)
            await load()
            return order
        } catch {
            lastError = Self.readable(error)
            return nil
        }
    }

    /// Traduce l'errore del database in una frase da sala. La violazione del
    /// vincolo di esclusione è il caso che l'operatore incontra davvero.
    static func readable(_ error: any Error) -> String {
        let text = String(describing: error)
        // `23P01` è la violazione del vincolo di esclusione: è il codice che
        // arriva davvero, perché il messaggio del database non attraversa il
        // confine dell'adattatore.
        if text.contains("reservations_no_overlap") || text.contains("exclusion")
            || text.contains("23P01") {
            return "Il tavolo è già prenotato in quell'orario."
        }
        // `EMCAP`: la capienza della sala, se il locale l'ha impostata.
        if text.contains("EMCAP") || text.contains("capienza") {
            return "In quell'orario la sala è già piena: la capienza non basta per questi coperti."
        }
        if text.contains("assegna un tavolo") {
            return "Assegna un tavolo prima di far accomodare."
        }
        return text
    }
}
