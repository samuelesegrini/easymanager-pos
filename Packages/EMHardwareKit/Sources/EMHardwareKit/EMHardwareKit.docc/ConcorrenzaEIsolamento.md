# Concorrenza e isolamento

Come il package usa Swift concurrency senza bloccare la UI.

## Panoramica

`EMHardwareKit` non è isolato al main actor. I driver fanno I/O e parsing in funzioni `async`; ``HardwareHub`` è un actor che serializza la configurazione **e** i comandi, ciascuno sulla corsia del proprio dispositivo.

> Important: Usa `@MainActor` solo negli adapter che toccano framework UI, per esempio uno scanner basato su VisionKit.

## Una corsia per dispositivo

Un dispositivo fisico è una risorsa a un posto solo: due comande spedite insieme alla stessa stampante si intrecciano nel buffer, e due scontrini aperti insieme sulla stessa RT sono un problema più serio. L'hub mette in fila i comandi **per ``HardwareDeviceID``**.

La chiave è l'identificativo e non l'oggetto, perché niente impedisce all'app di costruire due driver per lo stesso indirizzo IP: se la serializzazione stesse nell'isolamento del driver, due istanze non si serializzerebbero fra loro e la stampante vedrebbe comunque due flussi. È anche il motivo per cui la registrazione rifiuta due dispositivi che dichiarano lo stesso identificativo.

```swift
// Questi due non si sovrappongono: stesso dispositivo.
async let cucina1 = hub.print(comanda, department: "cucina")
async let cucina2 = hub.print(preconto, department: "cucina")

// Questi due sì: dispositivi diversi.
async let bar = hub.print(comanda, department: "bar")
```

## Sessioni

Un comando alla volta non basta quando l'operazione è fatta di più comandi: fra l'uno e l'altro la corsia è libera. ``HardwareHub/withPrintDevice(department:perform:)`` e le sue sorelle la tengono per tutto il blocco.

```swift
try await hub.withPrintDevice(department: "cucina") { printer in
    for comanda in comande {
        try await printer.print(comanda)
    }
}
```

> Important: Il dispositivo resta occupato finché il blocco non finisce, diagnostica compresa. Tienilo corto.

## Cancellazione

Cancellare chi aspetta non cancella il comando già partito. È voluto: abbandonare a metà un documento già in scrittura lascia il dispositivo in uno stato che nessuno sa più leggere.

## Regole

- I protocolli hardware sono `Sendable`.
- Il routing e la serializzazione vivono in ``HardwareHub``.
- La diagnostica interroga i dispositivi in parallelo con task group strutturati, uno per corsia.
- I modelli valore sono immutabili o mutati solo dal chiamante che li possiede.

## Topics

- ``HardwareDevice``
- ``PrintDevice``
- ``CustomerDisplayDevice``
- ``PaymentDevice``
- ``ScanDevice``
- ``HardwareHub``
