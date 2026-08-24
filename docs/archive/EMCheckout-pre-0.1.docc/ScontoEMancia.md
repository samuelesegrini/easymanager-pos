# Sconto e mancia

Due rettifiche che il cassiere fa con lo stesso gesto e che davanti al fisco sono
opposte.

## Panoramica

Alla cassa sembrano la stessa operazione — «aggiusto il totale» — e per questo il
pacchetto le tiene nella stessa sezione. Davanti all'Agenzia sono due cose che non
si somigliano affatto, e confonderle costa: una fa parte del corrispettivo, l'altra
no.

Lo **sconto** è un minor corrispettivo. Il cliente paga meno perché il locale
chiede meno: l'imponibile scende, quindi scende l'IVA, quindi lo sconto deve
comparire sul documento commerciale. Un conto scontato che battesse il totale
pieno dichiarerebbe un incasso che nessuno ha ricevuto.

La **mancia** non è il prezzo di niente. Non è il compenso di una prestazione: è
una liberalità del cliente verso chi lo ha servito. Non entra nell'imponibile, non
genera IVA e non compare sul documento commerciale. È però **reddito di chi la
riceve**, e da lì discende tutto il modo in cui questo pacchetto la tratta.

> Important: Una mancia non paga il conto. Dopo averla registrata il residuo è
> quello di prima, perché il pranzo va pagato lo stesso.

## Lo sconto si ripartisce fra le aliquote

Uno sconto sull'intero conto non appartiene a un'aliquota: appartiene a tutte, in
proporzione a quanto ciascuna pesa.

Un conto con 30,00 € di cucina al 10% e 10,00 € di bar al 22%, scontato di 4,00 €:

| Reparto | Imponibile | Quota di sconto | Nuova base |
| --- | --- | --- | --- |
| IVA 10% | 30,00 € | 3,00 € | 27,00 € |
| IVA 22% | 10,00 € | 1,00 € | 9,00 € |

Metterlo tutto su un reparto solo abbatterebbe la base di quell'aliquota e
lascerebbe intatte le altre: l'IVA dichiarata non corrisponderebbe a quanto
incassato, su **entrambe** le aliquote.

La ripartizione usa il metodo del resto più alto e somma **esattamente** allo
sconto. Non è pignoleria: il documento passa da
``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``, che
rifiuta di battere uno scontrino i cui pagamenti non pareggiano il totale. Un
centesimo perso nell'arrotondamento è un'emissione che fallisce a conto già
incassato.

## Lo sconto lo deve sapere anche il server

È `record_payment` a decidere quando un conto è coperto. Uno sconto che vivesse
solo in cassa lascerebbe il server a pretendere il totale pieno: il conto non si
chiuderebbe mai e il tavolo resterebbe occupato per sempre — lo stesso guasto che
il coperto ha prodotto prima della migrazione `00016`.

Per questo lo sconto sta su `orders.discount_cents` e ``Bill/discountCents``, e
per questo ``Bill/init(lines:order:)`` prende l'ordine intero invece di tre numeri
sciolti: coperti, tariffa e sconto arrivano dalla stessa fonte e non possono
disallinearsi.

Lo sconto si applica **solo a conto aperto**. Dopo l'emissione, l'imponibile è
quello di un documento già uscito dalla RT, e quello non si corregge con una
modifica: si corregge con un reso.

## Il tetto non è un'autorizzazione

``CheckoutConfiguration/maximumDiscountPercentage`` limita quanto il cassiere può
scontare da solo. Serve a rendere difficile l'errore di battitura e a far passare
i casi grossi da chi ha la chiave del gestionale.

> Warning: Non è un'autorizzazione. È un limite applicato dal client prima di
> chiamare il database; chi ha accesso al database, o a un client scritto a mano,
> non lo incontra. Un'autorizzazione vera richiede identità e permessi verificati
> sul server, che oggi non esistono: il PIN non autorizza niente.

Quello che resta è la **traccia**: `discount_staff_id` e `discount_reason` dicono
chi ha scontato e perché. Non impedisce un conto azzerato, permette di chiederne
conto.

## La mancia si attribuisce a una persona

Siccome è reddito di chi la riceve, un totale anonimo sull'ordine non basta:
serve sapere a chi va, perché il datore di lavoro la deve poter riportare in busta
paga. La regola la sceglie il titolare in `tip_settings`:

| Regola | A chi va |
| --- | --- |
| `cameriere` | Tutta a chi ha aperto il conto (`orders.waiter_id`). |
| `equa` | Divisa in parti uguali fra il personale attivo. |

Le quote vengono scritte in `tip_allocations` **al momento dell'incasso**, non
calcolate al momento del report. È lo stesso principio con cui il coperto e il
listino si congelano sull'ordine: cambiare la regola domani non deve riscrivere
una busta paga già emessa.

La divisione è alla romana, col resto sulle prime quote, così la somma delle
assegnazioni fa esattamente la mancia.

> Note: Non esiste una tabella dei turni. «Personale attivo» significa
> `staff.active`, quindi chi è in forza ma non in servizio quella sera riceve
> comunque una quota. È un limite dello schema, non della regola.

## Sulla carta si incassa tutto, alla RT va solo il conto

Con un terminale, conto e mancia si addebitano in un'unica transazione: è il
chiamante a chiedere al POS il totale comprensivo. Alla RT però va solo il conto,
e la mancia resta fuori dal documento.

Per questo ``CheckoutModel/recordTip(_:)`` non registra un pagamento: i pagamenti
dell'ordine devono pareggiare il totale fiscale, e una mancia lì dentro farebbe
rifiutare l'emissione. La mancia vive su ``CheckoutModel/tip`` e non dentro
``CheckoutSession`` proprio per questo — la sessione è ciò da cui si costruisce il
documento, e ciò che non deve finire su un documento non deve stare lì.

## Topics

### Applicare le rettifiche

- ``CheckoutModel/applyDiscount(_:reason:)``
- ``CheckoutModel/maximumApplicableDiscount``
- ``CheckoutModel/recordTip(_:)``
- ``CheckoutModel/tip``
- ``CheckoutModel/supportsCashierAdjustments``

### Il conto scontato

- ``Bill/discountCents``
- ``Bill/discount``
- ``Bill/grossTotal``
- ``Bill/total``

### Persistenza

- ``CheckoutCashierAdjustmentDataStore``
