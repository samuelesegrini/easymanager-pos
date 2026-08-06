-- La giornata fiscale e' quella di Roma, anche per il database.
--
-- `fiscal_documents.doc_date` nasceva con `default current_date`, che e' la data
-- **nel fuso della sessione**. Le sessioni di PostgREST girano in UTC, quindi:
--
--   ore 22:02 UTC del 6 agosto = ore 00:02 del 7 agosto a Roma
--   current_date -> 2026-08-06        FiscalDocument.day() -> 2026-08-07
--
-- Il client, che la giornata fiscale la calcola giusta (Europe/Rome, come
-- vuole la legge), chiedeva i documenti del 7 e non trovava quello appena
-- emesso, timbrato 6. Verificato il 2026-08-06 alle 22:02 UTC: il test
-- d'integrazione `settlingLeavesADocumentInTheFiscalRegister` e' rosso
-- **solo** dentro quella finestra.
--
-- La finestra e' fra mezzanotte e le 02:00 di Roma (l'01:00 d'inverno): cioe'
-- esattamente l'ora in cui un ristorante chiude e batte gli ultimi scontrini.
-- In quella fascia il registro documenti risultava vuoto e il pulsante
-- «Verifica invio» avrebbe timbrato l'esito sul giorno sbagliato.
--
-- Non e' una regressione recente: c'e' dalla 00020. Non si era mai vista
-- perche' nessuno aveva eseguito la suite dopo mezzanotte.

-- La giornata fiscale corrente, in un posto solo.
--
-- Esiste come funzione e non come espressione ripetuta perche' e' una regola di
-- dominio — «il giorno fiscale del locale finisce a mezzanotte di Roma» — e le
-- regole di dominio in questo progetto stanno in un punto, non copiate.
--
-- `stable` e non `immutable`: dipende da now(). Va bene come default di colonna.
create or replace function giornata_fiscale()
returns date language sql stable
set search_path = public, pg_temp as $$
  select (now() at time zone 'Europe/Rome')::date
$$;
comment on function giornata_fiscale() is
  'La giornata fiscale corrente nel fuso del locale (Europe/Rome), non in quello della sessione.';

-- Una funzione nasce con EXECUTE a PUBLIC, che comprende anon: si revoca prima
-- e si concede dopo, come ogni altra funzione di questo schema. Non e' un
-- rischio grosso — restituisce una data — ma la convenzione o vale sempre o non
-- e' una convenzione.
revoke execute on function giornata_fiscale() from public, anon;
grant execute on function giornata_fiscale() to authenticated;

alter table fiscal_documents
  alter column doc_date set default giornata_fiscale();

-- Le righe gia' scritte non si toccano: rietichettare a posteriori la giornata
-- fiscale di un documento emesso significherebbe riscrivere un registro
-- fiscale, che e' esattamente cio' che non si fa. Le righe eventualmente
-- timbrate nella finestra sbagliata restano come sono, con il loro giorno.
