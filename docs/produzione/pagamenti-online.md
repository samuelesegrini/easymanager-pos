# SumUp, Stripe e Satispay

L'importo parte dalla cassa e arriva al lettore (o al QR, per Satispay) passando
dalla funzione `pagamenti`. Le chiavi stanno fra i segreti delle funzioni: non
entrano mai nell'app, perché chi le legge può incassare e rimborsare a nome del
locale.

La funzione è provata contro servizi finti (`scripts/check_pagamenti_online.sh`).
Prima di usarla con i clienti serve un pagamento vero, uno annullato dalla cassa e
uno con la rete staccata a metà.

Si mettono solo i segreti dei servizi in uso, poi in **Hardware → Aggiungi → POS** si
sceglie il servizio e il lettore.

## SumUp

Funziona con i lettori **Solo**; Air e Solo Lite non accettano importi dalla rete.

```sh
supabase secrets set SUMUP_API_KEY=… SUMUP_MERCHANT_CODE=…
```

La chiave si crea su [developer.sumup.com](https://developer.sumup.com), il codice
esercente è nel profilo. Sul Solo: **Connessioni → API → Connetti**, e il codice che
compare si scrive nell'app.

## Stripe

Funziona con i lettori comandati dalla rete: **WisePOS E, S700 e S710**. Il lettore si
registra dalla dashboard di Stripe, poi l'app lo trova da sola.

```sh
supabase secrets set STRIPE_SECRET_KEY=…
```

Conviene una chiave ristretta, con la scrittura solo su PaymentIntents e Terminal.
Con una chiave di prova e un lettore simulato si prova tutto senza un lettore vero.

## Satispay

Non ha un lettore: l'app mostra un QR che il cliente inquadra. Il codice di
attivazione è nella dashboard di Satispay Business, vale una volta sola e si scambia
con una coppia di chiavi:

```sh
./scripts/attiva_satispay.sh
```

Lo script crea le chiavi in una cartella temporanea, registra quella pubblica e mette
i segreti nel progetto collegato.
