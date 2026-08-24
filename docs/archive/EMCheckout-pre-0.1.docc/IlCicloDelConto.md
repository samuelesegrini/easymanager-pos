# Il ciclo di un conto

Come un ordine attraversa la cassa: dalla lettura al saldo, e cosa cambia a
ogni passo.

## Panoramica

Un conto in cassa vive in quattro momenti: **carica**, **incassa**, e infine
**salda** oppure **sospende**. ``CheckoutModel`` li tiene tutti; questa pagina
li mette in fila e spiega perché sono in quest'ordine.

> Important: La sequenza non è solo una preferenza di UI. Serve a evitare stati
> fiscali non riconciliabili: non si chiude un ordine prima che il documento sia
> stato accettato dalla RT, e non si batte un documento se il conto non pareggia.

## Stato della sessione

``CheckoutModel/session`` espone una fotografia immutabile dello stato corrente.
È utile per test, debug e integrazioni che devono leggere la cassa senza mutarla.

| Campo | Significato |
| --- | --- |
| ``CheckoutSession/bill`` | Righe e coperto da incassare. |
| ``CheckoutSession/payments`` | Pagamenti già registrati. |
| ``CheckoutSession/customer`` | Cliente loyalty agganciato, se presente. |
| ``CheckoutSession/outstanding`` | Residuo calcolato dagli stessi helper del modello. |
| ``CheckoutSession/isSuspended`` | Indica se il conto riaperto è un sospeso da saldare. |

### 1. Carica

``CheckoutModel/load()`` legge l'ordine, le sue righe, i pagamenti già
registrati e le regole punti. L'ordine si legge **insieme** alle righe di
proposito: è lui a portare i coperti e la tariffa di coperto congelata
all'apertura. Un conto costruito sulle sole righe risulterebbe corto del
coperto, la cassa si crederebbe a saldo, batterebbe uno scontrino incompleto e
l'ordine non si chiuderebbe, lasciando il tavolo occupato.

> Warning: Non costruire un ``Bill`` per la chiusura usando solo le righe ordine.
> Il coperto fa parte del totale fiscale e deve arrivare dall'ordine caricato.

Da qui in poi ``CheckoutModel/bill`` è il conto, ``CheckoutModel/outstanding``
è quanto resta da incassare, e ``CheckoutModel/payments`` cresce a ogni incasso.

```swift, showLineNumbers, highlight=[3]
let model = CheckoutModel(client: client, orderId: id, staffId: staff,
                          fiscal: fiscal, terminal: terminal)
await model.load()
```

### 2. Incassa

Ogni forma di incasso registra un `Payment` e fa scendere
``CheckoutModel/outstanding``. Le forme disponibili:

- **Contanti** - ``CheckoutModel/takeCash(_:)``.
- **Elettronico** - ``CheckoutModel/takeElectronic(_:manualReference:)``. Con un
  terminale configurato l'importo va al POS senza essere ridigitato, e solo un
  esito `.approved` viene registrato; senza terminale (POS manuale) si registra
  con il riferimento passato.
- **Buoni pasto** - ``CheckoutModel/takeVoucher(value:count:)``. Su un buono non
  si dà resto: l'eccedenza si perde (vedi <doc:DividereIlConto>).
- **Punti fedeltà** - ``CheckoutModel/redeem(points:)``, dopo aver agganciato un
  cliente con ``CheckoutModel/attachCard(_:)`` o
  ``CheckoutModel/attachCustomer(_:)``. Lo sconto entra come importo non
  riscosso.

> Note: Uno stesso conto può mescolare più metodi. Non sono documenti separati:
> sono righe pagamento dello stesso documento fiscale finale.

### 3. Salda

Quando ``CheckoutModel/outstanding`` arriva a zero, ``CheckoutModel/settle()``
batte lo scontrino, ne timbra il numero sull'incasso e lo registra nel registro
fiscale. Con del dovuto ancora scoperto lancia ``CheckoutError/notFullyPaid(missing:)``.

Un dettaglio che vale la pena conoscere: la registrazione nel registro **non**
è in transazione con la battitura sulla RT. Se l'app muore fra le due, il
documento esiste sulla stampante ma non nel registro. È il male minore:
l'ordine inverso creerebbe nel registro documenti mai usciti dalla stampante,
che è peggio e invisibile. Così invece l'incoerenza si vede - un numero della RT
che nel registro manca - e si rimedia da Documenti.

> Warning: Non chiamare ``CheckoutModel/settle()`` come tentativo di forzare una
> chiusura. La funzione è il punto di emissione fiscale e deve fallire se il
> residuo non è zero.

### 4. Oppure sospende

Se il cliente non paga oggi, ``CheckoutModel/suspend()`` lascia il conto in
sospeso in capo al cliente agganciato: batte il documento con il residuo come
*non riscosso*, lo registra, e solo allora chiude l'ordine. Il tavolo si libera,
il debito resta con un nome. Il saldo, giorni dopo, sarà un secondo documento.
Il perché - e il ruolo del *documento di saldo* - sono in
<doc:SospesiEDocumentoDiSaldo>.

> Important: Un sospeso senza cliente non è recuperabile in modo affidabile.
> Per questo ``CheckoutModel/suspend()`` richiede un cliente agganciato e lancia
> ``CheckoutError/noCustomer`` quando manca.

## Topics

### Il modello

- ``CheckoutModel``
- ``CheckoutSession``

### Continuare

- <doc:IncassareUnConto>
- <doc:SospesiEDocumentoDiSaldo>
