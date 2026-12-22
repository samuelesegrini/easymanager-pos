-- 00049: la versione dell'app che questo database pretende.
--
-- Le migrazioni si applicano al database in un colpo solo, gli iPad si
-- aggiornano uno alla volta: in mezzo c'e' un iPad che parla con un database
-- che non conosce, e finora lo scopriva chi stava servendo, da un errore.
--
-- Il numero lo cambia una migrazione e nessun altro: chi scrive una migrazione
-- che l'app vecchia non regge aggiunge
--
--   update app_requirements set minimum_version = '0.8.0';
--
-- e l'app, che legge questa riga all'avvio e a ogni PIN, avvisa.
create table app_requirements (
  id boolean primary key default true check (id),
  minimum_version text not null check (minimum_version ~ '^\d+\.\d+\.\d+$')
);
-- La 0.7.0: il registro delle azioni di questa versione contiene voci (00050)
-- che le app precedenti non sanno leggere.
insert into app_requirements (minimum_version) values ('0.7.0');

alter table app_requirements enable row level security;
revoke all on table app_requirements from anon, authenticated;
grant select on app_requirements to authenticated;
create policy read_app_requirements on app_requirements for select to authenticated using (true);
