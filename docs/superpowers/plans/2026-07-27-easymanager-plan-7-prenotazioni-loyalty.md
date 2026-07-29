# Prenotazioni + Loyalty (Piano 7) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build `Reservations` (agenda del giorno, doppia prenotazione impossibile *alla fonte*, badge «prenotato» sulla mappa di sala, arrivo/no-show) e `Loyalty` (clienti con tessera QR, punti che maturano sugli incassi, riscatto come sconto alla cassa).

**Architecture:** Due feature indipendenti che condividono un aggancio: il cliente loyalty è opzionale su una prenotazione e su un pagamento (`payments.customer_id` è già predisposto dal Piano 5). L'anti-sovrapposizione non è un controllo applicativo ma un **vincolo di esclusione Postgres** (`btree_gist`): due iPad in corsa non possono creare la stessa doppia prenotazione, il database la rifiuta. I punti seguono la filosofia già usata per le giacenze (Piano 6): **non un contatore ma un registro** (`loyalty_movements`) con la somma esposta da una vista, così il saldo non può disallinearsi. I punti maturano da un trigger su `payments`, quindi valgono per ogni canale d'incasso. Il riscatto entra nel conto come pagamento di metodo `altro`, che il Piano 5 mappa già sul fiscale `nonRiscosso`: lo sconto risulta corretto sullo scontrino senza toccare il layer fiscale.

**Tech Stack:** Swift 6 / SwiftUI, Swift Testing, supabase-swift (PostgREST), Postgres + `btree_gist`, `EMHardwareKit.BarcodeSource` (fotocamera VisionKit già in app dal Piano 6).

## Global Constraints

- **Packages target `[.iOS("27.0"), .macOS("27.0")]`**, `defaultLocalization: "it"`; Swift 6 strict concurrency. `Reservations` e `Loyalty` dipendono solo da `EMCore` + `EMDesignSystem`: **non si importano fra loro** né importano `Checkout`; l'app è l'unico compositore (spec §4).
- **Il denaro è `EMHardwareKit.Money`** (centesimi interi). Lo sconto da riscatto si calcola in centesimi interi: `punti × point_value_cents`. Mai virgola mobile.
- **L'anti-sovrapposizione vive nel database** (spec §5 flusso 5: «l'agenda blocca le sovrapposizioni alla fonte»). Un controllo lato client è solo cortesia UX, mai la difesa.
- **Le estensioni stanno nello schema `extensions`**, non in `public` — la review di sicurezza del Piano 1 le ha spostate apposta. Vedi Task 1 Step 3 per il `search_path` necessario al DDL del vincolo.
- **Lingua di dominio italiana** (`prenotazione`, `coperti`, `arrivata`, `no show`, `tessera`, `punti`, `riscatto`).
- **Test Swift Testing**; suite di integrazione gated su `EM_IT`, `@Suite(.enabled(if: integrationEnabled), .serialized)`. Login: `cassa@dev.local` (prenotazioni/loyalty alla cassa) e `admin@dev.local`, password `dev-password`. Seed: tavoli `1`–`4`,`D1`,`D2`, staff `Mario`, piatto `Margherita`.
- **Gli harness DB sono bash** via `docker exec -i "$CONTAINER" psql`, avvolti in `begin; … rollback;`, con `set_config('request.jwt.claims', …)` + `set local role authenticated`. `psql` non è sull'host.
- **Docker si spegne da solo**: se i test danno `Could not connect to … 54321`, riavviare Docker, poi `supabase start`. Se si tocca `seed.sql` serve `supabase db reset`, altrimenti basta `supabase migration up`.

---

### Task 1: Schema prenotazioni — vincolo anti-sovrapposizione, agenda, badge mappa

**Files:**
- Create: `supabase/migrations/00009_reservations.sql`
- Create: `scripts/check_reservations_db.sh`
- Modify: `scripts/verify.sh` (blocco `EM_IT`)

