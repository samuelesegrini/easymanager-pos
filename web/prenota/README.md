# La pagina di prenotazione

Pagina statica, senza dipendenze e senza passo di build. Chiede tutto alla
funzione `prenota` e non contiene chiavi. Come si pubblica:
[`docs/produzione/prenotazioni-online.md`](../../docs/produzione/prenotazioni-online.md).

- `config.js`: l'indirizzo della funzione, l'unica cosa da cambiare.
- `testi.js`: le parole, in italiano e in inglese, informativa compresa.
- `_headers`: le intestazioni di sicurezza, lette da Cloudflare Pages e Netlify.
