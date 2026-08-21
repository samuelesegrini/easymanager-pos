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

- `OrderRepository`, per leggere ordine e righe insieme.
- `CheckoutRepository`, per registrare pagamenti, documenti e stato dell'ordine.
- `LoyaltyRepository`, per agganciare clienti, riscattare punti e recuperare i
  sospesi.
- `FiscalRegister` e `PaymentTerminal`, per parlare con RT e POS.

La vista pubblica, ``CheckoutView``, costruisce il modello e chiama
``CheckoutModel/load()`` in `.task`. I flussi personalizzati possono usare direttamente
``CheckoutModel``; il costruttore non legge dal database, quindi il primo stato
utile arriva solo dopo `load()`.

> Note: Questa separazione permette a test, preview e flussi custom di costruire
> il modello senza aprire connessioni al momento dell'inizializzazione.

## Contratti principali

| Contratto | Dove vive | Perché conta |
| --- | --- | --- |
| Il totale include il coperto | ``Bill/total`` | Un conto senza coperto sembra saldato troppo presto e lascia l'ordine incoerente. |
| Gli importi sono centesimi interi | `Money` | Evita arrotondamenti e residui invisibili. |
| Un pagamento registrato non supera il residuo | ``validatePaymentRecording(method:amount:outstanding:)`` | Contanti e POS non devono creare resto contabile implicito. |
| I buoni pasto assorbono al massimo il residuo | ``voucherAmount(value:count:outstanding:)`` | L'eccedenza del buono non si restituisce e non va registrata come incasso. |
| Lo scontrino pareggia il conto | ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)`` | La RT deve ricevere righe e pagamenti coerenti. |
| Un sospeso è intestato a un cliente | ``CheckoutModel/suspend()`` | Un debito senza intestatario non è recuperabile. |
| Il saldo di un sospeso non è una seconda vendita | ``settlementFiscalDocumentKind(isSuspended:)`` | Il registro fiscale deve distinguere `saldoSospeso` da `scontrino`. |

## Sequenza di chiusura

Quando un conto è saldato, ``CheckoutModel/settle()`` segue una sequenza precisa:

1. Valida il conto e verifica che ``CheckoutModel/outstanding`` sia zero.
2. Costruisce un documento fiscale bilanciato.
3. Invia il documento alla RT.
4. Timbra il numero fiscale sull'incasso.
5. Registra il documento nel registro fiscale.
6. Ricarica la sessione.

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
- Tratta i sospesi come flusso intestato a cliente, non come stato generico
  dell'ordine.

## Topics

### Tipi centrali

- ``CheckoutModel``
- ``CheckoutSession``
- ``CheckoutFailure``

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
