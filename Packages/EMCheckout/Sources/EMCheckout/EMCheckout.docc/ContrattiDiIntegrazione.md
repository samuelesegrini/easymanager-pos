# Contratti di integrazione

Le regole che tengono allineati cassa, database, loyalty, POS e registratore
telematico.

## Panoramica

`EMCheckout` sta nel punto più sensibile del gestionale: trasforma un ordine in
incassi e documenti. Per questo il pacchetto espone API piccole, ma difende alcuni
contratti in modo esplicito. Questa pagina è la checklist da leggere prima di
collegare una nuova schermata, un nuovo repository o un nuovo dispositivo.

> Important: Ogni integrazione deve preservare due invarianti: il conto caricato
> deve includere il coperto, e il documento inviato alla RT deve pareggiare
> pagamenti più non riscosso.

## Confini del pacchetto

``CheckoutModel`` coordina quattro dipendenze:

- ``CheckoutOrderDataStore``, per leggere il conto — ordine e righe — in una
  lettura sola.
- ``CheckoutPaymentDataStore``, per registrare pagamenti, documenti e stato
  dell'ordine.
- ``CheckoutLoyaltyDataStore``, per agganciare clienti, riscattare punti e
  recuperare i sospesi.
- `FiscalDevice` e `PaymentDevice`, per parlare con RT e POS.

Sono protocolli posseduti da questo pacchetto, non dal database: il chiamante
costruisce il modello e lo consegna a ``CheckoutView``, che chiama
``CheckoutModel/load()`` in `.task`. Il costruttore non legge nulla, quindi il
primo stato utile arriva solo dopo `load()`.

> Note: Questa separazione permette a test, preview e flussi custom di costruire
> il modello senza aprire connessioni al momento dell'inizializzazione.

## Dipendenze personalizzate

Sopra EMCore le tre superfici hanno adapter espliciti —
``EMCoreCheckoutOrderData``, ``EMCoreCheckoutPaymentData`` e
``EMCoreCheckoutLoyaltyData``. Quando un progetto reale deve inserire cache
offline, retry, logging, audit o un backend diverso, implementa gli stessi
protocolli e costruisci il modello con le tue dipendenze:

```swift, showLineNumbers
let model = CheckoutModel(
    orderId: order.id,
    staffId: staff.id,
    orders: cachedOrders,
    checkout: auditedCheckout,
    loyalty: loyaltyAdapter,
    fiscal: fiscalRegister,
    terminal: posTerminal,
    configuration: CheckoutConfiguration(fiscalProfile: fiscalProfile)
)
```

``CheckoutView/init(model:scanner:openCashDrawer:)`` permette di riusare l'interfaccia standard
anche quando il modello arriva da dipendenze applicative esplicite.

``CheckoutConfiguration`` raccoglie le scelte operative che variano fra sedi o
progetti: ``CheckoutScenario``, profilo fiscale, ``CheckoutPaymentPolicy``,
``CheckoutOrchestrationPolicy``, numero massimo di buoni pasto nella UI standard,
richiesta di conferma prima di emettere documenti fiscali e dimensione del log
eventi. Il default chiede conferma, perché scontrini e sospesi sono azioni ad
alto impatto.

``CheckoutPaymentPolicy`` controlla quali metodi sono disponibili e come trattare
i casi operativi reali: contante sopra residuo con resto, buoni pasto sopra
residuo senza resto e registrazione manuale del POS quando non c'è un terminale
collegato. Usa ``quotePayment(method:tendered:outstanding:policy:)`` nelle UI
custom per mostrare prima l'importo che verrà davvero registrato.
Usa `checkoutTenderSuggestions(method:outstanding:policy:cashRoundings:)` per
generare pulsanti rapidi di incasso coerenti con la stessa policy.

``CheckoutScenario`` adatta le capability al tipo di esercizio. Un ristorante può
lasciare sospesi intestati a cliente; un banco veloce o un negozio normalmente
chiudono subito la vendita e ricevono un motivo tipizzato se la UI prova a
proporre i sospesi.

``CheckoutOrchestrationPolicy`` decide come ordinare raccomandazioni e recuperi
sicuri: una cassa può preferire saldo immediato, sospeso quando possibile, o
disabilitare l'auto-repair anche per azioni innocue come la ricarica.