**Interfaces:**
- Consumes: `tables`, `orders`, `open_order`, `station_role()`, vista `table_status` (Piano 3).
- Produces:
  - `reservations(id, customer_name, phone, starts_at, ends_at, covers, table_id, status('attesa'|'confermata'|'arrivata'|'no_show'), note, customer_id, order_id, created_at)`.
  - vincolo `reservations_no_overlap` (EXCLUDE gist): stesso tavolo + finestre che si accavallano = rifiutato, solo per prenotazioni ancora attive.
  - RPC `save_reservation(...) returns uuid` (ruoli `cassa`/`admin`), `set_reservation_status(p_id uuid, p_status text) returns void`, `seat_reservation(p_id uuid, p_waiter_id uuid) returns uuid` (segna `arrivata` e apre l'ordine sul tavolo, riusando `open_order`).
  - vista `reservations_day` e **`table_status` esteso** con `reserved_at`, `reserved_name` (badge «prenotato» sulla mappa).

- [ ] **Step 1: Scrivi l'harness che fallisce**

Create `scripts/check_reservations_db.sh`:

```bash
#!/bin/bash
set -euo pipefail
CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"
if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2; exit 1
fi
db_query() { docker exec -i "$CONTAINER" psql -U postgres -d postgres -tAc "$1"; }
assert() {
  local expected="$1" label="$2" sql="$3" actual
  actual="$(db_query "$sql")"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $label -- atteso '$expected', ottenuto '$actual'" >&2; exit 1
  fi
}
assert_sql_succeeds() {
  local label="$1" sql="$2"
  if ! db_query "$sql" >/dev/null; then echo "FAIL: $label" >&2; exit 1; fi
}

assert t "btree_gist installata" \
  "select count(*)=1 from pg_extension where extname='btree_gist'"
assert t "vincolo anti-sovrapposizione presente" \
  "select count(*)=1 from pg_constraint where conname='reservations_no_overlap'"
assert f "authenticated non inserisce prenotazioni a mano" \
  "select has_table_privilege('authenticated','reservations','insert')"

assert_sql_succeeds "doppia prenotazione rifiutata dal DB; no_show libera lo slot" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_first uuid; v_second uuid;
  v_start timestamptz := date_trunc('hour', now()) + interval '1 day';
begin
  select id into v_table from tables where name='1';

  v_first := save_reservation(null, 'Rossi', '333', v_start, v_start + interval '2 hours',
                              4, v_table, null, null);

  -- Stesso tavolo, orario accavallato: deve essere RIFIUTATO dal vincolo.
  begin
    perform save_reservation(null, 'Bianchi', '334',
                             v_start + interval '1 hour', v_start + interval '3 hours',
                             2, v_table, null, null);
    raise exception 'doppia prenotazione accettata';
  exception when exclusion_violation then null;
  end;

  -- Orario NON accavallato sullo stesso tavolo: deve passare.
  v_second := save_reservation(null, 'Verdi', '335',
                               v_start + interval '3 hours', v_start + interval '4 hours',
                               2, v_table, null, null);
  if v_second is null then raise exception 'slot libero rifiutato'; end if;

  -- Un no_show non occupa più lo slot: la stessa finestra torna prenotabile.
  perform set_reservation_status(v_first, 'no_show');
  if save_reservation(null, 'Neri', '336', v_start, v_start + interval '2 hours',
                      4, v_table, null, null) is null then
    raise exception 'slot non liberato dal no_show';
  end if;
end
\$\$;
rollback;"

assert_sql_succeeds "il tavolo prenotato a breve si vede in table_status" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare v_table uuid;
begin
  select id into v_table from tables where name='2';
  perform save_reservation(null, 'Imminente', '337',
                           now() + interval '20 minutes', now() + interval '2 hours',
                           2, v_table, null, null);
  if (select reserved_name from table_status where table_id = v_table) <> 'Imminente' then
    raise exception 'badge prenotato assente in table_status';
  end if;
end
\$\$;
rollback;"

assert_sql_succeeds "la cucina non prenota" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cucina\"}}', true);
set local role authenticated;
do \$\$
begin
  begin
    perform save_reservation(null, 'X', null, now(), now() + interval '1 hour',
                             2, null, null, null);
    raise exception 'cucina ha prenotato';
  exception when insufficient_privilege then null;
  end;
end
\$\$;
rollback;"

echo "RESERVATIONS DB OK"
```
Poi `chmod +x scripts/check_reservations_db.sh`.

- [ ] **Step 2: Eseguilo per vederlo fallire**

Run: `./scripts/check_reservations_db.sh`
Expected: FAIL — `btree_gist` non installata / `reservations` inesistente.

- [ ] **Step 3: Scrivi la migrazione**

Create `supabase/migrations/00009_reservations.sql`:

```sql
-- btree_gist serve al vincolo di esclusione: il confronto `table_id with =` su
-- uuid non è indicizzabile da gist senza. Sta in `extensions` come pgcrypto: la
-- review di sicurezza del Piano 1 ha tolto le estensioni da `public`.
create extension if not exists btree_gist with schema extensions;

create table reservations (
  id uuid primary key default gen_random_uuid(),
  customer_name text not null,
  phone text,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  covers int not null check (covers > 0),
  -- Tavolo opzionale: si può prenotare "per 4 alle 20" e assegnare il tavolo dopo.
  table_id uuid references tables (id) on delete set null,
  status text not null default 'attesa'
    check (status in ('attesa','confermata','arrivata','no_show')),
  note text,
  customer_id uuid,                                    -- loyalty (Task 2), opzionale
  order_id uuid references orders (id) on delete set null,  -- valorizzato all'arrivo
  created_at timestamptz not null default now(),
  constraint reservation_window check (ends_at > starts_at)
);
create index reservations_by_start on reservations (starts_at);
create index reservations_by_table on reservations (table_id, starts_at);

-- ANTI-SOVRAPPOSIZIONE ALLA FONTE (spec §5 flusso 5). Non è un controllo
-- applicativo: due iPad che prenotano lo stesso tavolo nello stesso momento non
-- possono vincere entrambi, il database rifiuta il secondo. Il WHERE esclude le
-- prenotazioni morte (no_show), che non devono continuare a occupare lo slot.
-- Il DDL ha bisogno delle classi d'operatore gist, che vivono in `extensions`.
set local search_path = public, extensions;
alter table reservations add constraint reservations_no_overlap
  exclude using gist (
    table_id with =,
    tstzrange(starts_at, ends_at) with &&
  ) where (table_id is not null and status in ('attesa','confermata','arrivata'));
reset search_path;

alter table reservations enable row level security;
grant select on reservations to authenticated;
-- Si scrive solo via RPC: il vincolo va rispettato con un errore leggibile,
-- non con un insert grezzo dal client.
revoke insert, update, delete on reservations from anon, authenticated;
revoke truncate, trigger, references on reservations from anon, authenticated;
create policy read_reservations on reservations for select to authenticated using (true);

-- Crea o aggiorna una prenotazione. `p_id` null = nuova.
create or replace function save_reservation(
  p_id uuid, p_customer_name text, p_phone text,
  p_starts_at timestamptz, p_ends_at timestamptz, p_covers int,
  p_table_id uuid, p_note text, p_customer_id uuid
) returns uuid language plpgsql security definer
set search_path = public, extensions, pg_temp as $$
declare v_id uuid;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato a prenotare' using errcode = '42501';
  end if;
  if coalesce(trim(p_customer_name), '') = '' then
    raise exception 'il nome è obbligatorio' using errcode = '23514';
  end if;
  if p_ends_at <= p_starts_at then
    raise exception 'orario di fine non valido' using errcode = '23514';
  end if;

  if p_id is null then
    insert into reservations (customer_name, phone, starts_at, ends_at, covers,
                              table_id, note, customer_id)
      values (p_customer_name, p_phone, p_starts_at, p_ends_at, p_covers,
              p_table_id, p_note, p_customer_id)
      returning id into v_id;
  else
    update reservations
       set customer_name = p_customer_name, phone = p_phone,
           starts_at = p_starts_at, ends_at = p_ends_at, covers = p_covers,
           table_id = p_table_id, note = p_note, customer_id = p_customer_id
     where id = p_id
     returning id into v_id;
    if v_id is null then
      raise exception 'prenotazione inesistente' using errcode = '23503';
    end if;
  end if;
  return v_id;
end;
$$;
revoke execute on function save_reservation(uuid,text,text,timestamptz,timestamptz,int,uuid,text,uuid)
  from public, anon;
grant execute on function save_reservation(uuid,text,text,timestamptz,timestamptz,int,uuid,text,uuid)
  to authenticated;

create or replace function set_reservation_status(p_id uuid, p_status text)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  update reservations set status = p_status where id = p_id;
  if not found then
    raise exception 'prenotazione inesistente' using errcode = '23503';
  end if;
end;
$$;
revoke execute on function set_reservation_status(uuid,text) from public, anon;
grant execute on function set_reservation_status(uuid,text) to authenticated;

-- Arrivo: la prenotazione diventa `arrivata` e apre il servizio sul suo tavolo,
-- riusando `open_order` (che è già idempotente per tavolo aperto).
create or replace function seat_reservation(p_id uuid, p_waiter_id uuid)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_row reservations%rowtype; v_order uuid;
begin
  if station_role() not in ('cassa','admin','sala') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  select * into v_row from reservations where id = p_id for update;
  if not found then
    raise exception 'prenotazione inesistente' using errcode = '23503';
  end if;
  if v_row.table_id is null then
    raise exception 'assegna un tavolo prima di far accomodare' using errcode = '23514';
  end if;
  v_order := open_order(v_row.table_id, v_row.covers, p_waiter_id);
  update reservations set status = 'arrivata', order_id = v_order where id = p_id;
  return v_order;
end;
$$;
revoke execute on function seat_reservation(uuid,uuid) from public, anon;
grant execute on function seat_reservation(uuid,uuid) to authenticated;

-- L'agenda: tutte le prenotazioni con il nome del tavolo, in ordine di orario.
create view reservations_day with (security_invoker = true) as
select r.id, r.customer_name, r.phone, r.starts_at, r.ends_at, r.covers,
       r.table_id, t.name as table_name, r.status, r.note,
       r.customer_id, r.order_id
from reservations r
left join tables t on t.id = r.table_id
order by r.starts_at;
grant select on reservations_day to authenticated;

-- table_status guadagna il badge «prenotato»: la prossima prenotazione attiva del
-- tavolo, se è vicina nel tempo. Le colonne nuove vanno in coda, così
-- `create or replace view` è lecito e chi legge solo le vecchie non si accorge.
create or replace view table_status with (security_invoker = true) as
select t.id as table_id, t.room_id, t.name, t.seats, t.pos_x, t.pos_y, t.shape,
       o.id as order_id, o.covers, o.opened_at,
       (o.id is not null) as occupied,
       r.starts_at as reserved_at,
       r.customer_name as reserved_name
from tables t
left join orders o on o.table_id = t.id and o.status = 'aperto'
left join lateral (
  select rr.starts_at, rr.customer_name
  from reservations rr
  where rr.table_id = t.id
    and rr.status in ('attesa','confermata')
    and rr.starts_at between now() - interval '30 minutes' and now() + interval '3 hours'
  order by rr.starts_at
  limit 1
) r on true;
grant select on table_status to authenticated;
```

- [ ] **Step 4: Applica ed esegui l'harness**

Run: `supabase migration up && ./scripts/check_reservations_db.sh`
Expected: `RESERVATIONS DB OK`.

> Se `btree_gist` non fosse disponibile nell'immagine (improbabile: è contrib standard), l'alternativa è un trigger `before insert or update` che fa `select 1 from reservations where table_id = … and tstzrange(starts_at, ends_at) && tstzrange(new.starts_at, new.ends_at) … for update` e solleva `exclusion_violation`. Meno robusto sotto concorrenza (serve il lock esplicito), quindi da usare solo se costretti — e va detto nel report.

- [ ] **Step 5: Aggancia a verify.sh**

Nel blocco `EM_IT` di `scripts/verify.sh`, dopo l'harness magazzino:

```bash
  echo "== Inventory DB harness =="
  ./scripts/check_inventory_db.sh
  echo "== Reservations DB harness =="
  ./scripts/check_reservations_db.sh
```

- [ ] **Step 6: Commit**

```bash
git add supabase/migrations/00009_reservations.sql scripts/check_reservations_db.sh scripts/verify.sh
git commit -m "feat(db): prenotazioni con vincolo anti-sovrapposizione, agenda e badge in mappa"
```

---

### Task 2: Schema loyalty — clienti, registro punti, maturazione e riscatto

**Files:**
- Create: `supabase/migrations/00010_loyalty.sql`
- Create: `scripts/check_loyalty_db.sh`
- Modify: `scripts/verify.sh`
- Modify: `supabase/seed.sql` (un cliente con tessera, per harness e integrazione)

**Interfaces:**
- Consumes: `payments` (Piano 5), `station_role()`.
- Produces:
  - `customers(id, name, contact, card_code unique, created_at)`, `loyalty_settings` (riga unica: `cents_per_point`, `point_value_cents`), `loyalty_movements(id, customer_id, points, payment_id, reason, created_at)`.
  - FK `payments.customer_id → customers(id)` (era predisposto e sciolto dal Piano 5).
  - trigger `payments_accrue_points`: ogni incasso con cliente matura punti.
  - vista `customer_points(customer_id, name, card_code, contact, punti)`.
  - RPC `redeem_points(p_customer_id uuid, p_points int) returns int` → i centesimi di sconto maturati, con movimento negativo.

- [ ] **Step 1: Scrivi l'harness che fallisce**

Create `scripts/check_loyalty_db.sh`:

```bash
#!/bin/bash
set -euo pipefail
CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"
if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2; exit 1
fi
db_query() { docker exec -i "$CONTAINER" psql -U postgres -d postgres -tAc "$1"; }
assert() {
  local expected="$1" label="$2" sql="$3" actual
  actual="$(db_query "$sql")"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $label -- atteso '$expected', ottenuto '$actual'" >&2; exit 1
  fi
}
assert_sql_succeeds() {
  local label="$1" sql="$2"
  if ! db_query "$sql" >/dev/null; then echo "FAIL: $label" >&2; exit 1; fi
}

assert f "authenticated non scrive movimenti punti a mano" \
  "select has_table_privilege('authenticated','loyalty_movements','insert')"
assert t "payments.customer_id ha la FK sui clienti" \
  "select count(*)=1 from pg_constraint where conname='payments_customer_fk'"

assert_sql_succeeds "i punti maturano sull'incasso e il riscatto li scala" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_cust uuid; v_table uuid; v_staff uuid; v_item uuid;
  v_order uuid; v_total bigint; v_sub uuid := gen_random_uuid();
  v_points int; v_sconto int;
begin
  select id into v_cust from customers where card_code='TESSERA-DEV-1';
  select id into v_table from tables where name='3';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';

  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',2,
                      'variants','[]'::jsonb,'course',1)));
  select order_id into v_order from order_lines where submission_id=v_sub limit 1;
  select sum(unit_price_cents*quantity) into v_total from order_lines where order_id=v_order;

  -- Incasso col cliente: i punti devono maturare da soli (trigger).
  perform record_payment(v_order,'contanti',v_total::int,null,null,v_staff,v_cust);
  select punti into v_points from customer_points where customer_id=v_cust;
  if v_points <> (v_total / 100)::int then
    raise exception 'punti maturati errati: % (atteso %)', v_points, (v_total/100)::int;
  end if;

  -- Riscatto: torna lo sconto in centesimi e il saldo scende.
  v_sconto := redeem_points(v_cust, 10);
  if v_sconto <> 50 then raise exception 'sconto errato: %', v_sconto; end if;
  if (select punti from customer_points where customer_id=v_cust) <> v_points - 10 then
    raise exception 'saldo non scalato dal riscatto';
  end if;

  -- Non si riscatta più di quanto si ha.
  begin
    perform redeem_points(v_cust, 100000);
    raise exception 'riscatto oltre il saldo accettato';
  exception when check_violation then null;
  end;
end
\$\$;
rollback;"

assert_sql_succeeds "un incasso senza cliente non matura punti" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_staff uuid; v_item uuid; v_order uuid;
  v_before int; v_after int; v_sub uuid := gen_random_uuid();
begin
  select id into v_table from tables where name='4';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';
  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',1,
                      'variants','[]'::jsonb,'course',1)));
  select order_id into v_order from order_lines where submission_id=v_sub limit 1;
  select count(*) into v_before from loyalty_movements;
  perform record_payment(v_order,'contanti',100,null,null,v_staff,null);
  select count(*) into v_after from loyalty_movements;
  if v_after <> v_before then raise exception 'punti maturati senza cliente'; end if;
end
\$\$;
rollback;"

echo "LOYALTY DB OK"
```
Poi `chmod +x scripts/check_loyalty_db.sh`.

- [ ] **Step 2: Eseguilo per vederlo fallire**

Run: `./scripts/check_loyalty_db.sh` → FAIL (`customers` inesistente).

- [ ] **Step 3: Scrivi la migrazione**

Create `supabase/migrations/00010_loyalty.sql`:

```sql
create table customers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  contact text,
  -- Il codice stampato sulla tessera (QR o barcode). Unico: è la chiave di ricerca alla cassa.
  card_code text unique,
  created_at timestamptz not null default now()
);

-- Le regole punti sono dati, non costanti sparse nel codice: il titolare le cambia
-- senza una release. Riga unica garantita dalla primary key booleana.
create table loyalty_settings (
  id boolean primary key default true check (id),
  cents_per_point int not null default 100 check (cents_per_point > 0),   -- 1 punto ogni 1,00 €
  point_value_cents int not null default 5 check (point_value_cents > 0)  -- 1 punto = 0,05 € di sconto
);
insert into loyalty_settings default values;

-- I punti sono un REGISTRO, non un contatore: il saldo è la somma dei movimenti,
-- come le giacenze di magazzino. Non può disallinearsi da ciò che l'ha prodotto.
create table loyalty_movements (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references customers (id) on delete cascade,
  points int not null check (points <> 0),   -- >0 maturati, <0 riscattati
  payment_id uuid references payments (id) on delete set null,
  reason text not null check (reason in ('acquisto','riscatto','rettifica')),
  created_at timestamptz not null default now()
);
create index loyalty_movements_by_customer on loyalty_movements (customer_id);

-- Il Piano 5 aveva lasciato customer_id sciolto (i clienti non esistevano ancora):
-- adesso diventa una vera chiave esterna.
alter table payments add constraint payments_customer_fk
  foreign key (customer_id) references customers (id) on delete set null;

alter table customers enable row level security;
alter table loyalty_settings enable row level security;
alter table loyalty_movements enable row level security;

grant select on customers, loyalty_settings, loyalty_movements to authenticated;
grant insert, update on customers to authenticated;          -- cassa/admin via policy
grant update on loyalty_settings to authenticated;           -- solo admin via policy
revoke insert, update, delete on loyalty_movements from anon, authenticated;
revoke truncate, trigger, references
  on customers, loyalty_settings, loyalty_movements from anon, authenticated;

create policy read_customers on customers for select to authenticated using (true);
create policy read_settings on loyalty_settings for select to authenticated using (true);
create policy read_movements on loyalty_movements for select to authenticated using (true);
create policy write_customers on customers for all to authenticated
  using (station_role() in ('cassa','admin')) with check (station_role() in ('cassa','admin'));
create policy admin_settings on loyalty_settings for update to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- Il saldo punti: una vista, mai un campo aggiornato a mano.
create view customer_points with (security_invoker = true) as
select c.id as customer_id, c.name, c.card_code, c.contact,
       coalesce(sum(m.points), 0)::int as punti
from customers c left join loyalty_movements m on m.customer_id = c.id
group by c.id;
grant select on customer_points to authenticated;

-- I punti maturano sull'incasso, non in un punto dell'app: così valgono per ogni
-- strada che porta a un pagamento (cassa, split, e domani il delivery).
create or replace function accrue_loyalty_points()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_rate int; v_points int;
begin
  if new.customer_id is null then return new; end if;
  select cents_per_point into v_rate from loyalty_settings limit 1;
  v_points := floor(new.amount_cents::numeric / v_rate)::int;
  if v_points > 0 then
    insert into loyalty_movements (customer_id, points, payment_id, reason)
      values (new.customer_id, v_points, new.id, 'acquisto');
  end if;
  return new;
end;
$$;
revoke execute on function accrue_loyalty_points() from public, anon, authenticated;
create trigger payments_accrue_points
  after insert on payments
  for each row execute function accrue_loyalty_points();

-- Riscatto: scala i punti e restituisce lo sconto in centesimi interi.
-- Il chiamante lo registra come pagamento di metodo `altro`, che il layer fiscale
-- mappa su `nonRiscosso`: lo sconto finisce sullo scontrino senza scorciatoie.
create or replace function redeem_points(p_customer_id uuid, p_points int)
returns int language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_saldo int; v_value int;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato al riscatto' using errcode = '42501';
  end if;
  if p_points is null or p_points <= 0 then
    raise exception 'punti non validi' using errcode = '23514';
  end if;
  -- Blocca il cliente: due casse non possono riscattare lo stesso saldo insieme.
  perform 1 from customers where id = p_customer_id for update;
  if not found then
    raise exception 'cliente inesistente' using errcode = '23503';
  end if;
  select coalesce(sum(points), 0) into v_saldo
    from loyalty_movements where customer_id = p_customer_id;
  if v_saldo < p_points then
    raise exception 'punti insufficienti' using errcode = '23514';
  end if;
  select point_value_cents into v_value from loyalty_settings limit 1;
  insert into loyalty_movements (customer_id, points, reason)
    values (p_customer_id, -p_points, 'riscatto');
  return p_points * v_value;
end;
$$;
revoke execute on function redeem_points(uuid,int) from public, anon;
grant execute on function redeem_points(uuid,int) to authenticated;
```

Poi in `supabase/seed.sql`, in coda:

```sql
insert into customers (name, contact, card_code) values
  ('Cliente Dev', 'cliente@dev.local', 'TESSERA-DEV-1');
```

- [ ] **Step 4: Applica ed esegui**

Run: `supabase db reset && ./scripts/check_loyalty_db.sh` (reset perché è cambiato il seed).
Expected: `LOYALTY DB OK`. Poi rilancia anche `./scripts/check_reservations_db.sh` e `./scripts/check_inventory_db.sh` per sicurezza.

- [ ] **Step 5: verify.sh** — aggiungi `./scripts/check_loyalty_db.sh` dopo quello prenotazioni.

- [ ] **Step 6: Commit**

```bash
git add supabase/migrations/00010_loyalty.sql scripts/check_loyalty_db.sh scripts/verify.sh supabase/seed.sql
git commit -m "feat(db): loyalty — clienti, registro punti, maturazione su incasso e riscatto"
```

---

### Task 3: EMCore — modelli e repository per prenotazioni e loyalty

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/ReservationModels.swift`
- Create: `Packages/EMCore/Sources/EMCore/ReservationRepository.swift`
- Create: `Packages/EMCore/Sources/EMCore/LoyaltyModels.swift`
- Create: `Packages/EMCore/Sources/EMCore/LoyaltyRepository.swift`
- Modify: `Packages/EMCore/Sources/EMCore/OrderModels.swift` (`TableStatus`: `reservedAt`, `reservedName`)
- Create: `Packages/EMCore/Tests/EMCoreTests/ReservationLoyaltyIntegrationTests.swift`

**Interfaces:**
- Produces:
  - `enum ReservationStatus: String { attesa, confermata, arrivata, noShow = "no_show" }`.
  - `struct Reservation: Codable, Sendable, Identifiable { id, customerName, phone?, startsAt, endsAt, covers, tableId?, tableName?, status, note?, customerId?, orderId? }`.
  - `struct ReservationRepository { day(_:) -> [Reservation]; save(...) -> UUID; setStatus(_:_:); seat(_:waiterId:) -> UUID }`.
  - `struct CustomerPoints: Codable, Sendable, Identifiable { id (customer_id), name, cardCode?, contact?, punti }`.
  - `struct LoyaltyRepository { customers() -> [CustomerPoints]; byCard(_:) -> CustomerPoints?; createCustomer(name:contact:cardCode:) -> UUID; redeem(customerId:points:) -> Int }`.
  - `TableStatus.reservedAt: Date?`, `TableStatus.reservedName: String?` (opzionali: le viste vecchie non li avevano, e il widget decodifica lo stesso).

- [ ] **Step 1: Test di integrazione che fallisce**

Create `Packages/EMCore/Tests/EMCoreTests/ReservationLoyaltyIntegrationTests.swift`:

```swift
import Foundation
import Testing
@testable import EMCore

@Suite(.enabled(if: integrationEnabled), .serialized)
struct ReservationLoyaltyIntegrationTests {
    func loggedCassa() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "cassa@dev.local", password: "dev-password")
        return client
    }

    @Test func savesReservationAndRejectsOverlap() async throws {
        let client = try await loggedCassa()
        let repo = ReservationRepository(client: client)
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "D1" })
        // Finestra nel futuro, spostata di parecchio per non urtare run precedenti.
        let start = Date().addingTimeInterval(60 * 60 * 24 * 30)
        let id = try await repo.save(id: nil, customerName: "Test Rossi", phone: "333",
            startsAt: start, endsAt: start.addingTimeInterval(7200), covers: 2,
            tableId: table.tableId, note: nil, customerId: nil)
        #expect(try await repo.day(start).contains { $0.id == id })

        // Stesso tavolo, stessa finestra: il DB deve rifiutare.
        await #expect(throws: (any Error).self) {
            try await repo.save(id: nil, customerName: "Test Bianchi", phone: nil,
                startsAt: start.addingTimeInterval(3600),
                endsAt: start.addingTimeInterval(10800), covers: 2,
                tableId: table.tableId, note: nil, customerId: nil)
        }
        try await repo.setStatus(id, .noShow)   // libera lo slot per il prossimo run
    }

    @Test func loyaltyLookupByCardAndRedeem() async throws {
        let client = try await loggedCassa()
        let repo = LoyaltyRepository(client: client)
        let cliente = try #require(try await repo.byCard("TESSERA-DEV-1"))
        #expect(cliente.name == "Cliente Dev")
        // Il saldo può essere 0: il riscatto oltre saldo deve comunque fallire.
        await #expect(throws: (any Error).self) {
            _ = try await repo.redeem(customerId: cliente.id, points: 1_000_000)
        }
    }
}
```

- [ ] **Step 2: Falliscilo** — `cd Packages/EMCore && EM_IT=1 swift test --filter ReservationLoyaltyIntegrationTests` → non compila.

- [ ] **Step 3: Modelli prenotazioni**

Create `Packages/EMCore/Sources/EMCore/ReservationModels.swift`:

```swift
import Foundation

