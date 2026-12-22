-- Più dispositivi possibili (0.8).
--
-- Una marca non basta più a dire come si parla con un apparecchio: la stessa
-- stampante esiste da 58 e da 80 mm, in rete e in Bluetooth. Quello che cambia
-- fra due modelli sta qui; quello che cambia fra due protocolli sta nei driver.
alter table devices
  -- Il modello scelto nell'elenco dell'app. Serve a mostrarlo, non a pilotarlo.
  add column model text check (model <> '' and length(model) <= 60),
  -- In Bluetooth `host` è il nome con cui la stampante si annuncia: il suo
  -- identificativo cambia da un iPad all'altro.
  add column connection text not null default 'rete' check (connection in ('rete', 'bluetooth')),
  -- Quanti caratteri stanno su una riga.
  add column paper_columns int check (paper_columns between 24 and 64),
  add column character_set text check (character_set in ('pc858', 'ascii')),
  -- La matricola di una RT Custom: è anche la password della sua pagina.
  add column serial_number text check (serial_number ~ '^[A-Za-z0-9]{1,20}$'),
  -- Il codice del pagamento elettronico programmato nella RT, dove cambia
  -- da un apparecchio all'altro.
  add column card_payment_code int check (card_payment_code between 1 and 99);
alter table devices add constraint devices_bluetooth_printer
  check (connection = 'rete' or kind = 'receipt_printer');

-- I pagamenti che passano da un servizio in rete (SumUp, Stripe, Satispay).
--
-- Le chiavi del locale stanno nella funzione `pagamenti` e mai sull'iPad: chi
-- le legge può incassare e rimborsare a nome del locale.
--
-- La riga nasce da un tentativo già aperto in `pos_attempts`, e gli somiglia
-- in tutto: un solo invio per tentativo, con l'importo che il conto ha già
-- controllato. Da un iPad non si può chiedere un importo qualunque.
create table cloud_payments (
  attempt_id uuid primary key references pos_attempts (id) on delete restrict,
  device_id uuid not null,
  provider text not null check (provider in ('sumup', 'stripe', 'satispay')),
  -- Il lettore a cui è andato l'importo. Satispay non ne ha: si mostra un QR.
  reader text not null,
  amount_cents int not null check (amount_cents > 0),
  -- Come il servizio chiama questo pagamento. Senza, non lo si può più cercare.
  provider_reference text,
  status text not null default 'in_corso' check (status in (
    'in_corso', 'incerto', 'approvato', 'negato', 'annullato', 'non_inviato')),
  -- Il codice che finisce sul pagamento quando è approvato.
  receipt_reference text,
  detail text,
  created_at timestamptz not null default now(),
  cancel_requested_at timestamptz
);
create index cloud_payments_by_device on cloud_payments (device_id, created_at desc);
alter table cloud_payments enable row level security;
revoke all on table cloud_payments from anon, authenticated;
grant select, insert, update on table cloud_payments to service_role;

-- L'identità del terminale come la scrive il driver dell'app in `pos_attempts`.
create or replace function interno.terminale_online(p_device_id uuid)
returns text language sql immutable set search_path = '' as $$
  select 'online:' || p_device_id::text
$$;
revoke all on function interno.terminale_online(uuid) from public, anon, authenticated;

-- Prenota l'invio dell'importo. La chiama la funzione `pagamenti` con il token
-- della postazione, prima di toccare il servizio. Rifiuta:
--   23514  dispositivo non in servizio, o nessun pagamento aperto da mandargli;
--   55006  l'importo di questo tentativo è già partito.
create or replace function begin_cloud_payment(p_device_id uuid)
returns cloud_payments language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_dispositivo devices;
  v_tentativo pos_attempts;
  v_riga cloud_payments;
begin
  if not interno.puo_incassare() then
    raise exception 'ruolo non autorizzato a incassare' using errcode = '42501';
  end if;
  select * into v_dispositivo from devices
   where id = p_device_id and active and kind = 'payment_terminal'
     and driver in ('sumup', 'stripe', 'satispay');
  if not found then
    raise exception 'dispositivo di pagamento non in servizio' using errcode = '23514';
  end if;
  select * into v_tentativo from pos_attempts
   where terminal = interno.terminale_online(p_device_id) and status = 'in_corso'
   for update;
  if not found then
    raise exception 'nessun pagamento da mandare a questo dispositivo' using errcode = '23514';
  end if;
  begin
    insert into cloud_payments (attempt_id, device_id, provider, reader, amount_cents)
      values (v_tentativo.id, p_device_id, v_dispositivo.driver, v_dispositivo.host,
              v_tentativo.amount_cents)
      returning * into v_riga;
  exception when unique_violation then
    raise exception 'importo già mandato' using errcode = '55006';
  end;
  return v_riga;
end;
$$;

-- L'ultimo pagamento mandato a un dispositivo, o niente.
create or replace function last_cloud_payment(p_device_id uuid)
returns setof cloud_payments language plpgsql stable security definer
set search_path = public, pg_temp as $$
begin
  if not interno.puo_incassare() then
    raise exception 'ruolo non autorizzato a incassare' using errcode = '42501';
  end if;
  return query select * from cloud_payments
    where device_id = p_device_id order by created_at desc limit 1;
end;
$$;

revoke execute on function begin_cloud_payment(uuid) from public, anon;
revoke execute on function last_cloud_payment(uuid) from public, anon;
grant execute on function begin_cloud_payment(uuid) to authenticated;
grant execute on function last_cloud_payment(uuid) to authenticated;
