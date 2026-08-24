# Dividere il conto

I tre modi di dividere un conto, e la regola che li tiene onesti fino
all'ultimo centesimo.

## Panoramica

Un tavolo che paga in più persone può dividere il conto in tre modi. Due
partono dal totale; uno lo ricostruisce riga per riga. La cosa che non deve mai
succedere è la stessa in tutti e tre: **la somma delle quote deve fare esatti il
dovuto**. Se restasse anche un centesimo sotto, l'ordine non si chiuderebbe e il
tavolo resterebbe occupato.

> Important: Tutte le funzioni lavorano con `Money`, quindi con centesimi interi.
> Non introdurre `Double` o formattazioni testuali nei calcoli: il testo serve
> solo quando l'importo è già pronto da mostrare.

## Strategie disponibili

| Strategia | Funzione o flusso | Quando usarla |
| --- | --- | --- |
| Alla romana | ``validatedSplitEqually(_:ways:)`` | Tutti pagano la stessa quota. |
| Per importo | ``CheckoutModel/takeCash(_:)`` e ``CheckoutModel/takeElectronic(_:manualReference:)`` | Ogni persona decide quanto versare. |
| Per consumazione | ``splitByConsumption(_:parts:)`` | Ogni persona paga righe specifiche del conto. |

### Alla romana

Si sceglie in quanti si divide, e ognuno paga la stessa quota.
``splitEqually(_:ways:)`` divide in quote intere di centesimi che sommano
esattamente all'originale: il resto della divisione va sulle prime quote.

```swift, showLineNumbers
splitEqually(Money(cents: 1000), ways: 3)
// [3,34 euro, 3,33 euro, 3,33 euro] -> somma 10,00 euro
```

Il coperto è già dentro, perché lo split parte dal totale del conto, che il
coperto lo comprende.

> Note: Se il numero di quote arriva dalla UI o da un intent, usa
> ``validatedSplitEqually(_:ways:)``. La variante non validata è adatta solo a
> chiamanti che hanno già escluso `0` e valori negativi.

### Per importo

Ognuno versa quanto vuole, in un metodo qualunque, finché
``CheckoutModel/outstanding`` non arriva a zero. Non serve una funzione dedicata:
sono normali chiamate a ``CheckoutModel/takeCash(_:)`` e
``CheckoutModel/takeElectronic(_:manualReference:)``, e il residuo fa da guida.

> Warning: Contanti e POS non registrano pagamenti superiori al residuo. Se serve
> gestire il resto fisico di cassa, calcolalo fuori dalla registrazione del
> pagamento e registra solo l'importo che chiude il conto.

### Per consumazione

Ognuno paga le righe che ha spuntato, più la sua quota di coperto.
``splitByConsumption(_:parts:)`` è l'unico split che **non** parte dal totale -
lo ricostruisce dalle righe scelte - ed è quindi l'unico dove il coperto
potrebbe sparire. Il coperto non appartiene a nessuna riga: lo si divide alla
romana per il numero di parti, così la somma delle quote torna a fare esatti il
dovuto.

```swift, showLineNumbers, highlight=[1]
let quote = splitByConsumption(bill, parts: [
    [antipasto.id, primo.id],   // il primo pagante
    [secondo.id, dolce.id],     // il secondo
])
```

Se le parti non coprono tutte le righe, la somma delle quote resta - di
proposito - sotto il totale: è un conto diviso a metà strada, non un conto
saldato. Per il subtotale delle sole righe scelte, senza coperto, c'è
``subtotal(of:in:)``.

> Tip: Usa il residuo del modello come feedback operativo. Dopo ogni quota
> registrata, ``CheckoutModel/outstanding`` dice immediatamente se resta altro da
> incassare o se si può passare al saldo.

## I buoni pasto

I buoni pasto meritano una nota a parte perché **non danno resto**. Un buono da
8,00 euro su un conto da 6,00 euro vale 6,00 euro, e i 2,00 euro non tornano
indietro. ``voucherAmount(value:count:outstanding:)`` calcola quanto vale davvero
un gruppo di buoni: mai più di quanto resta da pagare.

Ecco perché esiste una funzione invece di una moltiplicazione fatta a schermo:
registrare il valore facciale pieno gonfierebbe l'incasso di denaro che nessuno
ha ricevuto. ``CheckoutModel/takeVoucher(value:count:)`` la usa per registrare
solo la quota effettivamente assorbita dal conto.

> Warning: Non usare il valore nominale totale dei buoni come incasso se supera
> il residuo. Sul documento fiscale deve arrivare solo la quota assorbita dal
> conto.

## Topics

### Funzioni

- ``splitEqually(_:ways:)``
- ``validatedSplitEqually(_:ways:)``
- ``splitByConsumption(_:parts:)``
- ``subtotal(of:in:)``
- ``voucherAmount(value:count:outstanding:)``

### Il conto

- ``Bill``
- ``BillItem``
