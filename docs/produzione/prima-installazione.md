# Prima installazione

Da un progetto Supabase vuoto al primo iPad che apre il turno. I passi dal 2 al 5
sono provati da `scripts/check_prima_installazione.sh`, a ogni push nella CI, su
un Supabase locale. I passi sul sito di Supabase e su quello di Apple no.

Servono: Docker acceso, la CLI di Supabase, questo repository al tag della
versione da installare, un Mac con Xcode 27.

## 1. Il progetto

1. Un'organizzazione con il [piano Pro](https://supabase.com/pricing): il
   gratuito non ha backup e mette in pausa un progetto fermo da una settimana.
2. Un progetto **separato** da quello di prova, regione **Central EU
   (Frankfurt)**. La regione non si cambia dopo.
3. La password del database va in un gestore di password: serve per ogni copia.
4. **Authentication → Sign In / Providers → Allow new users to sign up: spento.**
   `supabase/config.toml` lo spegne solo in locale. Le postazioni si creano al
   passo 3, e non arriva nessuna email.

## 2. Database e funzioni

```sh
supabase login
supabase link --project-ref <progetto>
supabase db push                 # MAI --include-seed: sono i dati di prova
supabase functions deploy
```

I segreti dei portali si mettono solo quando c'è un contratto. Senza, le funzioni
rifiutano tutto, ed è giusto così.

```sh
supabase secrets set DELIVERECT_WEBHOOK_SECRET=… THEFORK_WEBHOOK_SECRET=… GOOGLE_WEBHOOK_SECRET=…
```

Lo stesso vale per i pagamenti in rete: si mettono solo le chiavi dei servizi che il
locale usa davvero, come in [pagamenti-online.md](pagamenti-online.md).

Chi può chiamarle lo decide `config.toml`: i due webhook rispondono senza token perché li
difende la firma, `crea-postazione` e `pagamenti` lo pretendono.

## 3. Le postazioni

La stringa di connessione sta in **Connect → Session pooler**.

```sh
read -rs EM_DATABASE_URL && export EM_DATABASE_URL   # si incolla, non si vede
./scripts/nuova_postazione.sh admin "Ufficio" ufficio@<dominio>
```

La prima è l'admin. Lo script chiede anche nome e PIN del titolare: senza una
persona con il PIN l'iPad si fermerebbe al tastierino. Poi una per iPad:

```sh
./scripts/nuova_postazione.sh cassa  "Cassa"  cassa@<dominio>
./scripts/nuova_postazione.sh sala   "Sala 1" sala1@<dominio>
./scripts/nuova_postazione.sh cucina "Cucina" cucina@<dominio> cucina
```

L'ultimo argomento è il reparto, scritto come nei piatti del menù. L'email è solo
un nome utente e non deve esistere. Una password diversa per ogni postazione, nel
gestore di password: un iPad perso si chiude cambiando la sua.

## 4. Il controllo

```sh
export EM_SUPABASE_URL=https://<progetto>.supabase.co
export EM_SUPABASE_ANON_KEY=<chiave pubblica>        # Settings → API Keys
./scripts/check_produzione.sh
```

Legge soltanto. Non si va avanti finché non dice `PRODUZIONE OK`.

La chiave è quella **publishable** (`sb_publishable_…`), non la vecchia `anon`:
Supabase [ritira le vecchie all'inizio del 2027](https://supabase.com/docs/guides/getting-started/migrating-to-new-api-keys),
e una chiave ritirata dentro l'app ferma tutti gli iPad fino alla build dopo.
Le chiavi `secret` e `service_role` non vanno mai nell'app.

## 5. La prima copia

Prima di inserire il menù, una copia e un ripristino in un progetto di prova,
come in [backup-e-ripristino.md](backup-e-ripristino.md). Il tempo misurato si
scrive lì.

## 6. L'app

L'indirizzo del progetto è dentro l'app, e si dà quando la si compila. Una build
Release senza questi valori si chiude all'avvio, di proposito.

```sh
xcodegen generate
xcodebuild archive -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'generic/platform=iOS' -archivePath build/EasyManager.xcarchive \
  -allowProvisioningUpdates DEVELOPMENT_TEAM=<team> CURRENT_PROJECT_VERSION=<numero> \
  EM_SUPABASE_URL="$EM_SUPABASE_URL" EM_SUPABASE_ANON_KEY="$EM_SUPABASE_ANON_KEY"
```

Serve una versione definitiva di Xcode: Apple non accetta sull'App Store le app
compilate con una beta. Prima, `./scripts/check_release.sh` fa la stessa cosa
senza firma e controlla quello che Apple rifiuterebbe.

Il numero di build sale a ogni caricamento. L'archivio si carica dall'Organizer di
Xcode, con il canale scelto per la distribuzione. In App Store Connect il
questionario sulla privacy va compilato a mano: l'app conserva nomi e recapiti dei
clienti e misure sul proprio funzionamento.

## 7. Il primo iPad

1. Si apre l'app, si scrivono email e password della postazione admin, **Collega
   postazione**.
2. Il titolare entra con il PIN.
3. In quest'ordine, perché ogni passo usa quello prima:
   1. **Personale**: le persone, con PIN e permessi;
   2. **Menù**: categorie, piatti, sale e tavoli, coperto, listini;
   3. **Hardware**: stampanti, cassa fiscale, POS, testi del preconto.
4. Si collegano gli altri iPad, ognuno con la sua postazione.
5. Una prova intera prima di aprire: comanda, stampa in cucina, preconto,
   pagamento, scontrino, chiusura. Lo scontrino di prova è vero: lo si fa con il
   commercialista avvisato, o con il registratore in modalità demo.
   Le prove da fare su ogni apparecchio nuovo sono in [collaudo.md](collaudo.md).

## Aggiornare

1. Una copia con `backup.sh`: una migrazione non si annulla.
2. A locale chiuso: `supabase db push`, poi `supabase functions deploy`.
3. `./scripts/check_produzione.sh`.
4. L'app nuova sugli iPad. Quelli rimasti indietro mostrano l'avviso di
   aggiornamento quando la migrazione alza la versione minima.
