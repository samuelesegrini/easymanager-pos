# Sospesi e documento di saldo

Perché un conto lasciato in sospeso produce due documenti, e come il secondo
richiama il primo.

## Panoramica

A volte il cliente non paga il giorno del pasto: lo si segna «sul conto» e si
salda dopo. In un gestionale di ristorazione questo non è un dettaglio
contabile qualunque, perché la legge decide la forma dei documenti da emettere.

La somministrazione di alimenti e bevande è una **prestazione di servizi** (art.
3 c. 2 n. 4 DPR 633/72), non una cessione di beni. Per una prestazione di
servizi il **momento impositivo IVA è il pagamento** (circolare AdE 3/E del
21/02/2020). Ne segue che un conto sospeso genera **due** documenti, non uno.

### Il primo documento: la vendita con il non riscosso

``CheckoutModel/suspend()`` va eseguito con un cliente agganciato e del dovuto
ancora scoperto. Fa tre cose, in quest'ordine:

1. Batte il documento commerciale con l'importo residuo come **non riscosso** —
   è così che la legge vuole sia registrato un corrispettivo non incassato.
2. Lo registra nel registro fiscale.
3. Solo allora chiude l'ordine, intestandolo al cliente.

L'ordine dei passi conta. Se la RT rifiuta, il conto resta aperto e il tavolo
occupato: una situazione recuperabile. Chiudere prima e battere dopo lascerebbe
un debito senza documento. Senza cliente agganciato la chiamata lancia
``CheckoutError/noCustomer``; su un conto già saldato,
``CheckoutError/nothingToSuspend``.

### Il secondo documento: il saldo che richiama il primo

Giorni dopo, quando il cliente paga, si riapre il conto e si incassa. Ma
``CheckoutModel/settle()`` su un sospeso **non** batte un secondo scontrino di
vendita: batte un **documento di saldo** che richiama gli estremi del primo.

Il modello se ne accorge da solo. ``CheckoutModel/load()`` imposta
``CheckoutModel/isSuspended`` quando l'ordine è chiuso e intestato a un cliente,
e riaggancia quel cliente così i punti maturano a chi ha davvero mangiato. Al
saldo, ``CheckoutModel/settle()`` ritrova lo scontrino originale — quello
battuto con il non riscosso — e lo passa come riferimento al nuovo documento.

È qui che entra
``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``:
il parametro `reference` porta numero e data del documento richiamato, e il
parametro `unpaid` porta il non riscosso quando invece si sta *creando* un
sospeso. Due parametri, i due lati della stessa operazione a cavallo di più
giorni, con la garanzia che pagamenti e non riscosso pareggino il totale.

## Come si legge in cassa

In ``CheckoutView`` il pulsante cambia da solo:

- conto normale, a saldo → **«Batti scontrino e chiudi»**;
- conto sospeso, a saldo → **«Batti il documento di saldo»**, con la nota che
  spiega che richiama lo scontrino battuto come non riscosso.

## Topics

### Il modello

- ``CheckoutModel/suspend()``
- ``CheckoutModel/settle()``
- ``CheckoutModel/isSuspended``

### Il documento

- ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
- ``buildFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
- ``fiscalMethod(_:)``

### Errori

- ``CheckoutError``
