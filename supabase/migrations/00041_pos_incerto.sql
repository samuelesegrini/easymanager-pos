-- Il pagamento con carta che non si sa com'e' andato (0.5).
--
-- Quando l'importo parte dalla cassa verso il POS, fra l'invio e la risposta
-- puo' cadere tutto: la rete, l'app, l'iPad. Il cliente intanto puo' aver
-- pagato. Trattare quel silenzio come un rifiuto significa ripassare la carta,
-- cioe' addebitarla due volte.
--
-- Ogni tentativo si scrive QUI PRIMA di toccare il terminale, e resta aperto
-- finche' qualcuno non sa dire com'e' finito. Sta nel database e non nell'app
-- perche' deve sopravvivere a un iPad spento e farsi vedere da quello accanto.
create table pos_attempts (
  id uuid primary key,
  order_id uuid not null references orders (id) on delete restrict,
  amount_cents int not null check (amount_cents > 0),
  -- L'identita' del terminale come la conosce il driver, non la riga di
  -- `devices`: cambiare nome o cancellare il dispositivo non cambia la storia.
  terminal text not null check (terminal <> ''),
  status text not null default 'in_corso' check (status in (
    'in_corso',      -- mandato, si aspetta il cliente
    'incerto',       -- la risposta non e' arrivata, o e' arrivata e non si e' registrata
    'approvato', 'negato', 'annullato',
    'non_inviato',   -- il terminale non ha mai ricevuto l'importo
    'non_pagato'     -- verificato da una persona: il cliente non ha pagato
  )),
  reference text,
  detail text,
  payment_id uuid references payments (id) on delete set null,
  staff_id uuid references staff (id),
  station_user_id uuid,
  started_at timestamptz not null default now(),
  closed_at timestamptz,
  closed_by uuid references staff (id)
);
create index pos_attempts_by_order on pos_attempts (order_id, started_at desc);
-- Un terminale ricorda solo l'ultima operazione: un secondo pagamento
-- cancellerebbe l'unica prova di com'e' andato il primo.
create unique index pos_attempts_one_open_per_terminal
  on pos_attempts (terminal) where status in ('in_corso', 'incerto');
create unique index pos_attempts_one_open_per_order
  on pos_attempts (order_id) where status in ('in_corso', 'incerto');

alter table pos_attempts enable row level security;
revoke all on table pos_attempts from anon, authenticated;
grant select on pos_attempts to authenticated;
create policy read_pos_attempts on pos_attempts for select to authenticated using (true);

alter table action_log drop constraint action_log_action_check;
alter table action_log add constraint action_log_action_check check (action in (
  'turno_aperto', 'turno_chiuso', 'pin_errato', 'annullamento', 'sconto',
  'reso', 'prezzo_libero', 'cambio_listino', 'riscatto_punti', 'sospeso',
  'storno', 'spostamento', 'unione',
  'pos_incerto', 'pos_verificato', 'preconto', 'cassetto', 'cassa_aperta',
  'movimento_cassa', 'cassa_chiusa', 'emergenza_fiscale', 'regolarizzazione'));

-- Annota il tentativo prima di mandare l'importo al terminale. Rifiuta:
--   23514  il conto non si puo' incassare, o l'importo supera il residuo;
--   55006  c'e' gia' un pagamento da verificare, su questo conto o su questo
--          terminale: il messaggio dice dove.
create or replace function begin_pos_attempt(
  p_id uuid, p_order_id uuid, p_amount_cents int, p_terminal text, p_staff_id uuid)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_staff uuid;
  v_ordine orders;
  v_residuo bigint;
  v_dove text;
begin
  if not interno.puo_incassare() then
    raise exception 'ruolo non autorizzato a incassare' using errcode = '42501';
  end if;
  v_staff := interno.chi_agisce('cassiere', p_staff_id);

  select * into v_ordine from orders where id = p_order_id for update;
  if not found or not (v_ordine.status = 'aperto'
                       or (v_ordine.status = 'chiuso' and v_ordine.settled_customer_id is not null)) then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;
  -- Lo stesso identificativo due volte e' la stessa richiesta ripetuta.
  if exists (select 1 from pos_attempts where id = p_id and order_id = p_order_id
                                          and status = 'in_corso') then
    return;
  end if;
  select coalesce(sum(unit_price_cents::bigint * quantity), 0)
         + v_ordine.covers::bigint * v_ordine.cover_charge_cents - v_ordine.discount_cents
         - coalesce((select sum(amount_cents::bigint) from payments where order_id = p_order_id), 0)
    into v_residuo from order_lines where order_id = p_order_id;
  if p_amount_cents is null or p_amount_cents <= 0 or p_amount_cents > v_residuo then
    raise exception 'importo non valido' using errcode = '23514';
  end if;

  select coalesce(t.name, 'un altro conto') into v_dove
    from pos_attempts a join orders o on o.id = a.order_id
    left join tables t on t.id = o.table_id
   where a.status in ('in_corso', 'incerto')
     and (a.terminal = p_terminal or a.order_id = p_order_id) limit 1;
  if found then
    raise exception 'pagamento con carta da verificare: %', v_dove using errcode = '55006';
  end if;
  begin
    insert into pos_attempts (id, order_id, amount_cents, terminal, staff_id, station_user_id)
      values (p_id, p_order_id, p_amount_cents, p_terminal, v_staff, auth.uid());
  exception when unique_violation then
    raise exception 'pagamento con carta da verificare' using errcode = '55006';
  end;
end;
$$;