/// Lo stato di una prenotazione dal momento in cui si prende al servizio.
public enum ReservationStatus: String, Codable, Sendable, CaseIterable {
    /// Presa, non ancora confermata.
    case attesa
    /// Confermata col cliente.
    case confermata
    /// Il cliente è arrivato e si è accomodato.
    case arrivata
    /// Non si è presentato.
    case noShow = "no_show"
}

/// Una prenotazione in agenda (vista `reservations_day`).
public struct Reservation: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// Il nome su cui è presa la prenotazione.
    public let customerName: String
    public let phone: String?
    /// Inizio e fine della finestra occupata: è su questa che il database
    /// impedisce le sovrapposizioni sullo stesso tavolo.
    public let startsAt: Date
    public let endsAt: Date
    public let covers: Int
    /// Il tavolo assegnato, se già scelto.
    public let tableId: UUID?
    public let tableName: String?
    public let status: ReservationStatus
    public let note: String?
    /// Il cliente loyalty collegato, se riconosciuto.
    public let customerId: UUID?
    /// L'ordine aperto all'arrivo.
    public let orderId: UUID?

    public init(id: UUID, customerName: String, phone: String?, startsAt: Date, endsAt: Date,
                covers: Int, tableId: UUID?, tableName: String?, status: ReservationStatus,
                note: String?, customerId: UUID?, orderId: UUID?) {
        self.id = id; self.customerName = customerName; self.phone = phone
        self.startsAt = startsAt; self.endsAt = endsAt; self.covers = covers
        self.tableId = tableId; self.tableName = tableName; self.status = status
        self.note = note; self.customerId = customerId; self.orderId = orderId
    }

    enum CodingKeys: String, CodingKey {
        case id, phone, covers, status, note
        case customerName = "customer_name"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case tableId = "table_id"
        case tableName = "table_name"
        case customerId = "customer_id"
        case orderId = "order_id"
    }
}
```

- [ ] **Step 4: `TableStatus` guadagna il badge**

In `Packages/EMCore/Sources/EMCore/OrderModels.swift`, dentro `TableStatus` aggiungi dopo `occupied`:

```swift
    /// L'orario della prossima prenotazione vicina, se il tavolo ne ha una.
    public let reservedAt: Date?
    /// Il nome su cui è la prenotazione, per il badge in mappa.
    public let reservedName: String?
