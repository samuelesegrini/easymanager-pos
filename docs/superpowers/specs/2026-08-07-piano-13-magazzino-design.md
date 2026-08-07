# Piano 13 — Il magazzino che dice la verità

**Stato:** design leggero, 7 agosto 2026.
**Origine:** audit del 6 agosto, §A5 e §D3 (priorità 1 e 6).

## Il problema, in una riga

Il magazzino oggi registra quantità e non sa cosa valgono, dichiara scadenze
che non esistono più, e ha un motore di scarico automatico che **nessuno può
accendere**.

## Le cinque cose

### 1. Le ricette si scrivono (§A5)

`recipe_items` e il trigger `apply_recipe_scarico` esistono dal Piano 6.
Cercando `recipe_items` in tutto lo Swift si trovano **due commenti e nessuna
query**: lo scarico automatico non si attiva mai in un'installazione vera. Il
motore c'è, manca il volante.

Va nella scheda del piatto, dove l'admin è già quando pensa a quel piatto.

### 2. Il costo sta sui movimenti, non sull'anagrafica

Il costo di un prodotto cambia a ogni acquisto. Metterlo su `products`
significa che l'ultimo prezzo riscrive la storia, e un piatto costato il mese
scorso viene ricostato con il prezzo di oggi. Sul movimento è **un fatto
accaduto**: quel carico è costato quello.

`stock_movements.unit_cost_cents`, nullable — i movimenti già scritti non hanno
un costo e inventarglielo sarebbe peggio che ammetterlo.

### 3. Una sola FIFO serve due cose

Il residuo per lotto — carichi dal più vecchio, meno il consumato — risolve due
difetti con lo stesso calcolo:

- **Le scadenze smettono di mentire.** Oggi `expiring_lots` mostra i carichi
  con la quantità **caricata**, per sempre: dieci chili presi tre mesi fa e
  finiti da tempo risultano ancora dieci chili in scadenza. Una schermata di
  alert di cui non ci si fida è peggio che non averla.
- **Il magazzino prende un valore.** Il costo corrente di un prodotto è la
  media ponderata dei lotti **che ci sono ancora**, non di quelli comprati in
  una finestra arbitraria di giorni. È anche la risposta a «quanto vale il mio
  magazzino», che il titolare non ha mai avuto.

### 4. Il food cost non finge

`dish_cost` unisce `recipe_items` e il costo corrente. Torna **anche** quanti
ingredienti hanno un prezzo e quanti no: la UI dice «3 ingredienti su 7 senza
prezzo», mai una percentuale inventata su dati parziali. Un food cost finto è
peggio di nessun food cost, perché sulle percentuali si prendono decisioni.

### 5. La cucina registra lo spreco

`record_movement` richiede `admin`: la cucina, **dove lo spreco accade**, non
può registrarlo. O il titolare passa a segnare le rotture, o non si segnano.
Si apre il solo `scarico` al ruolo cucina; carico e rettifica restano admin,
perché quelli toccano il valore.

## Fuori scope, dichiarato

- **Le varianti nelle ricette** (`apply_recipe_scarico` scarica uguale per
  «porzione doppia»). Vero, ma accademico finché le ricette non esistono: si
  fa quando ci sono ricette vere da cui misurare lo scarto.
- **Fornitori e ordini d'acquisto.** È un altro prodotto.

## In più, perché tocca gli stessi file

`@AliquotaIVA` su `MenuItem.vatRate`. Il doc comment dice che scriverla come
frazione «è già successo due volte», e l'effetto è che ogni piatto cade sul
reparto fiscale di default e **lo scontrino esce sbagliato**. Nessuna aliquota
italiana sta fra 0 e 1: un wrapper che rifiuta quella fascia in decodifica
trasforma «è già successo due volte» in «non può succedere».

I 23 call site continuano a vedere un `Double`.

## Come si verifica

- Harness DB sul residuo FIFO, sul costo medio e sul confine di ruolo.
- Un carico, un consumo parziale, e la scadenza che mostra il **residuo**.
- Un piatto con un ingrediente senza prezzo: il food cost dice quanti mancano.
- `@AliquotaIVA` rifiuta `0.10` e accetta `10.0`, `4.0`, `22.0`.
