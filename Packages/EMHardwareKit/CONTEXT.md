# Contesto: l'hardware

Il vocabolario di `EMHardwareKit`, `EMFiscalIT` e `EMMoney`. Solo termini: cosa
significa una parola in questi pacchetti e quale parola **non** è. Niente
decisioni implementative, niente piani, niente elenchi di API — quelli stanno nei
cataloghi DocC.

Serve perché l'audit del 22 agosto 2026 ha trovato **due vocabolari paralleli per
la salute di un dispositivo** che rispondevano cose diverse, un «ruolo» che
conteneva la normativa italiana, e un identificativo che identificava il *tipo*
invece dell'oggetto.

---

## Il dispositivo

**Dispositivo** (`HardwareDevice`) — una periferica **fisica** distinta. Due
stampanti dello stesso modello in due reparti sono due dispositivi, anche se il
driver è lo stesso tipo Swift. La distinzione non è accademica: è l'unità su cui
i comandi si mettono in fila.

**Identificativo** (`HardwareDeviceID`) — il nome stabile di *quel* dispositivo,
non del suo driver. Deriva da qualcosa che appartiene all'istanza — l'indirizzo,
il reparto — mai dal nome del tipo. Due dispositivi che dichiarano lo stesso
identificativo sono un errore di configurazione, non un dettaglio estetico.

**Driver** — il codice che parla il protocollo di una marca. Vive in un pacchetto
suo (`EMEpsonEPOS`), e nessuna vista lo costruisce: lo costruisce la composizione
dell'app.

**Endpoint** (`HardwareEndpoint`) — dove sta il dispositivo, in forma
mostrabile. È diagnostica, non configurazione: l'URL vero lo compone il driver,
perché è specifico del protocollo.

**Ruolo** (`HardwareRole`) — dove entra il dispositivo nel flusso: stampa di
produzione, pagamento, scansione, display cliente, fiscale. Risponde a «a chi
mando questa cosa».

**Capability** (`HardwareCapability`) — cosa il dispositivo sa fare, più fine del
ruolo. Un ruolo può avere più capability, e la UI chiede la capability, non la
marca. Ruolo e capability sono **estendibili**: un pacchetto driver ne dichiara
di propri.

**Reparto** — la chiave di routing di una stampante di produzione: `"cucina"`,
`"bar"`, `"pizzeria"`. **Non** è il reparto fiscale.

---

## Lo stato

**Stato** (`HardwareStatus`) — cosa il dispositivo ha risposto **adesso**, quando
gli si è chiesto. Ha tre casi e non due.

**Pronto** — il dispositivo risponde e può fare l'operazione principale.

**Degradato** — il dispositivo **ha risposto**, e ha risposto che gli manca
qualcosa: carta, coperchio chiuso, un'altra operazione in corso. Non è «non
risponde», e la differenza è operativa: chi legge «non risponde» va a controllare
la rete invece del coperchio.

**Non disponibile** — il dispositivo non può fare l'operazione richiesta.

**Issue** (`HardwareIssue`) — la causa, tipizzata. Porta un messaggio per chi sta
in sala e il caso per chi legge i log. Un driver non lascia mai passare un codice
grezzo: lo traduce qui.

**Readiness** — «posso avviare questo flusso?». Non è lo stato di un dispositivo:
è la domanda che una feature fa su **un insieme** di requisiti — ruolo, chiave,
capability — prima di cominciare. Un dispositivo può essere pronto e il flusso
no, perché ne manca un altro.

> Non esiste più `DeviceHealth`. Era un secondo vocabolario, con due soli casi,
> per la stessa domanda a cui risponde lo stato — e le due strade rispondevano
> cose diverse: una interrogava il dispositivo, l'altra tornava sempre «pronto».

---

## L'esecuzione

**Corsia** (`DeviceLane`) — la fila dei comandi di **un** dispositivo. Due
comandi allo stesso dispositivo non si sovrappongono mai; comandi a dispositivi
diversi restano paralleli. La corsia è per identificativo, non per oggetto:
due driver costruiti per lo stesso indirizzo IP devono comunque mettersi in fila.

**Sessione** — più comandi allo stesso dispositivo senza che nessun altro si
infili in mezzo. Serve quando l'operazione **è** una sequenza — aprire uno
scontrino, mandare le righe, chiudere — perché fra un comando e l'altro la corsia
sarebbe libera.

**Ripetizione** — non esiste, ed è una scelta. Un dispositivo irraggiungibile
*dopo* che il comando è partito non dice se il comando è stato eseguito.
Ripetere è come si stampa due volte lo stesso documento, o si batte due volte lo
stesso scontrino. Decide chi sa cosa stava mandando.

---

## Il denaro

**Importo** (`Money`) — un numero **intero di centesimi**. Mai virgola mobile.
Vive in `EMMoney`, che non dipende da niente, perché un importo non è un concetto
hardware.

**Tetto digitabile** (`handTypedCeiling`) — la difesa dall'errore di battitura su
un importo scritto a mano. Non è un vincolo di schema, e non è una regola
commerciale.

---

## Il fisco (`EMFiscalIT`)

**Documento commerciale** (`FiscalReceipt`) — cosa incassare, in forma
indipendente dalla marca: righe di vendita e pagamenti. È il driver a tradurlo
nel protocollo del dispositivo.

**Reparto fiscale** — l'aliquota IVA configurata **sul dispositivo**. Nonostante
il nome, non ha niente a che vedere con cucina, bar o pizzeria.

**Reso** (`FiscalRefund`) — righe restituite più il riferimento al documento che
rettificano. Un reso senza l'originale non è un reso: è una vendita negativa, e
la RT lo rifiuta. Un reso non cancella niente: lo scontrino di partenza resta
emesso e trasmesso.

**Non riscosso** — corrispettivo dichiarato ma non incassato. È una **categoria
di legge**, non un aggettivo: ha un codice suo sulla RT, distinto dal ticket, e
scambiarli scrive nella memoria fiscale soldi entrati che non sono entrati.

**Saldo di un sospeso** (`suspendedSettlement`) — il secondo documento, emesso
alla riscossione, che richiama gli estremi del primo. Serve perché per la
somministrazione il momento impositivo IVA è il **pagamento**, non la consegna.

**Trasmissione** (`FiscalTransmission`) — com'è andato l'ultimo invio dei
corrispettivi all'Agenzia delle Entrate. **Sconosciuto** non è un ripiego: è la
risposta corretta quando il dispositivo non dice niente di interpretabile. Un
falso «ok» fa scoprire il problema settimane dopo.

**Esito** (`FiscalOutcome`) — cosa ha risposto la RT dopo un'emissione. Senza
numero di documento un incasso non è tracciabile, e il driver preferisce
sollevare un errore piuttosto che restituire un esito senza numero.