```
Aggiungi i due parametri **in coda** all'`init` con default `nil` (`reservedAt: Date? = nil, reservedName: String? = nil`) — così `FloorPlanManager`, le preview e il widget continuano a compilare senza modifiche — assegnali nel corpo, e aggiungi a `CodingKeys`:
```swift
        case reservedAt = "reserved_at"
        case reservedName = "reserved_name"
```

- [ ] **Step 5: `ReservationRepository`**

Create `Packages/EMCore/Sources/EMCore/ReservationRepository.swift`:

```swift
import Foundation
import Supabase

/// L'accesso all'agenda prenotazioni.
///
/// Le scritture passano da RPC: il vincolo anti-sovrapposizione vive nel database
/// e va incontrato lì, non aggirato con un insert diretto.
public struct ReservationRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    /// Le prenotazioni di un giorno (fuso locale del dispositivo), in ordine di orario.
    public func day(_ date: Date) async throws -> [Reservation] {
        let cal = Calendar.current
        let from = cal.startOfDay(for: date)
        let to = cal.date(byAdding: .day, value: 1, to: from) ?? from
        let iso = ISO8601DateFormatter()
        return try await client.from("reservations_day").select()
            .gte("starts_at", value: iso.string(from: from))
            .lt("starts_at", value: iso.string(from: to))
            .order("starts_at").execute().value
    }

    /// Crea (id `nil`) o aggiorna una prenotazione; ritorna l'id.
    /// - Throws: L'errore dell'RPC — in particolare la violazione del vincolo
    ///   quando il tavolo è già preso in quella finestra.
    @discardableResult
    public func save(id: UUID?, customerName: String, phone: String?,
                     startsAt: Date, endsAt: Date, covers: Int, tableId: UUID?,
                     note: String?, customerId: UUID?) async throws -> UUID {
        struct Params: Encodable {
            let p_id: UUID?; let p_customer_name: String; let p_phone: String?
            let p_starts_at: String; let p_ends_at: String; let p_covers: Int
            let p_table_id: UUID?; let p_note: String?; let p_customer_id: UUID?
            // encode espliciti: l'encoder sintetizzato salta i nil e PostgREST
            // non troverebbe più la funzione per arità.
            func encode(to e: Encoder) throws {
                var c = e.container(keyedBy: CodingKeys.self)
                try c.encode(p_id, forKey: .p_id)
                try c.encode(p_customer_name, forKey: .p_customer_name)
                try c.encode(p_phone, forKey: .p_phone)
                try c.encode(p_starts_at, forKey: .p_starts_at)
                try c.encode(p_ends_at, forKey: .p_ends_at)
                try c.encode(p_covers, forKey: .p_covers)
                try c.encode(p_table_id, forKey: .p_table_id)
                try c.encode(p_note, forKey: .p_note)
                try c.encode(p_customer_id, forKey: .p_customer_id)
            }
            enum CodingKeys: String, CodingKey {
                case p_id, p_customer_name, p_phone, p_starts_at, p_ends_at
                case p_covers, p_table_id, p_note, p_customer_id
            }
        }
        let iso = ISO8601DateFormatter()
        return try await client.rpc("save_reservation", params: Params(
            p_id: id, p_customer_name: customerName, p_phone: phone,
            p_starts_at: iso.string(from: startsAt), p_ends_at: iso.string(from: endsAt),
            p_covers: covers, p_table_id: tableId, p_note: note,
            p_customer_id: customerId)).execute().value
    }

    /// Cambia lo stato (confermata, no show…).
    public func setStatus(_ id: UUID, _ status: ReservationStatus) async throws {
        struct Params: Encodable { let p_id: UUID; let p_status: String }
        _ = try await client.rpc("set_reservation_status",
            params: Params(p_id: id, p_status: status.rawValue)).execute()
    }

    /// Fa accomodare: segna `arrivata` e apre l'ordine sul tavolo. Ritorna l'ordine.
    @discardableResult
    public func seat(_ id: UUID, waiterId: UUID?) async throws -> UUID {
        struct Params: Encodable {
            let p_id: UUID; let p_waiter_id: UUID?
            func encode(to e: Encoder) throws {
                var c = e.container(keyedBy: CodingKeys.self)
                try c.encode(p_id, forKey: .p_id)
                try c.encode(p_waiter_id, forKey: .p_waiter_id)
            }
            enum CodingKeys: String, CodingKey { case p_id, p_waiter_id }
        }
        return try await client.rpc("seat_reservation",
            params: Params(p_id: id, p_waiter_id: waiterId)).execute().value
    }
}
```

- [ ] **Step 6: Modelli e repository loyalty**

Create `Packages/EMCore/Sources/EMCore/LoyaltyModels.swift`:

```swift
import Foundation

