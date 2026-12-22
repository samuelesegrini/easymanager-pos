# Mappa dei contesti

Il repository pubblica un unico pacchetto con prodotti modulari, e non tutti
parlano la stessa lingua: la
stessa parola italiana significa cose diverse a seconda di dove la si legge.
«Reparto» in cassa è un'aliquota IVA configurata sulla RT, in cucina è il posto
dove si cuoce. «Chiuso» è uno stato di riga per l'ordine, un residuo a zero per
la cassa, un documento emesso per il fisco.

Questa mappa dice **dove** cercare il vocabolario di ciascun contesto. Un
pacchetto senza `CONTEXT.md` non è un pacchetto senza vocabolario: è un
vocabolario non ancora scritto.

| Pacchetto | Di cosa parla | Glossario |
| --- | --- | --- |
| `EMCheckout` | conto, incassi, sconto, mancia, sospesi, documenti fiscali | [`Packages/EMCheckout/CONTEXT.md`](Packages/EMCheckout/CONTEXT.md) |
| `EMEssentials` | freschezza delle risorse ed esito tecnico delle mutazioni | — |
| `EMCore` | client e adapter Supabase privati dell'app, fuori da EasyManagerKit | — |
| `EMMoney` | importi in centesimi interi e loro formati | — |
| `EMFiscalIT` | documento commerciale, resi, trasmissione all'AdE | — |
| `EMHardwareKit` | driver, hub dei dispositivi, diagnostica | — |
| `EMEpsonEPOS` | protocollo Epson per RT e stampanti | — |
| `EMRCHPrintF` | protocollo RCH (Print!F) per RT | — |
| `EMCustomRT` | protocollo XML di Custom per RT | — |
| `EMXonXoff` | protocollo XON/XOFF per RT, un dialetto per marca | — |
| `EMESCPOS` | stampanti termiche ESC/POS e Star | — |
| `EMECR17` | Protocollo 17 per i POS | — |
| `EMDesignSystem` | componenti e vocabolari di stato dell'interfaccia | — |
| `EMOrderTaking` | comande, invii, righe d'ordine, consegna durevole | — |
| `EMKitchenDisplay` | monitor di cucina, tempi, stati di preparazione | — |
| `EMReservations` | agenda, prenotazioni, capienza | — |
| `EMLoyalty` | clienti, punti, tessere | — |
| `EMInventory` | magazzino, carichi, ricette, costi | — |
| `EMFloorPlan` | sale, tavoli, mappa | — |
| `Incubator/Integrations` | prototipi non pubblici per portali e delivery | [`Incubator/Integrations/README.md`](Incubator/Integrations/README.md) |

Tre cose che `EMCore` **non** possiede, e che si cercano altrove:

- la **coda delle comande** — persistenza prima dell'invio, replay FIFO,
  identità stabile della submission — vive in `EMOrderTaking`, che è il
  contesto proprietario dell'invariante «una comanda inviata una volta sola»;
- la **tastiera del PIN** e la sua presentazione stanno nell'app, perché sono
  una schermata, non una regola di dominio;
- la **configurazione**: endpoint, chiavi, App Group, bundle e ambiente li
  risolve l'app e li passa già risolti. `EMCore` non legge niente di globale.

Chi integra EasyManagerKit vede valori e interfacce posseduti dalle feature.
L'adapter Supabase resta privato all'app e non compare in nessuna dichiarazione
pubblica. L'app compone le implementazioni live in un posto solo.

## Decisioni architetturali

Le decisioni che valgono per tutto il sistema stanno in `docs/adr/`; quelle di un
singolo contesto in `docs/adr/` sotto il pacchetto. Gli audit e le analisi —
diversi da una decisione: fotografano com'è, non scelgono come sarà — stanno in
[`docs/analisi/`](docs/analisi/).

## Una regola sola

Quando due contesti si scambiano un termine, vince il contesto che lo
**possiede**, e chi lo riceve lo traduce al confine. La cassa non chiama
«reparto» il posto dove si cuoce, e la cucina non chiama «reparto» un'aliquota:
è al passaggio fra i due che la parola cambia, e quel passaggio va scritto.
