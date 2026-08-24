# Fiscalità e reparti

Come `EMCheckout` trasforma il conto in un documento commerciale coerente con la
configurazione della sede.

## Panoramica

Il conto dell'app e il documento della RT non hanno la stessa forma. Il conto è
fatto di righe d'ordine e coperto; la RT vuole righe fiscali, reparti e metodi di
pagamento. `EMCheckout` tiene questa traduzione in ``FiscalProfile`` e nelle
funzioni di mapping fiscale.

> Important: La configurazione dei reparti è parte dell'installazione della sede.
> Il profilo predefinito è utile per sviluppo e ambienti standard, ma non deve
> sostituire una verifica sulla RT reale.

## Profilo fiscale

``FiscalProfile`` contiene due decisioni di configurazione:

- ``FiscalProfile/departmentMap``: la mappa fra aliquota IVA percentuale e reparto
  della RT.
- ``FiscalProfile/coverChargeVatRate``: l'aliquota da usare per la riga di
  coperto.

Il profilo predefinito è ``FiscalProfile/italianRestaurant``: IVA 4%, 10% e 22%
sui reparti 1, 2 e 3, fallback al reparto 3, coperto al 10%. È un default
ragionevole per sviluppo e molte installazioni italiane, ma una sede con RT
configurata diversamente deve passare un profilo esplicito.

```swift, showLineNumbers, highlight=[1, 10]
let profile = FiscalProfile(
    departmentMap: FiscalDepartmentMap(
        departmentsByVatRate: [10.00: 8, 22.00: 9],
        defaultDepartment: 7
    ),
    coverChargeVatRate: 22.00
)

let receipt = try buildBalancedFiscalReceipt(
    bill: bill,
    payments: payments,
    fiscalProfile: profile
)
```

> Note: Le aliquote sono espresse in percentuale (`10.00`, `22.00`) perché questo
> è il formato persistito sulle righe menu. Non convertire a frazioni (`0.10`) nel
> mapping fiscale.

## Righe del documento

``buildFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)`` costruisce
le righe così:

1. Ogni ``BillItem`` diventa una riga `FiscalReceipt.Line` con descrizione,
   quantità, prezzo unitario e reparto calcolato da ``fiscalDepartment(forVat:profile:)``.
2. Se il coperto è maggiore di zero, aggiunge una riga finale `Coperto` con
   quantità pari ai coperti e prezzo unitario pari alla tariffa congelata
   sull'ordine.
3. Ogni pagamento persistito diventa una riga pagamento della RT tramite
   ``fiscalMethod(_:)``.
4. L'eventuale `unpaid` entra come `nonRiscosso`.
5. L'eventuale `reference` richiama il documento originale quando si salda un
   sospeso.

La riga di coperto è intenzionale: il coperto non è una riga d'ordine, ma è
parte del dovuto. Se mancasse dal documento, la RT batterebbe un totale più basso
dei pagamenti.

> Warning: Non rimuovere la riga di coperto per "allinearla" alle righe ordine.
> Il totale fiscale deve pareggiare il conto che il server considera dovuto.

## Documento bilanciato

Per codice applicativo, preferisci
``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``.
La funzione verifica che pagamenti più non riscosso pareggino ``Bill/total``
prima di creare il documento:

```swift, showLineNumbers
let receipt = try buildBalancedFiscalReceipt(
    bill: bill,
    payments: payments,
    unpaid: outstanding
)
```

Se non pareggia, lancia
``FiscalReceiptValidationError/unbalancedReceipt(expected:actual:)``. Usa la
variante permissiva solo in test mirati o quando devi ispezionare un documento
intermedio volutamente incompleto.

> Tip: Con il trait `FiscalDiagnostics` puoi generare un riepilogo del documento
> per confrontare righe, pagamenti, non riscosso e riferimento prima di integrare
> una nuova RT.

## Metodi di pagamento

| Metodo persistito | Metodo RT | Nota |
| --- | --- | --- |
| `.contanti` | `.contanti` | Incasso di cassa. |
| `.pos` | `.elettronico` | POS integrato o registrazione manuale. |
| `.buonoPasto` | `.buonoPasto` | Importo assorbito dal conto, senza resto. |
| `.altro` | `.nonRiscosso` | Usato per sconti loyalty e importi non incassati. |

> Warning: `.altro` viene mappato a `.nonRiscosso`. Usalo solo quando il documento
> deve rappresentare un importo non incassato o uno sconto contabilizzato come
> tale, non come metodo generico per pagamenti sconosciuti.

## Topics

### Configurazione

- ``FiscalProfile``
- ``FiscalDepartmentMap``
- ``fiscalDepartment(forVat:profile:)``

### Documento

- ``buildFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
- ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
- ``FiscalReceiptValidationError``
- ``fiscalMethod(_:)``

### Flussi collegati

- <doc:SospesiEDocumentoDiSaldo>
- <doc:ContrattiDiIntegrazione>