## Stato ed eventi del flow

Un progetto reale spesso deve coordinare più superfici intorno alla cassa:
toolbar, drawer laterali, diagnostica, analytics, procedure offline e avvisi di
riconciliazione. Per evitare che ogni app ricostruisca lo stato leggendo proprietà
sparse, ``CheckoutModel`` espone:

- ``CheckoutModel/phase``: lo stato canonico del flow, espresso da
  ``CheckoutPhase``.
- ``CheckoutModel/eventLog``: gli ultimi eventi di dominio pubblicati, limitati da
  ``CheckoutConfiguration/maximumEventLogCount``.
- ``CheckoutModel/events``: una `Observations` del log eventi, per integrazioni
  che vogliono reagire in modo transazionale.
- ``CheckoutModel/capabilities``: le azioni abilitate in questo momento,
  espresse da ``CheckoutCapabilities``.
- ``CheckoutModel/capabilityChanges``: una `Observations` delle capability,
  utile per shell e toolbar custom.
- ``CheckoutModel/settlementReadiness`` e ``CheckoutModel/suspensionReadiness``:
  checklist operative prima di battere documenti fiscali o lasciare sospesi.
- `CheckoutModel.registerSummary`: totali per metodo, residuo e resto,
  pronti per pannelli cassa, riconciliazione turno e report operatore.
- `CheckoutModel.recommendedAction`: prossima azione primaria per flow guidati,
  toolbar e shortcut operative.
- `CheckoutModel.operationalSnapshot`: vista aggregata di capability, readiness,
  cassa, recovery e raccomandazione per superfici complesse.
- `CheckoutModel.repairSuggestions`: suggerimenti tipizzati per recuperare
  failure, blocchi di readiness e stati fiscali parziali.
- ``CheckoutModel/previewSettlementReceipt()`` e
  ``CheckoutModel/previewSuspensionReceipt()``: preview del documento che verrà
  costruito con le stesse regole dell'emissione reale.
- ``CheckoutModel/recoveryActions``: azioni suggerite quando serve
  riconciliazione fiscale.

Usa ``CheckoutEvent/reconciliationRequired(_:)`` e
``CheckoutPhase/needsReconciliation(_:)`` per aprire un percorso di recupero
quando la RT ha emesso un documento ma il salvataggio locale non è completo.

## Contratti principali

| Contratto | Dove vive | Perché conta |
| --- | --- | --- |
| Il totale include il coperto | ``Bill/total`` | Un conto senza coperto sembra saldato troppo presto e lascia l'ordine incoerente. |
| Gli importi sono centesimi interi | `Money` | Evita arrotondamenti e residui invisibili. |
| Un pagamento registrato non supera il residuo | ``validatePaymentRecording(method:amount:outstanding:)`` | Contanti e POS non devono creare resto contabile implicito. |
| La policy decide i metodi ammessi | ``CheckoutPaymentPolicy`` | Sedi diverse possono disabilitare POS manuale, buoni pasto o metodi non supportati. |
| Lo scenario decide il flow ammesso | ``CheckoutScenario`` | Ristorante, banco e retail non devono esporre le stesse azioni fiscali. |
| L'orchestrazione è configurabile | ``CheckoutOrchestrationPolicy`` | Un progetto cambia priorità e auto-repair senza forkare il modello o la UI. |
| L'importo registrabile è quotato prima | ``quotePayment(method:tendered:outstanding:policy:)`` | Contante con resto e buoni pasto sopra residuo non devono contaminare i totali. |
| I suggerimenti di incasso derivano dalla policy | `CheckoutTenderSuggestion` | I pulsanti rapidi non devono proporre tagli o resti non ammessi dalla cassa. |
| I totali cassa sono aggregati dal dominio | ``CheckoutRegisterSummary`` | Pannelli e report non devono ricostruire i totali leggendo i pagamenti a mano. |
| Il prossimo passo è raccomandato dal dominio | `CheckoutActionRecommendation` | Flow guidati e shortcut non devono ordinare a mano capability, recovery e readiness. |
| Lo stato operativo è aggregabile | `CheckoutOperationalSnapshot` | Dashboard, toolbar e customer display leggono uno snapshot coerente invece di molte proprietà sparse. |
| Il recovery è spiegabile e sicuro | `CheckoutRepairSuggestion` | L'app distingue azioni auto-tentabili da azioni che richiedono operatore o conferma fiscale. |
| I buoni pasto assorbono al massimo il residuo | ``voucherAmount(value:count:outstanding:)`` | L'eccedenza del buono non si restituisce e non va registrata come incasso. |
| Lo scontrino pareggia il conto | ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)`` | La RT deve ricevere righe e pagamenti coerenti. |
| Un sospeso è intestato a un cliente | ``CheckoutModel/suspend()`` | Un debito senza intestatario non è recuperabile. |
| Il saldo di un sospeso non è una seconda vendita | ``settlementFiscalDocumentKind(isSuspended:)`` | Il registro fiscale deve distinguere `saldoSospeso` da `scontrino`. |
| Il flow ha uno stato canonico | ``CheckoutModel/phase`` | UI, log e recovery non devono dedurre lo stato da proprietà sparse. |
| Le azioni disponibili sono tipizzate | ``CheckoutModel/capabilities`` | La UI non deve duplicare le precondizioni del dominio. |
| La readiness precede la RT | ``CheckoutReadiness`` | La UI può spiegare cosa manca prima di emettere documenti fiscali. |
| La preview usa lo stesso builder fiscale | ``CheckoutFiscalPreview`` | Il cassiere vede prima lo stesso documento che poi viene inviato alla RT. |
| La recovery è guidata dal dominio | ``CheckoutRecoveryAction`` | Un piccolo locale non deve interpretare manualmente stati fiscali parziali. |