-- Scrive com'e' finito un tentativo. `approvato` registra anche l'incasso, nella
-- stessa transazione: o si sanno tutte e due le cose o nessuna. Ripetere la
-- stessa chiusura restituisce lo stesso incasso.
--
-- L'approvazione del terminale vince anche su un «non pagato» dichiarato da una
-- persona: i soldi sono arrivati, e una dichiarazione non li restituisce.
create or replace function close_pos_attempt(
  p_id uuid, p_status text, p_reference text, p_detail text, p_staff_id uuid, p_customer_id uuid)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_staff uuid;
  v_ordine uuid;
  v_t pos_attempts;
  v_rif text := nullif(btrim(coalesce(p_reference, '')), '');
begin
  if not interno.puo_incassare() then
    raise exception 'ruolo non autorizzato a incassare' using errcode = '42501';
  end if;
  v_staff := interno.chi_agisce('cassiere', p_staff_id);
  if p_status is null or p_status not in
     ('incerto', 'approvato', 'negato', 'annullato', 'non_inviato', 'non_pagato') then
    raise exception 'esito non valido' using errcode = '23514';
  end if;

  -- Prima l'ordine e poi il tentativo, come fa l'incasso.
  select order_id into v_ordine from pos_attempts where id = p_id;
  if not found then
    raise exception 'tentativo inesistente' using errcode = '23514';
  end if;
  perform 1 from orders where id = v_ordine for update;
  select * into v_t from pos_attempts where id = p_id for update;

  if v_t.status = 'approvato' then
    return v_t.payment_id;
  end if;
  if v_t.closed_at is not null and p_status <> 'approvato' then
    return null;   -- gia' chiuso: una risposta tardiva non lo riapre
  end if;
  -- Un pagamento di cui si conosce l'approvazione non diventa «non pagato» per
  -- distrazione: serve dire perche' (lo storno fatto sul terminale).
  if v_t.reference is not null and p_status in ('negato', 'annullato', 'non_inviato') then
    raise exception 'il terminale ha approvato questo pagamento' using errcode = '23514';
  end if;

  if p_status = 'incerto' then
    update pos_attempts
       set status = 'incerto', reference = coalesce(v_rif, reference), detail = p_detail
     where id = p_id;
    if v_t.status = 'in_corso' then
      perform interno.registra('pos_incerto', v_staff, v_ordine, v_t.amount_cents,
        jsonb_build_object('tentativo', p_id, 'riferimento', v_rif, 'dettaglio', p_detail));
    end if;
    return null;
  end if;

  if p_status = 'approvato' and v_rif is not null and exists (
       select 1 from pos_attempts
        where terminal = v_t.terminal and reference = v_rif and status = 'approvato'
          and started_at > now() - interval '1 day') then
    raise exception 'questa operazione del POS e gia registrata' using errcode = '23505';
  end if;

  -- Prima si chiude il tentativo: finche' e' aperto il conto e' fermo, e
  -- nemmeno questo incasso passerebbe.
  update pos_attempts
     set status = p_status, reference = coalesce(v_rif, reference), detail = p_detail,
         closed_at = now(), closed_by = v_staff
   where id = p_id;
  if v_t.status = 'incerto' or v_t.closed_at is not null then
    perform interno.registra('pos_verificato', v_staff, v_ordine, v_t.amount_cents,
      jsonb_build_object('tentativo', p_id, 'esito', p_status,
                         'riferimento', coalesce(v_rif, v_t.reference), 'dettaglio', p_detail));
  end if;
  if p_status <> 'approvato' then
    return null;
  end if;
  v_t.payment_id := interno.record_payment(v_ordine, 'pos', v_t.amount_cents,
    coalesce(v_rif, v_t.reference), null, v_staff, p_customer_id);
  update pos_attempts set payment_id = v_t.payment_id where id = p_id;
  return v_t.payment_id;
end;
$$;

revoke execute on function begin_pos_attempt(uuid, uuid, int, text, uuid) from public, anon;
revoke execute on function close_pos_attempt(uuid, text, text, text, uuid, uuid) from public, anon;
grant execute on function begin_pos_attempt(uuid, uuid, int, text, uuid) to authenticated;
grant execute on function close_pos_attempt(uuid, text, text, text, uuid, uuid) to authenticated;

-- Con una carta in ballo il conto e' fermo per tutti, non solo per l'iPad che
-- ha mandato l'importo: un contante preso alla cassa accanto, una riga
-- stornata o uno sconto cambierebbero il dovuto sotto un addebito gia' partito.
-- Aggiungere piatti resta possibile: il dovuto puo' solo crescere.
create or replace function interno.ferma_se_carta_in_ballo()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_ordine uuid;
begin
  if tg_table_name = 'orders' then
    v_ordine := old.id;
  elsif tg_table_name = 'payments' then
    v_ordine := new.order_id;
  else
    v_ordine := old.order_id;
  end if;
  if exists (select 1 from pos_attempts
              where order_id = v_ordine and status in ('in_corso', 'incerto')) then
    raise exception 'c''e un pagamento con carta da verificare su questo conto'
      using errcode = '55006';
  end if;
  return coalesce(new, old);
end;
$$;
revoke all on function interno.ferma_se_carta_in_ballo() from public, anon, authenticated;

create trigger payments_card_pending before insert on payments
  for each row execute function interno.ferma_se_carta_in_ballo();
create trigger orders_card_pending before update of status, discount_cents, covers on orders
  for each row when (old.status is distinct from new.status
                     or old.discount_cents is distinct from new.discount_cents
                     or old.covers > new.covers)
  execute function interno.ferma_se_carta_in_ballo();
create trigger order_lines_card_pending_delete before delete on order_lines
  for each row execute function interno.ferma_se_carta_in_ballo();
create trigger order_lines_card_pending_update before update of quantity, order_id on order_lines
  for each row when (new.quantity < old.quantity or new.order_id is distinct from old.order_id)
  execute function interno.ferma_se_carta_in_ballo();
