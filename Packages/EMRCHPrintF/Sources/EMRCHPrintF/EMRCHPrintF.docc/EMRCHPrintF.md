# ``EMRCHPrintF``

Il driver per i registratori telematici RCH (Print!F, Onda RT), via il web server della RT.

## Panoramica

È il secondo driver fiscale del kit. Esiste per provare che il contratto fiscale di `EMFiscalIT` regge una marca che non parla l'XML Epson: qui si mandano comandi a stringa (`=R`, `=T`, `=C`) dentro `<Service><cmd>…</cmd></Service>`, a `service.cgi`.

```swift
let rt = RCHFiscalDevice(host: "192.168.1.70")
try await hub.registerFiscalDevice(rt)
```

### Cosa fa e cosa rifiuta

Vendita e chiusura giornaliera. Reso, rapporto X, esito di trasmissione e saldo di un non riscosso **non** sono nel protocollo pubblico: il driver non li dichiara fra le capability e li rifiuta, invece di inventare comandi per un dispositivo fiscale. Lo stesso vale per i mezzi di pagamento che il profilo non prevede.

### Il numero del documento

La RT riporta l'ultimo documento emesso. Il driver legge il contatore prima e dopo lo scontrino e dà il numero solo se è avanzato di uno; altrimenti lo lascia vuoto.

### Da confermare sul dispositivo

Le fonti sono pubbliche ma non ufficiali, e il driver non è stato provato su una RT RCH vera. Prima del go-live si confrontano i comandi con il manuale RCH del dispositivo: in particolare il codice del pagamento elettronico e la sequenza di chiusura.

## Topics

### Driver

- ``RCHFiscalDevice``
- ``RCHCommands``
