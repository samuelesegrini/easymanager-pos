internal import EMHardwareKit
internal import EMFiscalIT
internal import EMMoney
public import EMCore

public extension CheckoutModel {
    /// Carica ordine, righe, pagamenti e regole punti.
    ///
    /// L'ordine si legge **insieme** alle righe perché è lui a portare coperti e
    /// tariffa congelata: il dovuto che il server pretende in `record_payment`
    /// sono le righe più il coperto, e un conto costruito sulle sole righe
    /// resterebbe corto: la cassa crederebbe di essere a saldo, batterebbe uno
    /// scontrino senza coperto e l'ordine non si chiuderebbe, lasciando il tavolo
    /// occupato per sempre (indice `orders_one_open_per_table`).
    func load() async {
        publish(.operationStarted(.load))
        updatePhase(.loading)
        do {
            try await readSessionState()
            lastFailure = nil
            updatePhase(checkoutPhase(for: session, lastFiscalEmission: lastFiscalEmission))
            publish(.loadSucceeded(session))
        } catch {
            fail(.load, with: error)
        }
    }
}

extension CheckoutModel {
    /// Legge lo stato della sessione dai repository, senza toccare fase, errore
    /// corrente o log.
    ///
    /// È separata da ``CheckoutModel/load()`` perché dopo un'emissione fiscale
    /// riuscita serve rileggere lo stato **senza** che una lettura fallita si
    /// presenti come fallimento dell'operazione fiscale: il documento è già
    /// uscito dalla RT e nessuna rilettura lo annulla.
    func readSessionState() async throws(CheckoutFailure) {
        do {
            async let billData = orders.bill(orderID: orderId)
            async let documenti = checkout.fiscalDocuments(orderId: orderId)
            let letto = try await billData
            // Dall'ordine in blocco: coperti, tariffa e sconto arrivano dalla
            // stessa fonte e non possono disallinearsi fra loro.
            bill = Bill(lines: letto.lines, order: letto.order)
            tip = Money(cents: letto.order.tipCents)
            try bill.validate()
            payments = try await checkout.payments(orderId: orderId)
            fiscalDocuments = try await documenti
            loyaltySettings = (try? await loyalty.settings()) ?? .standard
            isSuspended = letto.order.settledCustomerId != nil && letto.order.status == .chiuso
            // Un sospeso è già intestato a qualcuno: si aggancia da sé, così il
            // saldo di giorni dopo matura i punti a chi ha mangiato. Senza,
            // riaprendo il conto da «Da saldare» il cliente si perderebbe e
            // l'incasso finirebbe senza nome.
            if let intestatario = letto.order.settledCustomerId, customer == nil {
                customer = try? await loyalty.byId(intestatario)
            }
        } catch let error as CheckoutInputError {
            throw .validation(error)
        } catch let error as CheckoutDataFailure {
            throw mapFailure(error, fallback: CheckoutFailure.repository)
        } catch {
            throw .repository(String(describing: error))
        }
    }
}

public extension CheckoutModel {

    /// Aggancia (o stacca, con `nil`) il cliente loyalty al conto.
    func attachCustomer(_ customer: CustomerPoints?) {
        publish(.operationStarted(.attachCustomer))
        if let failure = localCheckoutBlockedFailure() ?? pendingFiscalReconciliationFailure() {
            fail(.attachCustomer, with: failure)
            return
        }
        self.customer = customer
        publish(.customerAttached(customer))
        updatePhase(checkoutPhase(for: session, lastFiscalEmission: lastFiscalEmission))
    }

    /// Cerca la tessera e la aggancia al conto; `false` se non è censita.
    @discardableResult
    func attachCard(_ code: String) async -> Bool {
        publish(.operationStarted(.attachCard))
        if let failure = localCheckoutBlockedFailure() ?? pendingFiscalReconciliationFailure() {
            fail(.attachCard, with: failure)
            return false
        }
        do {
            guard let found = try await loyalty.byCard(code) else {
                publish(.cardNotFound)
                return false
            }
            customer = found
            lastFailure = nil
            publish(.customerAttached(found))
            updatePhase(checkoutPhase(for: session, lastFiscalEmission: lastFiscalEmission))
            return true
        } catch {
            fail(.attachCard, with: mapFailure(error, fallback: CheckoutFailure.loyalty))
            return false
        }
    }

    /// Quanti punti si possono riscattare adesso: mai più del saldo, mai più di
    /// quanto resta da pagare (uno sconto oltre il conto darebbe resto in regalo).
    ///
    /// La stessa regola vive in `EMLoyalty.maxRedeemable`, che è la versione
    /// canonica: qui è ripetuta in due righe perché i pacchetti feature non si
    /// importano fra loro (spec §4), e spostarla in `EMCore` per due righe
    /// sarebbe peggio del duplicato.
    var redeemablePoints: Int {
        guard let customer, loyaltySettings.pointValueCents > 0, outstanding > .zero else { return 0 }
        return min(customer.punti, outstanding.cents / loyaltySettings.pointValueCents)
    }
}