## Sequenza di chiusura

Quando un conto è saldato, ``CheckoutModel/settle()`` segue una sequenza precisa:

1. Valida il conto e verifica che ``CheckoutModel/outstanding`` sia zero.
2. Costruisce un documento fiscale bilanciato.
3. Invia il documento alla RT.
4. Timbra il numero fiscale sull'incasso.
5. Registra il documento nel registro fiscale.
6. Ricarica la sessione.

La chiamata ritorna un ``FiscalEmissionResult``. Se il documento è uscito dalla
RT ma un passaggio successivo non viene salvato correttamente, il modello conserva
anche ``CheckoutModel/lastFiscalEmission``: usa ``FiscalEmissionResult/needsReconciliation``
per aprire una diagnostica o una procedura manuale di riallineamento.

La registrazione nel registro non è transazionale con la RT. Il numero fiscale
viene ottenuto prima dalla stampante e salvato dopo: se l'app muore nel mezzo,
esiste un documento reale che manca nel registro, un'anomalia visibile e
riconciliabile da Documenti.

> Warning: Non invertire i passi 3 e 4. Salvare un numero fiscale prima che la RT
> abbia emesso davvero il documento crea un falso positivo nel registro.

## Sequenza di sospensione

``CheckoutModel/suspend()`` usa un'altra sequenza:

1. Richiede un cliente agganciato e un residuo positivo.
2. Batte il documento con il residuo come `nonRiscosso`.
3. Salva il documento nel registro fiscale.
4. Chiude l'ordine intestandolo al cliente.

Se la RT rifiuta, l'ordine resta aperto e il tavolo resta occupato. È la parte
recuperabile del flusso: non esiste ancora un debito senza documento.

> Warning: La sospensione non è un modo per cancellare residui. Richiede un
> cliente perché il debito deve essere recuperabile e riconciliabile.

## Errori da mostrare in UI

Il modello conserva l'ultimo errore tipizzato in ``CheckoutModel/lastFailure`` e
fornisce ``CheckoutModel/lastError`` come stringa pronta per l'interfaccia. Il
codice applicativo dovrebbe continuare a ragionare su ``CheckoutFailure`` quando
deve decidere un recupero automatico, e usare `lastError` solo per messaggi
utente.

| Caso | Errore tipizzato | Recupero tipico |
| --- | --- | --- |
| Residuo ancora positivo al saldo | ``CheckoutError/notFullyPaid(missing:)`` | Registrare un altro pagamento o sospendere su cliente. |
| Sospensione senza cliente | ``CheckoutError/noCustomer`` | Agganciare tessera o cliente manuale. |
| Documento non bilanciato | ``FiscalReceiptValidationError/unbalancedReceipt(expected:actual:)`` | Verificare coperto, pagamenti e non riscosso. |
| POS o RT non raggiungibile | ``CheckoutFailure/hardware(_:)`` | Riprovare, cambiare dispositivo o passare a procedura manuale consentita. |

