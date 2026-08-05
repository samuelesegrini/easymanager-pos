-- I buoni pasto (ticket restaurant), che il titolare ha detto che il locale
-- accetta (decisione del 2026-08-03).
--
-- Un metodo di pagamento a se': non contante (non danno resto) e non elettronico
-- (li si incassa dall'emittente, non dal circuito). Tenerli sotto 'altro' — che
-- il layer fiscale mappa su «non riscosso» — avrebbe voluto dire non poterli mai
-- contare, ed e' proprio contarli che serve quando si manda la distinta
-- all'emittente per farseli pagare.
--
-- Il nome del vincolo generato da Postgres per un check inline su colonna e'
-- <tabella>_<colonna>_check: qui e' `payments_method_check`, creato dalla 00007.
alter table payments drop constraint payments_method_check;
alter table payments add constraint payments_method_check
  check (method in ('contanti','pos','altro','buono_pasto'));
