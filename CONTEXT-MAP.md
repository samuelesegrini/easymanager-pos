# Mappa dei contesti

Il repository ha diciotto pacchetti, e non parlano tutti la stessa lingua: la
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
| `EMCore` | repository, modelli condivisi, coda offline, realtime, PIN | — |
| `EMMoney` | importi in centesimi interi e loro formati | — |
| `EMFiscalIT` | documento commerciale, resi, trasmissione all'AdE | — |
| `EMHardwareKit` | driver, hub dei dispositivi, diagnostica | — |
| `EMEpsonEPOS` | protocollo Epson per RT e stampanti | — |
| `EMDesignSystem` | componenti e vocabolari di stato dell'interfaccia | — |
| `EMOrderTaking` | comande, invii, righe d'ordine | — |
| `EMKitchenDisplay` | monitor di cucina, tempi, stati di preparazione | — |
| `EMReservations` | agenda, prenotazioni, capienza | — |
| `EMLoyalty` | clienti, punti, tessere | — |
| `EMInventoryManager` | magazzino, carichi, ricette, costi | — |
| `EMFloorPlanManager` | sale, tavoli, mappa | — |
| `EMIntegrationsKit` | portali e delivery, diario delle integrazioni | — |
| `EMDeliverect`, `EMGoogleReserve`, `EMTheFork` | i singoli provider | — |
| `EMMacros` | macro di supporto, senza dominio proprio | — |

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