/// Un cliente con il suo saldo punti (vista `customer_points`).
public struct CustomerPoints: Codable, Sendable, Identifiable, Equatable {
    /// L'identificativo del cliente.
    public let id: UUID
    public let name: String
    /// Il codice della tessera (QR/barcode), se emessa.
    public let cardCode: String?
    public let contact: String?
    /// Il saldo: somma dei movimenti, non un contatore.
    public let punti: Int

    public init(id: UUID, name: String, cardCode: String?, contact: String?, punti: Int) {
        self.id = id; self.name = name; self.cardCode = cardCode
        self.contact = contact; self.punti = punti
    }

    enum CodingKeys: String, CodingKey {
        case name, contact, punti
        case id = "customer_id"
        case cardCode = "card_code"
    }
}
```

Create `Packages/EMCore/Sources/EMCore/LoyaltyRepository.swift`:

```swift
import Foundation
import Supabase

/// L'accesso ai clienti loyalty: ricerca per tessera, saldo, riscatto.
///
/// I punti maturano da soli su ogni incasso (trigger sul database): qui non c'è
/// un metodo per accreditarli, e non deve esserci.
public struct LoyaltyRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    /// Tutti i clienti col saldo, per nome.
    public func customers() async throws -> [CustomerPoints] {
        try await client.from("customer_points").select().order("name").execute().value
    }

    /// Il cliente con questo codice tessera, se esiste.
    public func byCard(_ code: String) async throws -> CustomerPoints? {
        try await client.from("customer_points").select()
            .eq("card_code", value: code).limit(1).execute().value.first
    }

    /// Crea un cliente (tessera opzionale); ritorna l'id.
    @discardableResult
    public func createCustomer(name: String, contact: String?, cardCode: String?) async throws -> UUID {
        struct Row: Encodable {
            let name: String; let contact: String?; let card_code: String?
            func encode(to e: Encoder) throws {
                var c = e.container(keyedBy: CodingKeys.self)
                try c.encode(name, forKey: .name)
                try c.encode(contact, forKey: .contact)
                try c.encode(card_code, forKey: .card_code)
            }
            enum CodingKeys: String, CodingKey { case name, contact, card_code }
        }
        struct Created: Decodable { let id: UUID }
        let created: Created = try await client.from("customers")
            .insert(Row(name: name, contact: contact, card_code: cardCode))
            .select("id").single().execute().value
        return created.id
    }

    /// Riscatta punti; ritorna lo sconto maturato **in centesimi**.
    /// - Throws: Se i punti non bastano (il database rifiuta, non si sconta a vuoto).
    public func redeem(customerId: UUID, points: Int) async throws -> Int {
        struct Params: Encodable { let p_customer_id: UUID; let p_points: Int }
        return try await client.rpc("redeem_points",
            params: Params(p_customer_id: customerId, p_points: points)).execute().value
    }
}
```

- [ ] **Step 7: Verifica** — `cd Packages/EMCore && EM_IT=1 swift test --filter ReservationLoyaltyIntegrationTests` → PASS; poi `swift test` (senza EM_IT) verde.

- [ ] **Step 8: Commit**

```bash
git add Packages/EMCore/Sources/EMCore/ReservationModels.swift \
        Packages/EMCore/Sources/EMCore/ReservationRepository.swift \
        Packages/EMCore/Sources/EMCore/LoyaltyModels.swift \
        Packages/EMCore/Sources/EMCore/LoyaltyRepository.swift \
        Packages/EMCore/Sources/EMCore/OrderModels.swift \
        Packages/EMCore/Tests/EMCoreTests/ReservationLoyaltyIntegrationTests.swift
