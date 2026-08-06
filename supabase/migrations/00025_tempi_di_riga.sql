-- Quando una riga di comanda cambia stato, e non solo che stato ha.
--
-- Oggi `order_lines` ha `created_at` e uno `status` testuale: il passe aggiorna
-- lo stato senza registrare *quando*. Conseguenza: il tempo medio di
-- preparazione non e' calcolabile — non «e' difficile», proprio non c'e' il
-- dato — e l'escalation cromatica del Kitchen Display misura l'eta' della riga,
-- non l'attesa reale.
--
-- Questa migrazione arriva da sola, prima delle schermate che leggeranno questi
-- numeri, per una ragione sola: un tempo non registrato oggi non si recupera
-- domani. Da adesso lo storico si accumula; chi costruira' i report lo trovera'
-- gia' fatto.
--
-- Nessuna modifica al client. Il Kitchen Display continua a mandare la stessa
-- `update order_lines set status = ...` di sempre.

alter table order_lines
  add column started_at timestamptz,
  add column ready_at   timestamptz,
  add column served_at  timestamptz;

comment on column order_lines.started_at is
  'Quando la cucina ha preso in carico la riga. Nullo se il passe e'' saltato direttamente a pronta.';
comment on column order_lines.ready_at is
  'Quando la riga e'' stata dichiarata pronta al passe.';
comment on column order_lines.served_at is
  'Quando la riga e'' stata portata al tavolo.';

-- Le colonne NON sono scrivibili dai client: la grant della 00003 e' per
-- colonna (`grant update (status)`), e aggiungere colonne non la allarga. Le
-- timbra solo il trigger qui sotto, che gira dentro la stessa transazione
-- dell'update di stato. Detto altrimenti: un iPad non puo' dichiarare di aver
-- servito un piatto tre minuti prima di quando l'ha servito.

-- Timbra l'istante del passaggio di stato, una volta sola.
--
-- Idempotente per costruzione (`is null`): un secondo tap sullo stesso stato —
-- due camerieri sullo stesso piatto, un retry della coda offline — non riscrive
-- il primo istante, che e' quello vero.
--
-- Gli stati si possono saltare: dalla riga inviata si va a `pronta` senza
-- passare da `in_preparazione` tutte le volte che la cucina non usa il primo
-- tap. In quel caso `started_at` resta nullo, ed e' l'unica risposta onesta:
-- non lo sappiamo. Chi calcola i tempi usera' `ready_at - created_at` come
-- durata complessiva, e `ready_at - started_at` solo dove il dato c'e'.
--
-- security invoker: non serve alcun privilegio in piu' di quelli di chi fa
-- l'update, perche' il trigger scrive solo dentro NEW, prima della scrittura.
create or replace function stamp_line_status()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
begin
  if new.status is not distinct from old.status then
    return new;
  end if;
  if new.status = 'in_preparazione' and new.started_at is null then
    new.started_at := now();
  end if;
  if new.status = 'pronta' and new.ready_at is null then
    new.ready_at := now();
  end if;
  if new.status = 'servita' and new.served_at is null then
    new.served_at := now();
  end if;
  return new;
end;
$$;
revoke execute on function stamp_line_status() from public, anon, authenticated;

create trigger order_lines_stamp_status
  before update on order_lines
  for each row execute function stamp_line_status();
