# ``EMMoney``

Un importo monetario in centesimi interi. Una struct, nessuna dipendenza oltre Foundation.

## Panoramica

Il denaro non passa mai per la virgola mobile: ogni valore è un numero intero di centesimi, così somme e sottrazioni restano esatte e ripetibili. La conversione in stringa avviene solo al bordo del sistema.

```swift
let prezzo = Money(cents: 1250)   // 12,50 €
let doppio = prezzo + prezzo      // 25,00 €
doppio.formatted()                // "25,00"
doppio.xmlValue                   // "25.00"
```

### Cosa trappa e cosa no

`+` e `-` sono totali e **trappano** in overflow, di proposito: su un `Int` a 64 bit una somma di soldi che va fuori scala vuol dire che l'input era già assurdo, e fermarsi è meglio che stampare un totale sbagliato.

``Money/multiplied(by:)`` no. È l'unica operazione che un dato d'ingresso — una quantità digitata — può portare fuori scala da sola, e per quella la risposta giusta è «non si può», non un crash. Vale lo stesso per ``Money/sum(_:)``.

### Perché è un pacchetto suo

Perché `Money` viveva in un kit hardware, e da lì un modulo di fidelizzazione importava stampanti e registratori fiscali per fare una moltiplicazione. Il design system, per non farlo, prendeva `cents: Int` e lasciava che ogni chiamante spacchettasse a mano il tipo del dominio.

## Topics

- ``Money``

### Approfondimenti

- <doc:MoneyEFormati>