> Tip: Mostra al cassiere messaggi operativi brevi, ma conserva l'errore tipizzato
> nei log. È quello che serve per capire se il problema è fiscale, hardware,
> repository o input utente.

## Checklist per nuove integrazioni

- Carica ordine e righe insieme, non separare coperto e righe nel calcolo finale.
- Registra pagamenti solo attraverso il modello o attraverso gli stessi helper di
  validazione.
- Usa ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
  come gate prima della RT.
- Passa un ``FiscalProfile`` esplicito quando la configurazione della sede non
  coincide con ``FiscalProfile/italianRestaurant``.
- Imposta ``CheckoutConfiguration/scenario`` in base al tipo di esercizio:
  ``CheckoutScenario/restaurant`` per tavoli e sospesi, ``CheckoutScenario/quickService``
  per banco veloce, ``CheckoutScenario/retail`` per negozi e piccoli commercianti.
- Usa ``CheckoutModel/takeRemainingCash(tendered:)`` e
  ``CheckoutModel/takeRemainingElectronic(manualReference:)`` per i pulsanti di
  pagamento rapido, invece di ricalcolare il residuo in UI.
- Usa `CheckoutModel.tenderSuggestions(for:)` o
  `checkoutTenderSuggestions(method:outstanding:policy:cashRoundings:)` per
  proporre importo esatto, tagli rapidi e resto.
- Usa `CheckoutModel.registerSummary` o
  ``checkoutRegisterSummary(for:lastChangeDue:)`` per riconciliare cassa e turno.
- Usa `CheckoutModel.recommendedAction` o
  `checkoutRecommendedAction(for:redeemablePoints:scenario:paymentPolicy:lastFiscalEmission:completionPreference:)`
  per proporre il prossimo passo in interfacce guidate.
- Usa `CheckoutModel.operationalSnapshot` o
  `checkoutOperationalSnapshot(for:redeemablePoints:scenario:paymentPolicy:lastFiscalEmission:lastChangeDue:completionPreference:)`
  quando più superfici devono leggere lo stesso stato operativo.
- Usa `CheckoutModel.repairSuggestions` o le overload di
  `checkoutRepairSuggestions(for:availableMethods:)` per mostrare come recuperare errori e
  blocchi, senza automatizzare pagamenti o documenti fiscali ad alto impatto.
- Usa `CheckoutModel.attemptSafeRepairs()` solo per recuperi dichiarati sicuri
  dalla policy di orchestrazione.
- Tratta i sospesi come flusso intestato a cliente, non come stato generico
  dell'ordine.

## Topics

### Tipi centrali

- ``CheckoutModel``
- ``CheckoutSession``
- ``CheckoutFailure``
- ``CheckoutConfiguration``
- ``CheckoutScenario``
- ``CheckoutPhase``
- ``CheckoutOperation``
- ``CheckoutEvent``
- ``CheckoutCapabilities``
- ``CheckoutBlocker``
- ``CheckoutPaymentPolicy``
- ``CheckoutPaymentQuote``
- ``CheckoutOrchestrationPolicy``
- ``CheckoutReadiness``
- ``CheckoutFiscalPreview``
- ``CheckoutRecoveryAction``
- ``CheckoutRegisterSummary``
- ``CheckoutCompletionPreference``
- ``quotePayment(method:tendered:outstanding:policy:)``
- ``checkoutRegisterSummary(for:lastChangeDue:)``
- ``CheckoutActionResult``
- ``FiscalEmissionResult``

### Dipendenze

- ``CheckoutOrderDataStore``
- ``CheckoutPaymentDataStore``
- ``CheckoutLoyaltyDataStore``

### Validazione

- ``Bill/validate()``
- ``Bill/validated()``
- ``ValidatedBill``
- ``validatePaymentRecording(method:amount:outstanding:)``
- ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``

### Stati fiscali

- ``settlementFiscalDocumentKind(isSuspended:)``
- ``CheckoutModel/suspend()``
- ``CheckoutModel/settle()``
