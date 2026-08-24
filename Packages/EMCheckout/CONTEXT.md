# Contesto: la cassa

Il vocabolario di `EMCheckout`. Solo termini: cosa significa una parola in questo
pacchetto e quale parola **non** è. Niente decisioni implementative, niente
piani, niente elenchi di API — quelli stanno nel catalogo DocC.

Serve perché l'audit del 21 agosto 2026 ha contato **undici vocabolari e 119
casi** per descrivere uno stato che ha cinque campi, e ha trovato la stessa
condizione — «serve un cliente agganciato» — scritta sotto cinque nomi diversi.
Un glossario non toglie il codice di troppo, ma dice quale codice è di troppo.

---

## Il conto e i suoi importi

**Conto** (`Bill`) — le righe di un ordine viste dalla cassa, più il coperto,
meno lo sconto. È uno **snapshot**: non si modifica, si ricostruisce leggendo
l'ordine.

**Imponibile** (`grossTotal`) — righe più coperto, **prima** dello sconto. È la
base su cui l'IVA si calcola e su cui lo sconto si ripartisce.

**Dovuto** (`total`) — imponibile meno sconto. È quello che il cliente deve.

**Residuo** (`outstanding`) — dovuto meno i pagamenti registrati. Zero o meno
significa conto coperto, non conto chiuso: la chiusura è un fatto fiscale.

**Coperto** — tariffa per persona, **congelata sull'ordine** all'apertura. Non è
una riga d'ordine ma è dovuta lo stesso, e sul documento commerciale compare come
riga propria.

**Sconto** — riduzione applicata all'**intero conto**, non alla riga. È un
**minor corrispettivo**: abbatte l'imponibile, quindi l'IVA, quindi compare sul
documento commerciale ripartito fra i reparti in proporzione a quanto ciascuno
pesa. Vive sull'ordine perché è il server a decidere quando il conto è coperto.

**Mancia** — quello che il cliente lascia **in più**, per il personale. Non è uno
sconto al contrario e non è un pagamento: non è il prezzo di niente. Non entra
nell'imponibile, non genera IVA, non compare sul documento commerciale e non
abbassa il residuo. È reddito di chi la riceve, quindi si attribuisce a una
persona e si congela al momento dell'incasso.

**Buono pasto** — mezzo di pagamento con una regola sua: l'eccedenza sul residuo
si perde, perché su un buono non si dà resto.

---

## Le parole del fisco

**Documento commerciale** — quello che esce dalla RT. Nel codice `FiscalReceipt`.
Un ordine non riceve due volte lo stesso tipo di documento.

**Reparto** — l'aliquota IVA come è configurata *sul dispositivo*. **Non** è il
reparto di produzione (cucina, bar, pizzeria), che è un'altra cosa con lo stesso
nome italiano. Quando questo documento dice «reparto» intende sempre il primo.

**Sospeso** — conto chiuso e intestato a un cliente con dei soldi ancora da
prendere. Non è uno stato dell'ordine: è la combinazione di ordine `chiuso`,
cliente valorizzato e pagamenti sotto il dovuto.

**Saldo** — l'incasso di un sospeso, giorni dopo. Produce un **secondo**
documento che richiama il primo: per una prestazione di servizi il momento
impositivo IVA è il pagamento, quindi il saldo non è una seconda vendita ma
nemmeno un atto senza documento.

**Non riscosso** — l'importo che sul documento del giorno del pasto dichiara
quanto non è stato incassato. È così che un sospeso si registra.

**Riconciliazione** — lo stato in cui la RT ha emesso un documento ma la
registrazione locale non è confermata. Il documento esiste: non si ribatte, si
riconcilia.

---

## Lo stato della sessione: **una** fase, **un** blocco

Qui stava il nodo che il glossario esiste per sciogliere: cinque parole diverse
per «cosa si può fare adesso e perché no», quando sono **una cosa sola più
quattro viste su di essa**.

**Fase** (`CheckoutPhase`) — dove si trova il conto nel suo ciclo: da caricare,
pronto, parzialmente pagato, coperto, emissione in corso, saldato, sospeso, da
riconciliare, fallito. È l'unica parola per la posizione nel ciclo, ed è
derivata: la si calcola dalla sessione, non la si imposta.

**Blocco** (`CheckoutBlocker`) — il motivo per cui un'azione **non** si può fare adesso: manca il
cliente, il conto è vuoto, resta del residuo, il metodo è disabilitato, il
documento è già stato emesso, c'è una riconciliazione aperta. È l'**atomo** di
tutto ciò che segue.

Da un insieme di blocchi si derivano tre viste, e sono viste, non vocabolari:

| Vista | Cos'è, detto con i blocchi |
| --- | --- |
| **Capability** | «questa azione non ha blocchi» |
| **Prontezza** (readiness) | «il saldo, o la sospensione, non ha blocchi» |
| **Azione consigliata** | «fra le azioni senza blocchi, questa conviene» |
| **Riparazione** | «così si toglie questo blocco» |

> **Decisione, applicata.** Capability, prontezza, azione consigliata e
> riparazione **non sono quattro concetti**: sono quattro modi di leggere lo
> stesso insieme di blocchi. `CheckoutCapabilityReason` e
> `CheckoutReadinessIssue` condividevano sei casi su otto e sono diventati un
> vocabolario solo, `CheckoutBlocker`: da diciannove casi a tredici. Da allora
> ogni blocco ha un suggerimento di recupero, cosa che prima valeva per otto su
> diciannove — i motivi di capability non ne avevano, perché vivevano
> nell'enumerazione sbagliata.

---

## Le parole di ciò che è successo

Distinte dalle precedenti, e fra loro:

**Operazione** (`CheckoutOperation`) — quello che qualcuno ha **chiesto** di
fare: incassare, riscattare, saldare, sospendere, scontare. È un'intenzione.

**Evento** (`CheckoutEvent`) — quello che è **accaduto**, in ordine, per il
registro di audit. È un fatto passato.

**Errore** (`CheckoutFailure`) — perché un'operazione **tentata** non è riuscita.

Un blocco e un errore non sono la stessa cosa e la differenza è operativa: un
blocco si conosce **prima** di provare e serve a spegnere un pulsante; un errore
si scopre **dopo** aver provato e serve a spiegare cosa è andato storto. Lo
stesso fatto — «manca il cliente» — è un blocco quando disabilita il tasto
«sospendi» ed è un errore quando qualcuno ha chiamato `suspend()` lo stesso.

---

## Parole che non usiamo

**«Chiuso»** da solo — ambiguo fra ordine chiuso (stato di riga sul database),
conto coperto (residuo a zero) e conto saldato (documento emesso). Si dice quale
dei tre.

**«Totale»** da solo — ambiguo fra imponibile, dovuto e residuo. Si dice quale.

**«Reparto»** senza qualificare — vedi sopra: fiscale o di produzione.

**«Sconto»** per la mancia o per il riscatto punti — il riscatto punti si registra
come pagamento `altro` che sul documento diventa non riscosso, non come sconto;
la mancia non è uno sconto di segno opposto.
