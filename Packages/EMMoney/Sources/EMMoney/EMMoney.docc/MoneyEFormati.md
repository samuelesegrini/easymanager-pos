# Money e formati

Regole per rappresentare importi monetari e formattarli verso UI e protocolli di dispositivo.

## Panoramica

``Money`` conserva sempre centesimi interi. Il package non usa `Double` per importi, cosi' somme, sottrazioni e totali fiscali restano ripetibili.

```swift
let unit = Money(cents: 1250)
let total = unit + unit
let uiText = total.formatted()
let xmlText = total.xmlValue
```

## Input utente

``Money/init(euroText:locale:maximum:)`` accetta solo importi completi e localizzati. Testo extra, separatori multipli, notazione esponenziale, negativi e valori sopra ``Money/handTypedCeiling`` vengono rifiutati.

## Output hardware

``Money/formatted()`` usa la virgola per sala e stampa leggibile. ``Money/xmlValue`` usa il punto decimale per i protocolli Epson e per payload dove il separatore deve essere stabile.

## Topics

- ``Money``
- ``Money/handTypedCeiling``
- ``Money/formatted()``
- ``Money/xmlValue``
