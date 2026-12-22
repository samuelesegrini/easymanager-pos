# ``EMESCPOS``

Le stampanti termiche ESC/POS e Star di qualunque marca, per comande e preconti.

## Panoramica

Quasi tutte le termiche da scontrino capiscono ESC/POS; Star ha un linguaggio suo. Un driver solo le copre tutte, e quel che cambia fra un modello e l'altro è un dato.

```swift
let cucina = ReceiptPrinter(host: "192.168.1.60")
let bar = ReceiptPrinter(
    host: "192.168.1.61",
    profile: ReceiptPrinterProfile(language: .star, columns: 42)
)
try await hub.registerPrintDevice(cucina, department: "cucina")
```

### Se escono caratteri strani

Una stampante economica può non avere gli accenti: con ``ReceiptPrinterCharacters/ascii`` si scrive `caffe'`. Se le righe vanno a capo male, ``ReceiptPrinterProfile/columns`` non corrisponde alla carta.

### Un collegamento diverso dalla rete

``PrinterConnection`` è la porta per il Bluetooth LE o altro: manda byte e, se può, raccoglie la risposta.

### Che cosa non copre

Le Star che stampano solo immagini, come la serie TSP100, ignorano il testo. I driver sono provati contro stampanti simulate, non contro apparecchi veri.

## Topics

### Driver

- ``ReceiptPrinter``
- ``ReceiptPrinterProfile``
- ``ReceiptPrinterLanguage``
- ``ReceiptPrinterCharacters``

### Collegamento

- ``PrinterConnection``
- ``TCPPrinterConnection``
