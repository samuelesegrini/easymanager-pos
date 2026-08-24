# ``EMDesignSystem``

I componenti SwiftUI condivisi, pensati per l'uso rapido durante il servizio.

## Panoramica

`EMDesignSystem` raccoglie gli elementi di interfaccia che ricorrono in tutta
l'app, tarati sul contesto della sala: bersagli grandi, alto contrasto, niente
gesti fini. I componenti sono senza stato — lo stato lo tiene chi li usa — così
restano riutilizzabili e semplici da mettere in preview.

Oltre ai componenti, il pacchetto tiene due vocabolari che l'app e i pacchetti
di funzionalità condividono:

- **Lo stato di una cosa**, in ``EMStatus`` e nei suoi ruoli: la stessa
  situazione si disegna allo stesso modo in sala, in cucina e in cassa.
- **Come un fallimento si dice**, in ``FallimentoLeggibile``: è la seam fra un
  errore tipizzato e la frase che legge chi sta lavorando.

## Topics

### Componenti

- ``EMButton``
- ``PinPadView``
- ``EMNotice``
- ``EMStatusBadge``
- ``EMMoneyText``

### Avvisi

- ``EMNoticeState``
- ``EMNoticeKind``
- ``EMNoticeAction``

### Fallimenti che si possono mostrare

Il percorso che porta un errore sullo schermo è un'interfaccia, non una
convenzione: chi conforma ``FallimentoLeggibile`` sa dirsi, e ``EMNoticeState``
accetta lui invece di una `String`.

- ``FallimentoLeggibile``
- ``EsitoDiPersistenza``

### Stato e colore

- ``EMStatus``
- ``EMStatusRole``
- ``EMStatusShape``
- ``VocabolarioDiStato``
- ``EMPalette``
- ``EMColorToken``

### Suono e vibrazione

- ``EMChime``
- ``EMFeedbackOccasion``
- ``EMFeedbackSettings``

### Misure e bersagli

- ``EMTheme``
- ``EMTapTarget``

### Formati

- ``EMMoneyFormat``
