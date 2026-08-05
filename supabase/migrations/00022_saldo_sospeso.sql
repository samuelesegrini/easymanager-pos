-- Il documento di saldo di un corrispettivo non riscosso.
--
-- CORREZIONE a una scelta sbagliata del piano. Il Piano 10 dava per buono che
-- il saldo di un sospeso non emettesse niente, «perche' e' una riscossione di
-- corrispettivo gia' registrato, non una vendita nuova». Per una cessione di
-- beni sarebbe vero. Per una PRESTAZIONE DI SERVIZI no, e la somministrazione
-- di alimenti e bevande e' una prestazione di servizi (art. 3 c. 2 n. 4 DPR
-- 633/72): il momento impositivo IVA e' il pagamento, non il consumo.
--
-- Circolare AdE 3/E del 21/02/2020: al momento del pagamento va generato un
-- nuovo documento commerciale che richiama gli elementi identificativi del
-- precedente. Sono due documenti per la stessa operazione, ed e' voluto: il
-- primo registra l'operazione, il secondo il momento impositivo.
--
-- Il tipo e' distinto da 'scontrino' apposta. Sommare i totali dei documenti
-- darebbe il doppio del venduto se i due si confondessero, e chi guarda il
-- registro deve vedere che quel saldo non e' una seconda vendita.
-- (L'incasso di giornata non ne risente: dalla 00020 conta i pagamenti, non i
-- documenti.)

alter table fiscal_documents drop constraint fiscal_documents_kind_check;
alter table fiscal_documents add constraint fiscal_documents_kind_check
  check (kind in ('scontrino','reso','preconto','saldo_sospeso'));

-- Come il reso, un saldo senza il documento che richiama non sta in piedi: e'
-- proprio il richiamo a renderlo il secondo atto della stessa operazione.
alter table fiscal_documents drop constraint fiscal_documents_reso_ha_un_padre;
alter table fiscal_documents add constraint fiscal_documents_richiamo_obbligatorio
  check (kind not in ('reso','saldo_sospeso') or parent_document_id is not null);
