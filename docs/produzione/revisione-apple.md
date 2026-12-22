# L'accesso di prova per la revisione di Apple

Apple prova l'app prima di ogni versione, e
[vuole un accesso che funzioni](https://developer.apple.com/app-store/review/guidelines/)
(regola 2.1). L'indirizzo del progetto è scritto nella build: per non farla entrare
nei dati del locale, la build porta anche un **secondo progetto, con dati finti**.

Nella schermata «Configura postazione» compare **Usa l'ambiente di prova**. Da lì
l'app lavora con l'altro progetto e lo dice in ogni schermata. Sessione, comande in
coda, copia offline e PIN restano separati da quelli del locale. Un iPad già
collegato al locale non vede il pulsante.

## Preparare il progetto

1. Un progetto Supabase a parte, mai quello del locale. Nel piano gratuito si ferma
   dopo una settimana senza uso: va riattivato **prima di ogni invio**, oppure si
   tiene nell'organizzazione Pro, dove si paga in più.
2. Iscrizioni spente, come in [prima-installazione.md](prima-installazione.md).
3. Database, funzioni e dati finti:

   ```sh
   supabase link --project-ref <progetto di prova>
   supabase db push && supabase functions deploy
   read -rs EM_DATABASE_URL && export EM_DATABASE_URL    # quella del progetto DI PROVA
   ./scripts/prepara_prova.sh
   supabase link --project-ref <progetto del locale>     # si torna subito a quello vero
   ```

## La build

Al comando di archiviazione si aggiungono:

```sh
  EM_PROVA_SUPABASE_URL=https://<progetto di prova>.supabase.co \
  EM_PROVA_SUPABASE_ANON_KEY=<chiave publishable del progetto di prova>
```

Senza questi due valori il pulsante non c'è.

## Le note per la revisione

In App Store Connect, **App Review Information**: nome utente `admin@dev.local`, la
password scelta sopra, e nelle note:

> EasyManager is the internal point of sale of one restaurant. It is meant for
> private distribution to that organization only.
>
> 1. On the first screen, tap "Usa l'ambiente di prova" (demo environment).
> 2. Sign in with the user name and password above, then tap "Collega postazione".
> 3. Choose "Titolare" and enter the PIN 9999.
>
> To see another role, open the menu with your name (top right), tap "Blocca
> turno", then "Cambia postazione". Same password and PIN: cassa@dev.local (cash
> desk), sala1@dev.local (dining room), cucina@dev.local (kitchen).
>
> Receipt printers, fiscal registers and card terminals are on the restaurant's
> local network and are not available in the demo. Bills can be closed without
> them. All data in the demo is fictional.

A ogni versione che cambia il database si aggiorna anche questo progetto, **prima**
dell'invio.
