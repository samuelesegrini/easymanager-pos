public import EMLoyalty
import Foundation
public import Observation
public import EMHardwareKit
public import EMMoney

/// Il modello dei clienti loyalty: elenco col saldo, ricerca per tessera
/// (fotocamera o codice digitato), creazione, riscatto.
///
/// I punti non si accreditano da qui: maturano sul database a ogni incasso col
/// cliente agganciato. Questo modello legge e riscatta, non regala punti.
@MainActor
@Observable
public final class LoyaltyModel {
    public private(set) var customers: [CustomerPoints] = []
    /// I clienti che hanno conti lasciati in sospeso. Vuoto è la condizione
    /// normale: chi non deve niente non compare.
    public private(set) var openBalances: [CustomerOpenBalance] = []
    /// L'ultimo cliente trovato con la tessera; `nil` se il codice non è censito.
    public private(set) var scanned: CustomerPoints?
    /// Le regole punti configurate (per l'anteprima dello sconto).
    public private(set) var settings: LoyaltySettings = .standard
    public private(set) var isLoading = false
    public private(set) var lastError: String?
    /// `true` quando l'ultimo codice cercato non corrisponde a nessuna tessera.
    public private(set) var cardNotFound = false

    private let data: any LoyaltyData
    private let scanner: (any ScanDevice)?

    public init(data: any LoyaltyData, scanner: (any ScanDevice)? = nil) {
        self.data = data
        self.scanner = scanner
    }

    /// `true` se c'è una fotocamera (o un lettore) da cui scansionare.
    public var canScan: Bool { scanner != nil }

    /// Carica clienti e regole.
    public func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let overview = try await data.overview()
            customers = overview.customers
            settings = overview.settings
            openBalances = overview.openBalances
            lastError = nil
        } catch { lastError = String(describing: error) }
    }

    /// Cerca la tessera; aggiorna ``scanned`` e ``cardNotFound``.
    public func lookup(card code: String) async {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            scanned = try await data.byCard(trimmed)
            cardNotFound = (scanned == nil)
        } catch {
            lastError = String(describing: error)
            scanned = nil
        }
    }

    /// Legge **un** codice dallo scanner e lo cerca. Senza scanner non fa nulla:
    /// la vista offre l'inserimento a mano.
    public func scanCard() async {
        guard let scanner else { return }
        for await code in scanner.scan() {
            await lookup(card: code)
            break                   // uno solo: la tessera è una, non un flusso
        }
    }

    /// Crea un cliente e lo rende quello corrente.
    public func create(name: String, contact: String?, cardCode: String?) async {
        do {
            let id = try await data.createCustomer(name: name, contact: contact, cardCode: cardCode)
            await load()
            scanned = customers.first { $0.id == id }
            cardNotFound = false
        } catch { lastError = String(describing: error) }
    }

    /// Riscatta punti dal cliente corrente; ritorna lo sconto maturato.
    /// - Returns: Lo sconto in `Money`, o `nil` se il riscatto non è andato.
    public func redeem(points: Int) async -> Money? {
        guard let customer = scanned else { return nil }
        do {
            let cents = try await data.redeem(customerID: customer.id, points: points)
            scanned = try await data.byID(customer.id)
            await load()
            return Money(cents: cents)
        } catch {
            lastError = String(describing: error)
            return nil
        }
    }

    /// I dati di un cliente come testo JSON, da consegnargli.
    /// - Returns: `nil` se non è riuscito; la ragione è in ``lastError``.
    public func export(_ customer: CustomerPoints) async -> String? {
        do {
            let text = try await data.exportCustomer(id: customer.id)
            lastError = nil
            return text
        } catch {
            lastError = Self.readable(error)
            return nil
        }
    }

    /// Cancella i dati personali di un cliente. Non si torna indietro.
    /// - Returns: `false` se non è riuscito; la ragione è in ``lastError``.
    public func erase(_ customer: CustomerPoints) async -> Bool {
        do {
            try await data.eraseCustomer(id: customer.id)
        } catch {
            lastError = Self.readable(error)
            return false
        }
        if scanned?.id == customer.id { clearScanned() }
        // Via subito anche se la rilettura qui sotto non riesce.
        customers.removeAll { $0.id == customer.id }
        await load()
        return true
    }

    /// Quello che il locale ricorda di un cliente.
    /// - Returns: `nil` se non si legge; la ragione è in ``lastError``.
    public func profile(of customer: CustomerPoints) async -> CustomerProfile? {
        do {
            return try await data.profile(customerID: customer.id)
        } catch {
            lastError = Self.readable(error)
            return nil
        }
    }

    /// Scrive nota, etichette e allergie di un cliente.
    /// - Parameters:
    ///   - customer: Il cliente a cui appartiene la scheda.
    ///   - note: Quello che la sala deve sapere; vuota, si cancella.
    ///   - tags: Le etichette, nell'ordine in cui si leggono.
    ///   - allergies: Le allergie; vuote, si cancellano con il loro consenso.
    ///   - consent: Il cliente ha appena detto che le sue allergie si possono
    ///     segnare. Serve solo quando il testo è nuovo.
    /// - Returns: La scheda riletta, o `nil` se non è riuscito; la ragione è in
    ///   ``lastError``.
    public func saveProfile(
        of customer: CustomerPoints, note: String, tags: [String], allergies: String, consent: Bool
    ) async -> CustomerProfile? {
        do {
            try await data.saveProfile(
                customerID: customer.id, note: note, tags: tags, allergies: allergies, consent: consent)
            lastError = nil
        } catch {
            lastError = Self.readable(error)
            return nil
        }
        return await profile(of: customer)
    }

    /// Dimentica l'errore dell'operazione precedente.
    public func clearError() { lastError = nil }

    /// Perché i dati non si sono potuti consegnare o cancellare, detto a chi
    /// deve sapere che cosa chiudere prima.
    static func readable(_ error: LoyaltyDataFailure) -> String {
        switch error {
        case .backend("EMDEB"):
            String(localized: "Ha ancora un conto da saldare: va chiuso prima di cancellare i suoi dati.", bundle: .module)
        case .backend("EMPRE"):
            String(localized: "Ha una prenotazione in arrivo: va disdetta o servita prima di cancellare i suoi dati.", bundle: .module)
        case .backend("EMCON"):
            String(localized: "Per segnare le allergie serve il consenso del cliente.", bundle: .module)
        case .rejected("forbidden"):
            String(localized: "Serve il titolare: entra con il suo PIN e riprova.", bundle: .module)
        case .rejected("23503"):
            String(localized: "Questo cliente non c'è più: qualcuno lo ha già cancellato.", bundle: .module)
        case .mutationMayHaveCommitted:
            String(localized: "Esito incerto: ricarica l'elenco e controlla prima di riprovare.", bundle: .module)
        case .unavailable:
            String(localized: "Server non raggiungibile.", bundle: .module)
        case .unauthenticated:
            String(localized: "Sessione scaduta: accedi di nuovo.", bundle: .module)
        case .cancelled, .notFound, .rejected, .invalidResponse, .backend:
            String(localized: "Operazione non riuscita.", bundle: .module)
        }
    }

    /// Dimentica il cliente corrente.
    public func clearScanned() {
        scanned = nil
        cardNotFound = false
    }
}
