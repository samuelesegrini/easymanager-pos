# Collaudo

Le prove che precedono il servizio. Quelle senza apparecchi le fa uno script; quelle con gli
apparecchi veri si fanno con le liste qui sotto. Un modello che le passa si segna
`provato` in `App/Hardware/CatalogoModelli.swift`, e l'app smette di chiamarlo
sperimentale.

## Senza apparecchi

`scripts/locale_finto.py` finge cassa fiscale Epson, stampanti, POS e Wi-Fi. Servono
un Mac con Xcode, Docker acceso e `supabase start`. **Il database locale si azzera.**

```sh
EM_AZZERA_LOCALE=1 scripts/collaudo.sh prove   # le prove, da sole
EM_AZZERA_LOCALE=1 scripts/collaudo.sh apri    # l'app sul simulatore, da usare a mano
```

Con `apri` si apre anche <http://127.0.0.1:8059>: mostra i fogli usciti e spegne o
guasta un apparecchio alla volta. Non provano un modello vero: il locale finto sa
solo quello che dicono i documenti pubblici.

## Prima di cominciare

- Gli apparecchi stanno sulla stessa rete dell'iPad, con l'IP fissato sul router.
- Si lavora su un progetto Supabase di prova, mai su quello del locale.
- Una RT già in servizio trasmette all'Agenzia delle Entrate ogni documento che
  stampa, anche quelli di prova. Meglio una RT non attivata o in modalità
  demo: come si accende lo dice il tecnico. Altrimenti si battono pochi
  centesimi e si rende tutto prima della chiusura.
- Per ogni prova si tiene la carta, con scritto sopra che cosa si è fatto.

## Registratore telematico

**Prima cosa: i reparti.** L'app manda il reparto, non l'aliquota. Sulla RT devono
essere programmati così, altrimenti l'IVA esce sbagliata:

| Reparto | Aliquota |
| --- | --- |
| 1 | 4% |
| 2 | 10% |
| 3 | 22%, e ogni altra aliquota |

Cosa va acceso, marca per marca:

| Modello | Prima di collegarla | Da guardare con più attenzione |
| --- | --- | --- |
| Epson FP-81 II, FP-90 III | L'indirizzo della sua pagina web | Codice lotteria e apertura del cassetto. Codice fiscale e partita IVA vengono rifiutati |
| Epson XON/XOFF | SET 14/35 a 1 e SET 14/42 per la conferma di fine documento | Senza SET 14/42 ogni scontrino resta incerto. I resi si fanno dalla RT |
| Custom | La matricola, nella scheda del dispositivo | Il reso, che senza matricola non parte |
| RCH Print!F, Wall | | Che il numero salvato sia quello stampato. Resi e cassetto si fanno dalla RT |
| EDIT | Menu 820: riga di chiusura al PC. Il codice della carta, letto dalla RT | Senza quel codice i pagamenti con carta vengono rifiutati. Resi e chiusura si fanno dalla RT |
| DTR | Ethernet in SET FP PORT | Che i numeri letti con il comando 2X siano quelli dei documenti commerciali e della chiusura stampata: il reso li usa. I conti sospesi si fanno dalla RT |

Le prove:

1. Un conto con un piatto al 10%, uno al 22% e il coperto, in contanti. Sulla carta:
   aliquote, totale, resto. In **Documenti**: lo stesso numero.
2. Lo stesso conto con la carta, poi metà e metà. La carta esce come pagamento
   elettronico, non come contanti.
3. Un conto con il 10% di sconto: il totale stampato è quello scontato.
4. Il codice lotteria, dove il modello lo accetta.
5. Il reso di un piatto solo, da **Documenti**, sul conto scontato. Restituisce il
   prezzo pagato, e lo stesso piatto non si può rendere di nuovo.
6. Il cavo di rete staccato mentre stampa. L'app deve dire che l'esito è incerto e
   chiedere di guardare la carta, mai ristampare da sola.
7. La RT spenta: il conto si chiude senza scontrino e compare in **Vendite da
   regolarizzare**.
