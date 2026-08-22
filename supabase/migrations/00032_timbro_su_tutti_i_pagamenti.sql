-- Il timbro fiscale arrivava a una riga di pagamento sola.
--
-- `stamp_fiscal_document` (00007) chiudeva con `order by created_at desc limit 1`:
-- su un conto pagato in split — contanti piu' carta, o carta piu' buono pasto —
-- il numero di documento finiva sull'ultimo pagamento e gli altri restavano con
-- `fiscal_document` nullo. Un solo pagamento per conto e' l'eccezione in un
-- ristorante, non la regola, quindi il dato nasceva incompleto quasi sempre.
--
-- Il costo non si vede in cassa: lo scontrino esce giusto, il conto si chiude, e
-- il totale battuto pareggia. Si vede quando qualcuno prova a riconciliare gli
-- incassi coi documenti fiscali passando per `payments.fiscal_document`, e trova
-- meno incasso di quello registrato.
--
-- La condizione `fiscal_document is null` non e' un dettaglio difensivo: e' cio'
-- che tiene in piedi i sospesi. Un conto lasciato in sospeso riceve lo scontrino
-- col non riscosso il giorno del pasto — e i pagamenti di quel giorno ne portano
-- il numero — e poi, alla riscossione, un documento di saldo. Senza il filtro, il
-- secondo timbro sovrascriverebbe il primo e la vendita perderebbe il documento
-- che l'aveva registrata.
create or replace function stamp_fiscal_document(p_order_id uuid, p_document text)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  update payments set fiscal_document = p_document
   where order_id = p_order_id
     and fiscal_document is null;
end;
$$;
revoke execute on function stamp_fiscal_document(uuid,text) from public, anon;
grant execute on function stamp_fiscal_document(uuid,text) to authenticated;