git commit -m "feat(core): modelli e repository prenotazioni + loyalty; badge prenotato in TableStatus"
```

---

### Task 4: Package `Reservations` — agenda del giorno

**Files:**
- Create: `Packages/Reservations/Package.swift` (nome `Reservations`, `defaultLocalization: "it"`, deps `EMCore`, `EMDesignSystem`)
- Create: `Packages/Reservations/Sources/Reservations/AgendaLogic.swift`
- Create: `Packages/Reservations/Sources/Reservations/ReservationsModel.swift`
- Create: `Packages/Reservations/Sources/Reservations/AgendaView.swift`
- Create: `Packages/Reservations/Sources/Reservations/ReservationEditor.swift`
- Create: `Packages/Reservations/Tests/ReservationsTests/AgendaLogicTests.swift`

**Interfaces:**
- Produces: `func slots(from:to:step:) -> [Date]`, `func group(_ reservations: [Reservation], into slots: [Date]) -> [(slot: Date, items: [Reservation])]`, `func overlaps(_ a: Reservation, _ b: Reservation) -> Bool`; `@MainActor @Observable final class ReservationsModel` (`init(client:staffId:)`, `day`, `reservations`, `load()`, `save(...)`, `setStatus(_:_:)`, `seat(_:)`, `lastError`); `public struct AgendaView: View { init(client:staffId:) }`.

- [ ] **Step 1: Test della logica pura**

Create `Packages/Reservations/Tests/ReservationsTests/AgendaLogicTests.swift`:

```swift
import Foundation
import Testing
import EMCore
@testable import Reservations

private func res(_ name: String, start: Date, hours: Double, table: String? = "1") -> Reservation {
    Reservation(id: UUID(), customerName: name, phone: nil, startsAt: start,
                endsAt: start.addingTimeInterval(hours * 3600), covers: 2,
                tableId: UUID(), tableName: table, status: .attesa, note: nil,
                customerId: nil, orderId: nil)
}

struct AgendaLogicTests {
    let noon = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func slotsCoverTheServiceWindow() {
        let s = slots(from: noon, to: noon.addingTimeInterval(3600), step: 1800)
        #expect(s.count == 2)                       // 2 mezz'ore: [t, t+30']
        #expect(s.first == noon)
    }

    @Test func groupsReservationsIntoTheirSlot() {
        let a = res("Rossi", start: noon, hours: 2)
        let b = res("Bianchi", start: noon.addingTimeInterval(1800), hours: 2)
        let grouped = group([b, a], into: slots(from: noon, to: noon.addingTimeInterval(3600), step: 1800))
        #expect(grouped[0].items.map(\.customerName) == ["Rossi"])
        #expect(grouped[1].items.map(\.customerName) == ["Bianchi"])
    }

    @Test func detectsOverlapOnlyWhenWindowsCross() {
        let a = res("Rossi", start: noon, hours: 2)
        let b = res("Bianchi", start: noon.addingTimeInterval(3600), hours: 2)   // si accavalla
        let c = res("Verdi", start: noon.addingTimeInterval(7200), hours: 1)     // attaccata, non accavallata
        #expect(overlaps(a, b))
        #expect(!overlaps(a, c))
    }
}
```

- [ ] **Step 2: Falliscilo**, poi implementa.

Create `Packages/Reservations/Sources/Reservations/AgendaLogic.swift`:

```swift
import Foundation
import EMCore

/// Gli slot orari in cui si divide la giornata dell'agenda.
public func slots(from: Date, to: Date, step: TimeInterval = 1800) -> [Date] {
    guard to > from, step > 0 else { return [] }
    var out: [Date] = []
    var t = from
    while t < to { out.append(t); t = t.addingTimeInterval(step) }
    return out
}

