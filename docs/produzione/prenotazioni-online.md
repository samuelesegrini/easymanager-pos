# La pagina di prenotazione

**In sospeso: arriva con la 2.0.** Database, funzione e pagina sono provati in
locale; non è mai stata pubblicata su un dominio vero.

La pagina sta in `web/prenota`, è statica e chiede tutto alla funzione `prenota`.
Supabase non serve HTML senza un dominio personalizzato a pagamento, quindi la
pagina va su un altro servizio. Cloudflare Pages ha un piano gratuito che non
esclude l'uso commerciale; quelli di GitHub Pages e Vercel lo escludono.

1. `supabase db push`, poi `supabase functions deploy prenota`.
2. In `web/prenota/config.js` l'indirizzo della funzione del progetto.
3. Si pubblica la cartella `web/prenota` così com'è, senza passo di build.
4. Nell'app, **Agenda → Orari e pagina**: nome, telefono, orari, poi l'interruttore.

L'informativa in `testi.js` va fatta leggere a chi segue la privacy del locale.

Che cosa non fa: non manda messaggi (il cliente tiene il link), non assegna il
tavolo, non conta chi è seduto senza prenotazione. Contro le raffiche ci sono un
limite per numero di telefono e uno per rete, non un captcha.
