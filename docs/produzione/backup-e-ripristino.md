# Backup e ripristino

Cosa salvare, come rimetterlo in piedi, e quanto ci vuole.

## Le due copie

| Copia | Chi la fa | Quanto dura | A cosa serve |
| --- | --- | --- | --- |
| Backup giornaliero di Supabase | Supabase, ogni giorno, dal piano Pro | [7 giorni sul Pro](https://supabase.com/docs/guides/platform/backups) | Tornare a ieri |
| `scripts/backup.sh` | Il titolare, sul proprio computer | Quanto si vuole | Il progetto è stato cancellato, l'account non è più accessibile, serve una data più vecchia |

La seconda non è un doppione: cancellando un progetto Supabase
[spariscono anche i suoi backup](https://supabase.com/docs/guides/platform/backups).
Il piano gratuito non ha backup giornalieri: lì `backup.sh` è l'unica copia.

## Fare una copia

Serve Docker acceso. La stringa di connessione sta nella pagina del progetto,
**Connect → Session pooler**.

```sh
read -rs EM_DATABASE_URL && export EM_DATABASE_URL   # si incolla, non si vede
./scripts/backup.sh ~/Backup/EasyManager
```

`read -rs` tiene la password fuori dalla cronologia della shell. Lo script
rilegge il file prima di dichiararlo buono, e dice quante righe contiene.

Il file contiene nomi, telefoni, incassi e gli accessi delle postazioni:

- va su un disco cifrato (FileVault acceso);
- mai in questo repository, che è pubblico: lo script si rifiuta;
- mai negli artefatti di GitHub Actions, per la stessa ragione.

**Prima di ogni aggiornamento del database** se ne fa una: una migrazione non si
annulla.

## Ripristinare

Non si ripristina mai sopra un progetto in uso: si prepara un progetto nuovo, si
controlla, e poi ci si spostano gli iPad. Quello vecchio resta com'è finché il
nuovo non lavora.

### Dalla copia di Supabase

Dashboard → **Database → Backups**. Con un piano a pagamento si può
[ripristinare in un progetto nuovo](https://supabase.com/docs/guides/platform/clone-project)
invece che su quello in uso. Le edge functions, i loro segreti e le impostazioni
di accesso non vengono copiati: si rifanno i passi 4 e 5 qui sotto.

### Da un file di `backup.sh`

Il nome dice a quale migrazione si riferisce: `…-m00050.sql.gz` è la `00050`.

1. Creare un progetto Supabase vuoto, nella stessa regione.
2. Portarlo a quella migrazione, senza i dati di prova. Se il codice è più
   avanti, prima si torna al commit che aveva quella come ultima migrazione.

   ```sh
   supabase link --project-ref <nuovo progetto>
   supabase db push          # senza --include-seed
   ```

3. Rimettere i dati.

   ```sh
   read -rs EM_DATABASE_URL && export EM_DATABASE_URL   # quella del progetto NUOVO
   ./scripts/ripristina.sh ~/Backup/EasyManager/easymanager-….sql.gz
   ```

   Se il progetto non è vuoto o è a un'altra migrazione, si ferma senza toccare
   niente. Carica tutto in una transazione: o c'è tutto, o non c'è niente.

4. Pubblicare le edge functions e i loro segreti.

   ```sh
   supabase functions deploy
   supabase secrets set DELIVERECT_WEBHOOK_SECRET=… THEFORK_WEBHOOK_SECRET=… GOOGLE_WEBHOOK_SECRET=…
   ```

5. Spostare gli iPad: l'indirizzo del progetto è dentro l'app
   (`EM_SUPABASE_URL`, `EM_SUPABASE_ANON_KEY`), quindi serve una build nuova.
   Ogni postazione rientra con l'email e la password di prima.
6. **Ripetere le cancellazioni.** Una copia riporta in vita i clienti che hanno
   chiesto di essere cancellati dopo che è stata fatta. Se il vecchio progetto
   risponde ancora:

   ```sql
   select at, detail->>'cliente' from action_log
    where action = 'cliente_cancellato' and at > '<data della copia>';
   ```

   Se non risponde, l'elenco va ricostruito dalle richieste ricevute.

## Quanto ci vuole

Misurato il 22 dicembre 2026 su un Supabase locale, con un anno di servizio
simulato (36.000 conti, 369.042 righe):

| Passo | Tempo |
| --- | --- |
| Copia (38 MB compressi) | 8 s |
| Ripristino e controllo delle righe | 8 s |

Su un progetto vero si aggiungono la rete e la creazione del progetto. **Va
misurato una volta sul progetto di produzione**, prima di averne bisogno.

## La prova automatica

`scripts/check_backup.sh` fa il giro completo sul Supabase locale: salva una
serata, azzera il database, lo ricostruisce dalle migrazioni, rimette i dati e
confronta ogni tabella, contenuto compreso. Poi controlla che una postazione
rientri e che il PIN apra il turno. Gira a ogni push nella CI.

## I dati personali

- **Cancellare un cliente** (Clienti → il cliente → Cancella i suoi dati) toglie
  nome, contatto e tessera, e svuota le sue prenotazioni. I conti restano, senza
  dire di chi erano. Lo può fare solo chi ha il permesso di titolare.
- **Ogni notte** le prenotazioni finite da più di 12 mesi perdono nome, telefono
  e note, e i messaggi dei portali più vecchi di 30 giorni si svuotano.
- **Le copie** contengono ancora quei dati: quelle fatte con `backup.sh` vanno
  buttate dopo un tempo deciso, non tenute per sempre.
- Non si cancellano da soli i testi scritti a mano altrove, come la nota di una
  comanda o il motivo di uno sconto: lì non vanno scritti nomi.

Dalla 1.1 il locale può tenere anche una scheda del cliente: nota, etichette e
allergie. Le allergie sono dati sulla salute, e la legge chiede il consenso della
persona: l'app non le salva senza, e tiene la data e chi l'ha raccolto. La scheda
entra nell'esportazione e sparisce con la cancellazione, o svuotando il campo.
La lista d'attesa si cancella da sola ogni notte. Il foglio del servizio, una
volta stampato, è carta con nomi e allergie: va distrutto a fine serata.