/// Distribuisce le prenotazioni nello slot in cui cadono, ordinate per orario.
/// Uno slot senza prenotazioni resta, vuoto: l'agenda mostra anche i buchi.
public func group(_ reservations: [Reservation],
                  into slots: [Date], step: TimeInterval = 1800) -> [(slot: Date, items: [Reservation])] {
    slots.map { slot in
        let end = slot.addingTimeInterval(step)
        let items = reservations
            .filter { $0.startsAt >= slot && $0.startsAt < end }
            .sorted { $0.startsAt < $1.startsAt }
        return (slot, items)
    }
}

/// Due finestre si accavallano? Il contatto (fine == inizio) NON è sovrapposizione,
/// esattamente come il vincolo `&&` sui range del database.
public func overlaps(_ a: Reservation, _ b: Reservation) -> Bool {
    a.startsAt < b.endsAt && b.startsAt < a.endsAt
}
```

Create `Packages/Reservations/Sources/Reservations/ReservationsModel.swift` — `@MainActor @Observable`, con `day: Date`, `reservations: [Reservation]`, `load()`, `save(...)`, `setStatus`, `seat`, e `lastError: String?`. Nel `save`, **non** pre-validare la sovrapposizione come difesa: si prova, e se il database rifiuta si mostra il messaggio («Il tavolo è già prenotato in quell'orario») — la difesa è là. Usa `overlaps` solo per evidenziare il conflitto nell'editor *prima* di provare, come cortesia.

- [ ] **Step 3: Viste** — `AgendaView`: `DatePicker` per il giorno + lista per slot (orario, nome, coperti, tavolo, stato) con swipe per `confermata`/`no_show` e un bottone «Fai accomodare» che chiama `seat`. `ReservationEditor`: sheet con nome, telefono, `DatePicker` orario, stepper coperti, picker tavolo (opzionale), note. `ContentUnavailableView` quando il giorno è vuoto.

- [ ] **Step 4: Verifica** — `cd Packages/Reservations && swift build && swift test` verde.

- [ ] **Step 5: Commit** — `feat(reservations): package Reservations — agenda del giorno, slot e conflitti`.

---

### Task 5: Package `Loyalty` — tessere, punti, riscatto

**Files:**
- Create: `Packages/Loyalty/Package.swift` (deps `EMCore`, `EMHardwareKit`, `EMDesignSystem`)
- Create: `Packages/Loyalty/Sources/Loyalty/PointsMath.swift`
- Create: `Packages/Loyalty/Sources/Loyalty/LoyaltyModel.swift`
- Create: `Packages/Loyalty/Sources/Loyalty/ClientiView.swift`
- Create: `Packages/Loyalty/Tests/LoyaltyTests/PointsMathTests.swift`

**Interfaces:**
- Produces: `func discount(points: Int, pointValueCents: Int) -> Money`, `func maxRedeemable(points: Int, pointValueCents: Int, outstanding: Money) -> Int`; `@MainActor @Observable final class LoyaltyModel` (`init(client:scanner:)`, `customers`, `scanned: CustomerPoints?`, `load()`, `lookup(card:)`, `scanCard()`, `create(...)`, `redeem(points:) -> Money?`); `public struct ClientiView: View`.

- [ ] **Step 1: Test della matematica punti** — il caso che conta: **non si sconta più del dovuto**.

Create `Packages/Loyalty/Tests/LoyaltyTests/PointsMathTests.swift`:

```swift
import Foundation
import Testing
import EMHardwareKit
@testable import Loyalty

struct PointsMathTests {
    @Test func discountIsPointsTimesValue() {
        #expect(discount(points: 10, pointValueCents: 5) == Money(cents: 50))
        #expect(discount(points: 0, pointValueCents: 5) == .zero)
    }

    @Test func neverRedeemsMoreThanTheBillOrTheBalance() {
        // Saldo grande, conto piccolo: si riscatta solo quanto copre il resto.
        #expect(maxRedeemable(points: 1000, pointValueCents: 5, outstanding: Money(cents: 30)) == 6)
        // Conto grande, saldo piccolo: limita il saldo.
        #expect(maxRedeemable(points: 7, pointValueCents: 5, outstanding: Money(cents: 10_000)) == 7)
        // Resto zero: niente da riscattare.
        #expect(maxRedeemable(points: 100, pointValueCents: 5, outstanding: .zero) == 0)
    }
}
```

- [ ] **Step 2: Falliscilo**, poi implementa `PointsMath.swift`:

```swift
import Foundation
import EMHardwareKit

/// Lo sconto corrispondente a dei punti, in denaro. Interi: niente virgola mobile.
public func discount(points: Int, pointValueCents: Int) -> Money {
    Money(cents: max(0, points) * pointValueCents)
}

/// Quanti punti ha senso riscattare adesso: mai più del saldo, mai più di quanto
/// resta da pagare (uno sconto che supera il conto darebbe resto in regalo).
public func maxRedeemable(points: Int, pointValueCents: Int, outstanding: Money) -> Int {
    guard pointValueCents > 0, outstanding > .zero, points > 0 else { return 0 }
    return min(points, outstanding.cents / pointValueCents)
}
```

- [ ] **Step 3: `LoyaltyModel`** — `@MainActor @Observable`; `scanCard()` legge **un** codice da `scanner?.codes` e chiama `lookup(card:)` (stesso schema di `MagazzinoView` del Piano 6: senza scanner si inserisce il codice a mano). `redeem(points:)` chiama il repository e ritorna lo sconto come `Money`.

- [ ] **Step 4: `ClientiView`** — elenco clienti col saldo, ricerca, bottone scansiona, sheet «nuovo cliente» (nome, contatto, codice tessera).

- [ ] **Step 5: Verifica** — `cd Packages/Loyalty && swift build && swift test` verde.

- [ ] **Step 6: Commit** — `feat(loyalty): package Loyalty — tessere, saldo punti, riscatto`.

---

### Task 6: Cassa — tessera al conto, punti e sconto da riscatto

**Files:**
- Modify: `Packages/Checkout/Sources/Checkout/CheckoutModel.swift`
- Modify: `Packages/Checkout/Sources/Checkout/CheckoutView.swift`
- Modify: `Packages/Checkout/Tests/CheckoutTests/CheckoutModelIntegrationTests.swift`

**Interfaces:**
- `CheckoutModel` guadagna: `private(set) var customer: CustomerPoints?`, `func attachCustomer(_:)`, `func redeem(points:) async`, e i pagamenti passano `customerId: customer?.id` (oggi è `nil` fisso, [CheckoutModel.swift:88](Packages/Checkout/Sources/Checkout/CheckoutModel.swift:88)).
- Il riscatto si registra come pagamento **metodo `.altro`** con importo pari allo sconto: il Piano 5 lo mappa già su `PaymentMethod.nonRiscosso` nel documento fiscale. Nessuna modifica al layer fiscale.

> `Checkout` **non** importa `Loyalty` (i feature package non si importano): usa `EMCore.LoyaltyRepository` e `EMCore.CustomerPoints`. La matematica `maxRedeemable` vive in `Loyalty`; qui serve solo il totale già deciso, che l'app passa. Se serve il calcolo dentro `Checkout`, duplicare due righe è meglio che incrociare i package — oppure spostare `PointsMath` in `EMCore`. **Decidi e annota nel report.**

- [ ] **Step 1: Estendi il test di integrazione** — dopo aver saldato, verifica che il pagamento porti il `customer_id` e che i punti siano maturati:

```swift
    @Test func attachesCustomerSoPointsAccrue() async throws {
        let client = try await loggedCassa()
        let loyalty = LoyaltyRepository(client: client)
        let cliente = try #require(try await loyalty.byCard("TESSERA-DEV-1"))
        let before = cliente.punti
        // … apri un ordine come negli altri test, poi:
        let model = CheckoutModel(client: client, orderId: orderId, staffId: nil,
                                  fiscal: FakeFiscalRegister(), terminal: nil)
        await model.load()
        model.attachCustomer(cliente)
        await model.takeCash(model.outstanding)
        try await model.settle()
        let dopo = try #require(try await loyalty.byCard("TESSERA-DEV-1"))
        #expect(dopo.punti > before)     // i punti sono maturati dal trigger
    }
