# Diagnostica fiscale

Come ispezionare i documenti fiscali generati da `EMCheckout` nelle build di
controllo.

## Panoramica

Il pacchetto espone un trait SwiftPM, `FiscalDiagnostics`, pensato per test,
integrazioni con nuove RT e build interne di controllo. Il trait abilita un
riepilogo diagnostico dei documenti fiscali senza allargare l'API ordinaria della
cassa.

> Important: La diagnostica osserva documenti già costruiti. Non sostituisce
> ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``,
> che resta il gate prima di inviare qualcosa alla RT.

Abilita il trait nella configurazione SwiftPM o nello schema Xcode che consuma il
pacchetto. Con il trait attivo puoi creare un riepilogo da un `FiscalReceipt`:

```swift, showLineNumbers, highlight=[2, 4]
let receipt = try buildBalancedFiscalReceipt(bill: bill, payments: payments)
let summary = diagnostics(for: receipt)

if !summary.isBalanced {
    logger.error("Documento sbilanciato: \(summary.difference.formatted())")
}
```

## Cosa controlla

Il riepilogo espone:

- `receiptTotal`: il totale delle righe fiscali.
- `paymentTotal`: la somma delle righe pagamento.
- `difference`: lo scostamento fra righe e pagamenti.
- `lineCount`: il numero di righe documento.
- `paymentCount`: il numero di righe pagamento.
- `hasReference`: se il documento richiama un documento precedente.
- `isBalanced`: `true` quando la differenza è zero.

Queste informazioni sono volutamente derivate dal documento già costruito. Non
sostituiscono ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``:
quella funzione resta il gate da usare prima di inviare il documento alla RT.

> Note: `hasReference` è particolarmente utile nei test dei sospesi. Un documento
> di saldo dovrebbe richiamare il documento originale battuto come non riscosso.

## Quando usarla

Usa la diagnostica quando devi:

- verificare una nuova configurazione di reparti o aliquote;
- confrontare il documento generato con l'anteprima mostrata in UI;
- scrivere test di integrazione per un pacchetto che consuma EMCheckout;
- investigare uno sbilanciamento fra righe, pagamenti e non riscosso.

Evita di mostrare questi dettagli al cassiere: in produzione l'interfaccia deve
parlare in termini operativi, usando ``CheckoutFailure/displayMessage`` e il
registro Documenti per la riconciliazione.

> Warning: Non esporre riepiloghi diagnostici come UI ordinaria di cassa. Sono
> strumenti da sviluppo, QA e assistenza tecnica, non messaggi operativi per chi
> sta incassando.

## Procedura consigliata

1. Costruisci il documento con il profilo fiscale della sede.
2. Passalo a `diagnostics(for:)` in una build con `FiscalDiagnostics` attivo.
3. Confronta totali, conteggi e presenza del riferimento con il caso atteso.
4. Se il documento non pareggia, correggi dati o mapping prima di integrare la RT.

> Tip: Per test rapidi combina `FiscalDiagnostics` con `MockHardware`. Puoi
> emettere documenti deterministici e ispezionarli senza una stampante reale.

## Trait collegati

`MockHardware` aggiunge doppi deterministici dei dispositivi per test e preview.
`PreviewSupport` abilita anche `MockHardware` e aggiunge fixture e schermate
dimostrative della cassa.

## Topics

### Gate ordinari

- ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
- ``FiscalReceiptValidationError``

### Configurazione fiscale

- ``FiscalProfile``
- ``FiscalDepartmentMap``
