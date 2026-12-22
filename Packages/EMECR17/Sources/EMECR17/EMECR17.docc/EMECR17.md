# ``EMECR17``

Il driver per i POS che parlano il Protocollo 17 (ECR17) sulla rete del locale.

## Panoramica

La cassa manda l'importo al terminale, il cliente paga e l'esito torna indietro: nessuno ridigita la cifra, e il riferimento dell'operazione finisce accanto all'incasso.

```swift
let pos = ECR17PaymentDevice(configuration: ECR17Configuration(
    host: "192.168.1.80:1024",
    terminalID: "12345678"
))
try await hub.registerPaymentDevice(pos)
```

### Quando la risposta si perde

Un messaggio partito non si rimanda mai per il solo silenzio: sarebbe un secondo addebito. ``ECR17PaymentDevice/pay(_:)`` lancia soltanto quando il terminale non può aver ricevuto l'importo; in ogni altro caso l'esito è incerto, e ``ECR17PaymentDevice/lastPayment()`` chiede al terminale com'è finita. Il protocollo ripete ora e riferimento ma **non l'importo**: se l'ora non torna, decide una persona.

### Cosa serve da chi installa il POS

L'indirizzo con la porta, il codice terminale e l'abilitazione al collegamento con la cassa. Se il terminale rifiuta ogni messaggio si prova un altro ``ECR17LRCMode``.

### Da confermare sul dispositivo

Le fonti sono pubbliche ma non ufficiali. Il driver è provato contro un terminale simulato, mai contro un POS vero.

## Topics

### Driver

- ``ECR17PaymentDevice``
- ``ECR17Configuration``
- ``ECR17LRCMode``
