# ``EMCustomRT``

Il driver per i registratori telematici Custom, attraverso il Web Service XML.

## Panoramica

```swift
let cassa = CustomFiscalDevice(host: "192.168.1.90", serialNumber: "STMTE500432")
try await hub.registerFiscalDevice(cassa)
```

La matricola fa anche da accesso al Web Service, che va attivato sulla RT. Se la RT risponde solo cifrata l'indirizzo si scrive con `https://` davanti.

### Che cosa sa fare

Vendita con sconti, codice lotteria, codice fiscale e partita IVA; reso con richiamo all'originale; rapporti X e Z; cassetto. Il non riscosso e il suo saldo si rifiutano: il codice non è confermato.

### Da confermare sul dispositivo

Le fonti sono pubbliche ma non di Custom, e in due punti si contraddicono:

- le quantità, che perciò stanno nella descrizione della riga (vedi ``CustomXML``);
- `nClose`, che dovrebbe essere il numero prima del trattino sullo scontrino. Se non lo è, la RT rifiuta i resi perché non trova l'originale.

## Topics

### Driver

- ``CustomFiscalDevice``
- ``CustomXML``
