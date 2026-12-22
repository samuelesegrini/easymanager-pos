internal import EMMoney
public import EMLoyalty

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
        await readTerminalChoices()
        do {
            try await readSessionState()
            lastFailure = nil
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
            // La verità sui pagamenti in sospeso è dello store: un'altra
            // postazione può averli verificati, o averne lasciato uno. Senza uno
            // store che li ricordi resta quello che sa questo modello.
            if let attempts {
                let aperto = try await attempts.openTerminalAttempt(orderId: orderId)
                if aperto == nil { terminalFinding = nil }
                pendingTerminalPayment = aperto
            }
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

        // La fase segue lo stato appena letto, invece di essere ricalcolata a
        // mano da ogni operazione riuscita. Era la cosa che otto chiamanti
        // dovevano ricordarsi di fare — e `recordTip` non la faceva, quindi una
        // mancia dopo un errore lasciava la cassa in `.failed` per sempre.
        //
        // Un'emissione in corso ha la sua fase transitoria, e quella comanda:
        // la RT sta stampando, e non è lo stato del conto a dirlo.
        if fiscalEmissionInProgress == nil {
            clearTransientPhase()
        }
    }
}

public extension CheckoutModel {

    /// Aggancia (o stacca, con `nil`) il cliente loyalty al conto.
    ///
    /// Non prende il lock del denaro: agganciare un nominativo non tocca il
    /// residuo, e farlo aspettare dietro un incasso in corso non protegge nulla.
    func attachCustomer(_ customer: CustomerPoints?) async {
        let result = await perform(
            .attachCustomer,
            intent: .attachCustomer,
            exclusive: false,
            rereadsSession: false
        ) {
            self.customer = customer
        }
        if case .success = result { publish(.customerAttached(customer)) }
    }

    /// Cerca la tessera e la aggancia al conto; `false` se non è censita.
    ///
    /// Prende il lock: la lettura della tessera è un'attesa di rete, e in quella
    /// finestra il cliente agganciato è quello che un riscatto punti userebbe.
    /// Era l'unica operazione che non lo faceva, e non per una ragione.
    @discardableResult
    func attachCard(_ code: String) async -> Bool {
        var found: CustomerPoints?
        let result = await perform(
            .attachCard,
            intent: .attachCustomer,
            rereadsSession: false,
            fallback: CheckoutFailure.loyalty
        ) {
            found = try await loyalty.byCard(code)
            if let found { customer = found }
        }
        switch result {
        case .success:
            guard let found else {
                publish(.cardNotFound)
                return false
            }
            publish(.customerAttached(found))
            return true
        case .failure:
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