8. La carta che finisce a metà scontrino, poi rimessa.
9. **Chiusura giornata**. Il totale stampato è uguale a quello dell'app, diviso per
   aliquota.
10. Qualche minuto dopo, **Verifica invio**. L'esito va sui documenti dell'ultima
    chiusura, anche dopo mezzanotte. Un «inviato» vale solo se la RT dice di che
    giorno è l'invio: se l'app risponde che non lo dice, si copia la risposta intera
    da **Diagnostica RT**, perché serve per leggerla.
11. La stessa giornata chiusa dal pannello della RT, poi **Ho già chiuso dalla RT** in
    **Chiusura giornata**: la verifica trova quella chiusura.

`provato` solo se passano la vendita, il reso e la chiusura. Se il driver rifiuta
il reso o la chiusura, il modello resta sperimentale: lo si scrive nella nota.

## Stampanti

1. Una comanda con accenti, una nota e una variante. Se al posto degli accenti
   escono simboli, si accende **Senza accenti**; se le righe vanno a capo a metà, si
   abbassano i caratteri per riga.
2. Il taglio: niente testo perso in cima o in fondo.
3. Due comande insieme da due iPad: escono intere tutte e due.
4. Carta finita, poi rimessa: l'app avvisa e la ristampa dà un foglio solo.
5. Spenta durante l'invio: la comanda è salva e arriva comunque sullo schermo della
   cucina.
6. Il preconto, con la scritta che non è un documento fiscale.
7. Il cassetto, se è collegato qui.

In Bluetooth, in più: la ricerca la trova, stampa dopo che l'iPad è stato bloccato
dieci minuti, stampa dopo essere stata spenta e riaccesa. Il simulatore non ha il
Bluetooth, quindi questa parte non è mai girata.

## POS con Protocollo 17

Lo attiva chi fornisce il POS. Servono il TID e il numero della cassa.

1. Un pagamento da un euro: l'importo compare da solo sul terminale.
2. Una carta rifiutata: il conto resta da pagare.
3. Annullato dal cliente sul terminale.
4. Il Wi-Fi del POS staccato dopo che la carta è passata. L'app deve chiedere di
   verificare, e **Verifica sul POS** deve trovare il pagamento. Il cliente paga una
   volta sola.
5. Lo storno, dal terminale.

Se il terminale non risponde mai, si cambia **Controllo LRC** nella scheda.

## SumUp, Stripe, Satispay

Le chiavi si mettono come in [pagamenti-online.md](pagamenti-online.md). Le prove sono
quelle del POS, più:

- SumUp e Stripe: annullare dalla cassa **mentre** il cliente avvicina la carta. Se il
  pagamento era passato, l'app deve accorgersene.
- Satispay: il QR si legge con l'app di Satispay. Il suo contenuto è stato ricavato da
  codice pubblico, non dalla documentazione ufficiale.

Stripe ha un lettore simulato: basta una chiave di prova.

## iPad e rete

1. Aereo acceso sull'iPad di sala, una comanda, aereo spento: parte una volta sola.
2. Aereo acceso per un minuto sull'iPad della cucina mentre la sala ordina: al ritorno
   le comande ci sono, senza toccare niente.
3. Router spento e riacceso durante il servizio.
4. iPad bloccato per mezz'ora, poi sbloccato.

## La settimana di servizio

L'app lavora accanto al sistema di sempre, che resta quello buono.

- I primi due giorni solo comande e cucina, poi il conto, poi gli scontrini.
- Ogni sera: la prima nota quadra con il cassetto, il totale dell'app è uguale a quello
  della RT, **Vendite da regolarizzare** è vuota.
- Ogni problema si scrive subito: ora, iPad, che cosa si stava facendo.

La 1.0 esce dopo sette sere di fila che quadrano, con almeno una RT, una stampante e un
POS segnati `provato`.

## Che cosa segnare

| Data | Modello e firmware | Prova | Esito | Note |
| --- | --- | --- | --- | --- |
| | | | | |
