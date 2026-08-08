# Il ciclo di un conto

Come un ordine attraversa la cassa: dalla lettura al saldo, e cosa cambia a
ogni passo.

## Panoramica

Un conto in cassa vive in quattro momenti: **carica**, **incassa**, e infine
**salda** oppure **sospende**. ``CheckoutModel`` li tiene tutti; questa pagina
li mette in fila e spiega perché sono in quest'ordine.

### 1. Carica

``CheckoutModel/load()`` legge l'ordine, le sue righe, i pagamenti già
registrati e le regole punti. L'ordine si legge **insieme** alle righe di
proposito: è lui a portare i coperti e la tariffa di coperto congelata
all'apertura. Un conto costruito sulle sole righe risulterebbe corto del
coperto, la cassa si crederebbe a saldo, batterebbe uno scontrino incompleto e
l'ordine non si chiuderebbe — lasciando il tavolo occupato per sempre.

Da qui in poi ``CheckoutModel/bill`` è il conto, ``CheckoutModel/outstanding``
è quanto resta da incassare, e ``CheckoutModel/payments`` cresce a ogni incasso.

```swift
let model = CheckoutModel(client: client, orderId: id, staffId: staff,
                          fiscal: fiscal, terminal: terminal)
await model.load()
```

### 2. Incassa

Ogni forma di incasso registra un `Payment` e fa scendere
``CheckoutModel/outstanding``. Le forme disponibili:

- **Contanti** — ``CheckoutModel/takeCash(_:)``.
- **Elettronico** — ``CheckoutModel/takeElectronic(_:manualReference:)``. Con un
  terminale configurato l'importo va al POS senza essere ridigitato, e solo un
  esito `.approved` viene registrato; senza terminale (POS manuale) si registra
  con il riferimento passato.
- **Buoni pasto** — ``CheckoutModel/takeVoucher(value:count:)``. Su un buono non
  si dà resto: l'eccedenza si perde (vedi <doc:DividereIlConto>).
- **Punti fedeltà** — ``CheckoutModel/redeem(points:)``, dopo aver agganciato un
  cliente con ``CheckoutModel/attachCard(_:)`` o
  ``CheckoutModel/attachCustomer(_:)``. Lo sconto entra come importo non
  riscosso.

Uno stesso conto può mescolare più metodi: sono tutti righe pagamento dello
stesso, unico documento.

### 3. Salda

Quando ``CheckoutModel/outstanding`` arriva a zero, ``CheckoutModel/settle()``
batte lo scontrino, ne timbra il numero sull'incasso e lo registra nel registro
fiscale. Con del dovuto ancora scoperto lancia ``CheckoutError/notFullyPaid(missing:)``.

Un dettaglio che vale la pena conoscere: la registrazione nel registro **non**
è in transazione con la battitura sulla RT. Se l'app muore fra le due, il
documento esiste sulla stampante ma non nel registro. È il male minore:
l'ordine inverso creerebbe nel registro documenti mai usciti dalla stampante,
che è peggio e invisibile. Così invece l'incoerenza si vede — un numero della RT
che nel registro manca — e si rimedia da Documenti.

### 4. …oppure sospende

Se il cliente non paga oggi, ``CheckoutModel/suspend()`` lascia il conto in
sospeso in capo al cliente agganciato: batte il documento con il residuo come
*non riscosso*, lo registra, e solo allora chiude l'ordine. Il tavolo si libera,
il debito resta con un nome. Il saldo, giorni dopo, sarà un secondo documento.
Il perché — e il ruolo del *documento di saldo* — sono in
<doc:SospesiEDocumentoDiSaldo>.

## Topics

### Il modello

- ``CheckoutModel``

### Continuare

- <doc:IncassareUnConto>
- <doc:SospesiEDocumentoDiSaldo>