```

- [ ] **Step 2: Falliscilo**, poi implementa in `CheckoutModel`:

```swift
    /// Il cliente loyalty agganciato al conto: i pagamenti lo portano con sé, così
    /// i punti maturano sul database senza che la cassa debba ricordarsene.
    public private(set) var customer: CustomerPoints?

    /// Aggancia (o stacca, con `nil`) il cliente al conto.
    public func attachCustomer(_ c: CustomerPoints?) { customer = c }

    /// Riscatta punti: scala il saldo e registra lo sconto come importo non
    /// riscosso, che sul documento fiscale diventa `nonRiscosso`.
    public func redeem(points: Int) async {
        guard let customer, points > 0 else { return }
        do {
            let cents = try await LoyaltyRepository(client: clientRef)
                .redeem(customerId: customer.id, points: points)
            guard cents > 0 else { return }
            await record(method: .altro, amount: Money(cents: cents), posReference: nil)
            self.customer = try? await LoyaltyRepository(client: clientRef).byCard(customer.cardCode ?? "")
        } catch { lastError = String(describing: error) }
    }
```
…e in `record(...)` sostituisci `customerId: nil` con `customerId: customer?.id`. Serve conservare il client: aggiungi `private let clientRef: SupabaseClient` valorizzato nell'`init`.

- [ ] **Step 3: Vista** — in `CheckoutView`, una sezione «Cliente»: se `model.customer == nil` un bottone «Tessera» (l'app inietta il codice letto), altrimenti nome + saldo punti e uno stepper «Riscatta N punti» limitato da `maxRedeemable`.

- [ ] **Step 4: Verifica** — `cd Packages/Checkout && EM_IT=1 swift test` verde.

- [ ] **Step 5: Commit** — `feat(checkout): tessera loyalty sul conto, punti e sconto da riscatto`.

---

### Task 7: Composizione app — agenda, clienti, badge in mappa

**Files:**
- Modify: `project.yml` (package `Reservations` e `Loyalty` + dipendenze del target app)
- Modify: `App/RoleShellView.swift` (sezioni `.agenda` e `.clienti`)
- Create: `App/Sections/AgendaSectionView.swift`, `App/Sections/ClientiSectionView.swift`
- Modify: `Packages/FloorPlanManager/Sources/FloorPlanManager/FloorPlanView.swift` (badge «prenotato»)
- Modify: `App/Localizable.xcstrings` + cataloghi nuovi per `Reservations` e `Loyalty`

- [ ] **Step 1: Registra i package** in `project.yml` accanto a `InventoryManager`, poi `xcodegen generate`.

- [ ] **Step 2: Sezioni** — `RoleSection` guadagna `case agenda = "agenda"` (titolo «Agenda», icona `calendar`) e `case clienti = "clienti"` (icona `person.text.rectangle`); `forRole(.cassa)` → `[.incasso, .conti, .agenda, .clienti]`, `forRole(.admin)` → `[…, .magazzino, .agenda, .clienti, .cerca]`. In `content(for:)` istanzia `AgendaView` e `ClientiView`, iniettando `CameraBarcodeSource()` per la tessera come già fa il magazzino ([RoleShellView.swift:147](App/RoleShellView.swift:147)).

- [ ] **Step 3: Badge in mappa** — in `FloorPlanView.tile(_:)` ([FloorPlanView.swift:69](Packages/FloorPlanManager/Sources/FloorPlanManager/FloorPlanView.swift:69)): quando `table.reservedAt != nil` e il tavolo è libero, bordo/sfondo blu e una riga piccola con l'orario e il nome. L'ordine di precedenza è **occupato > prenotato > libero**: un tavolo in servizio resta arancione.

- [ ] **Step 4: Localizza** it/en le stringhe nuove (Agenda, Clienti, Prenotazione, Coperti, Fai accomodare, No show, Tessera, Punti, Riscatta…), con `defaultLocalization: "it"` in entrambi i `Package.swift`.

- [ ] **Step 5: Verifica completa**

```bash
xcodegen generate && xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'generic/platform=iOS Simulator' build | tail -3
EM_IT=1 ./scripts/verify.sh
```
Attesi: `** BUILD SUCCEEDED **` e `VERIFY OK` (con `RESERVATIONS DB OK` e `LOYALTY DB OK`).
Prova manuale: da `cassa@dev.local` crea una prenotazione sul tavolo 1, riprova la stessa fascia → deve rifiutare con messaggio leggibile; «Fai accomodare» apre il conto; sulla mappa il tavolo mostra il badge. Poi apri un conto, aggancia `TESSERA-DEV-1`, salda → i punti salgono; riscatta → lo sconto compare come non riscosso.

- [ ] **Step 6: Commit** — `feat(app): agenda prenotazioni, clienti loyalty e badge prenotato in mappa`.

---

## Completion checklist

- [ ] Ogni Task 1–7 ha commit e review task-scoped pulita.
- [ ] `EM_IT=1 ./scripts/verify.sh` → `VERIFY OK` (inclusi i due harness nuovi e le suite di integrazione).
- [ ] **La doppia prenotazione è impossibile**: rifiutata dal vincolo del database, non da un `if` nell'app; un `no_show` libera lo slot.
- [ ] I punti maturano da soli su ogni incasso col cliente agganciato; senza cliente non si muove nulla.
- [ ] Il riscatto non sconta mai più del conto né più del saldo, e finisce sullo scontrino come non riscosso.
- [ ] Il badge «prenotato» compare in mappa e non copre lo stato «occupato».
- [ ] Aggiornare `.superpowers/sdd/progress.md`: Piano 7 da «DA FARE» a «CHIUSO», coi neo trovati eseguendo davvero.

## Fuori scope (dichiarato, non è debito nascosto)

- **Portali esterni** (TheFork, Reserve with Google): è il **Piano 8** — `EMIntegrationsKit` + webhook su Edge Function che inseriscono righe in `reservations`. Lo schema è già quello giusto, non serve toccarlo.
- **Promemoria automatici** (SMS/email al cliente): richiede un provider esterno e un job schedulato; nessuno l'ha chiesto.
- **Stampa delle tessere QR**: `PrintJob` (Piano 2) non ha un elemento QR — servirebbe estendere il protocollo ePOS. Le tessere si producono fuori app; il campo `card_code` accetta qualunque codice, anche già stampato.
- **Turni/coperti massimi per fascia** (overbooking di sala, non del singolo tavolo): il vincolo attuale protegge il tavolo. Un tetto per fascia oraria si aggiunge quando il locale saprà dire il proprio limite reale.
- **Punti su righe d'ordine anziché sull'incasso**: maturare per piatto/categoria richiede regole che oggi non esistono. Si matura sull'incasso, che è il dato certo.
