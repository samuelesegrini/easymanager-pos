import Foundation
import Observation
import EMCore
import EMHardwareKit
import EMMoney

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

    private let repo: LoyaltyRepository
    private let scanner: (any ScanDevice)?

    public init(client: SupabaseClient, scanner: (any ScanDevice)? = nil) {
        self.repo = LoyaltyRepository(client: client)
        self.scanner = scanner
    }

    /// `true` se c'è una fotocamera (o un lettore) da cui scansionare.
    public var canScan: Bool { scanner != nil }

    /// Carica clienti e regole.
    public func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            customers = try await repo.customers()
            settings = try await repo.settings()
            lastError = nil
        } catch { lastError = String(describing: error) }
        // I sospesi non fanno fallire l'anagrafica: contro un database non
        // ancora migrato la vista non esiste, e i clienti si devono vedere
        // comunque.
        openBalances = (try? await repo.openBalances()) ?? []
    }

    /// I conti che un cliente ha lasciato in sospeso, dal più vecchio.
    /// - Parameter customerId: Il cliente di cui leggere i sospesi.
    public func suspendedOrders(of customerId: UUID) async -> [Order] {
        (try? await repo.suspendedOrders(customerId: customerId)) ?? []
    }

    /// Cerca la tessera; aggiorna ``scanned`` e ``cardNotFound``.
    public func lookup(card code: String) async {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            scanned = try await repo.byCard(trimmed)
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
            let id = try await repo.createCustomer(name: name, contact: contact, cardCode: cardCode)
            await load()
            scanned = customers.first { $0.id == id }
            cardNotFound = false
        } catch { lastError = String(describing: error) }
    }

    /// Riscatta punti dal cliente corrente; ritorna lo sconto maturato.
    /// - Returns: Lo sconto in ``Money``, o `nil` se il riscatto non è andato.
    public func redeem(points: Int) async -> Money? {
        guard let customer = scanned else { return nil }
        do {
            let cents = try await repo.redeem(customerId: customer.id, points: points)
            scanned = try await repo.byId(customer.id)
            await load()
            return Money(cents: cents)
        } catch {
            lastError = String(describing: error)
            return nil
        }
    }

    /// Dimentica il cliente corrente.
    public func clearScanned() {
        scanned = nil
        cardNotFound = false
    }
}
