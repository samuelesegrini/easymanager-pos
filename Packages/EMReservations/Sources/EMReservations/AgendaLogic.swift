public import Foundation

/// Gli slot orari in cui si divide la giornata dell'agenda.
/// - Parameters:
///   - from: L'inizio del servizio.
///   - to: La fine (esclusa).
///   - step: L'ampiezza di uno slot; mezz'ora di default.
/// - Returns: Gli istanti d'inizio di ogni slot; vuoto se la finestra non è valida.
public func slots(from: Date, to: Date, step: TimeInterval = 1800) -> [Date] {
    guard to > from, step > 0 else { return [] }
    var out: [Date] = []
    var t = from
    while t < to {
        out.append(t)
        t = t.addingTimeInterval(step)
    }
    return out
}

/// L'ora piena da cui far partire l'agenda: quella in cui cade la prima prenotazione.
///
/// Sempre indietro, mai avanti: con la prima alle 19:30 si parte dalle 19:00,
/// altrimenti quella prenotazione resterebbe fuori da ogni fascia.
package func agendaStart(for first: Date, calendar: Calendar = .current) -> Date {
    calendar.dateInterval(of: .hour, for: first)?.start ?? first
}

/// Distribuisce le prenotazioni nello slot in cui cadono, ordinate per orario.
///
/// Uno slot senza prenotazioni resta nell'elenco, vuoto: l'agenda deve mostrare
/// anche i buchi, altrimenti non si vede dove c'è ancora posto.
public func group(_ reservations: [Reservation], into slots: [Date],
                  step: TimeInterval = 1800) -> [(slot: Date, items: [Reservation])] {
    slots.map { slot in
        let end = slot.addingTimeInterval(step)
        let items = reservations
            .filter { $0.startsAt >= slot && $0.startsAt < end }
            .sorted { $0.startsAt < $1.startsAt }
        return (slot, items)
    }
}

/// Due finestre si accavallano?
///
/// Il contatto (fine di una == inizio dell'altra) **non** è sovrapposizione,
/// esattamente come l'operatore `&&` sui range del vincolo di database.
public func overlaps(_ a: Reservation, _ b: Reservation) -> Bool {
    a.startsAt < b.endsAt && b.startsAt < a.endsAt
}

/// La prima prenotazione in conflitto con quella data, se c'è.
///
/// Riproduce la condizione del vincolo `reservations_no_overlap`: stesso tavolo,
/// finestre incrociate, e solo fra prenotazioni che occupano ancora lo slot (un
/// `no_show` o una disdetta non contano). Serve a **segnalare** il conflitto nell'editor prima di
/// provare: la difesa vera resta il database, che rifiuta comunque.
public func conflict(for candidate: Reservation, among others: [Reservation]) -> Reservation? {
    guard let table = candidate.tableId, candidate.status.occupiesSlot else { return nil }
    return others.first { other in
        other.id != candidate.id
            && other.tableId == table
            && other.status.occupiesSlot
            && overlaps(candidate, other)
    }
}
