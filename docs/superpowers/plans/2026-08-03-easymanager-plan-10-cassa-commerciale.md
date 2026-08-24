# Cassa commerciale (Piano 10) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** La cassa smette di essere solo "batti e incassa": vende al prezzo giusto per fascia e canale, lascia un conto in capo a una persona invece che a un tavolo, tiene un registro dei documenti fiscali con l'esito dell'invio all'Agenzia delle Entrate, sa fare un reso, sa parcheggiare uno scontrino al banco, accetta i buoni pasto e sa vendere un menù composto.

**Architecture:** Tutto passa dalle strade già aperte. I listini sono una tabella di override letta dallo stesso `snapshot_order_line` che congela già prezzo, IVA e reparto: nessun secondo posto dove nasce un prezzo. Il conto sospeso non è uno stato nuovo, è la combinazione «chiuso + `settled_customer_id` + pagamenti sotto il totale», e lo scontrino che lo accompagna è un documento con l'importo *non riscosso*, che è come la legge italiana vuole sia registrato. Il registro dei documenti fiscali è la prima tabella che sa cosa la RT ha davvero emesso, e diventa la base sia del reso (che è un documento, non una cancellazione) sia della verifica di trasmissione. Il banco non introduce ordini senza tavolo: usa una sala marcata `is_counter`, invisibile alla mappa, i cui tavoli sono gli slot di parcheggio. Il menù composto sta *sopra* le varianti: righe figlie che puntano a piatti veri, così routing di reparto e scarico di magazzino continuano a funzionare senza toccarli.

**Tech Stack:** SwiftUI, Swift 6 strict concurrency, Supabase (Postgres + RLS + RPC), Swift Testing, XcodeGen, harness DB in bash+psql via container Docker.

## Global Constraints

- Swift 6, `SWIFT_APPROACHABLE_CONCURRENCY: YES`, strict concurrency: ogni tipo condiviso è `Sendable`.
- Denaro sempre in **centesimi interi** (`Int`), mai `Double`. Vedi `EMHardwareKit/Money.swift`.
- L'aliquota IVA è **in percentuale** (`10.0`), mai frazione (`0.10`): `menu_items.vat_rate` è `numeric(4,2)` e `fiscalDepartment(forVat:)` si aspetta lo stesso formato.
- I feature package **non si importano tra loro**: comunicano solo attraverso i dati di `EMCore`. L'app è l'unico compositore (spec §4).
- Testi UI in italiano nei cataloghi `.xcstrings` del pacchetto (`bundle: .module` fuori dal target app); i test verificano le frasi italiane.
- Migrazioni numerate progressive in `supabase/migrations/`, **mai** modificare una migrazione già applicata: `create or replace function` ricopia il corpo per intero dall'ultima versione, con solo le righe indicate cambiate.
- Ogni scrittura che tocca denaro passa da una funzione `security definer`: i client non hanno `insert`/`update` diretti su `orders`, `order_lines`, `payments`.
- Ogni migrazione con logica ha un harness `scripts/check_*_db.sh` agganciato a `scripts/verify.sh` sotto `EM_IT=1`.
- Commit frequenti, messaggio in italiano, formato `tipo(ambito): descrizione`.

## Decisioni del titolare (raccolte il 2026-08-03, prima di scrivere il piano)

La roadmap chiedeva tre risposte perché ognuna aggiunge o toglie lavoro. Sono queste, e valgono come parte della specifica:

1. **Menù composti — sì, tutti i tipi.** «In base al tipo di locale si può scegliere, il mio applicativo deve supportare tutti i tipi di menù.» Quindi non un menù fisso cablato: gruppi con cardinalità `min/max` configurabili, che coprono sia il menù di lavoro a prezzo unico (`min = max = 1` per gruppo) sia la composizione guidata poke/piadina (`min = 1, max = 5`). Task 12-14.
2. **Buoni pasto — sì.** Metodo di pagamento proprio, con la regola del non-resto. Task 11.
3. **Fattura e split payment PA — no.** Solo scontrino e reso. `fiscal_documents.kind` nasce senza `'fattura'`: il giorno che servisse è una `check` da allargare e un task da scrivere, non un buco lasciato aperto adesso.

## Ordine di esecuzione e seam dichiarati

Le parti A-E (Task 1-11) sono la cassa commerciale e vanno in ordine: la Parte C (documenti fiscali) precede la D (sospesi) perché il sospeso emette un documento, e il registro deve esistere prima.

La Parte F (menù composti, Task 12-14) **non ha dipendenze dalle altre**: tocca presa comanda, KDS e menù, non la cassa. Se serve spezzare la consegna, si spedisce dopo le prime cinque parti senza rimettere mano a niente.

---

### Task 1: Migrazione 00018 — listini multipli

Oggi `menu_items.price_cents` è **uno**. Un locale che fa aperitivo a prezzo diverso dalla cena non può; e il delivery — che è in v1 (spec §9) — vende ai prezzi di sala, cioè regala al marketplace la sua commissione su ogni ordine. Questa è la voce che la ricerca funzionale segna come *bloccante per il delivery* (§1.2).

Il listino non riprezza niente da solo: **l'ordine congela `price_list_id` all'apertura**, e `snapshot_order_line` — l'unico posto dove nasce il prezzo di una riga — lo consulta. Cambiare listino a metà servizio non tocca i tavoli già seduti, esattamente come il coperto del Piano 9.

**Files:**
- Create: `supabase/migrations/00018_listini.sql`
- Create: `scripts/db_assert.sh` (helper condivisi degli harness, estratti una volta sola)
- Create: `scripts/check_listini_db.sh`
- Modify: `scripts/verify.sh:36-38` (aggancio del nuovo harness)

**Interfaces:**
- Consumes: `menu_items`, `orders`, `order_lines`, `snapshot_order_line()`, `open_order()`, `import_external_order()` come stanno dopo la `00017`.
- Produces:
  - tabelle `price_lists(id, name, channel, active_from, active_to, weekdays, is_default)` e `price_list_items(price_list_id, menu_item_id, price_cents)`
  - colonna `orders.price_list_id uuid references price_lists(id)`
  - `resolve_price_list(p_channel text, p_at timestamptz) returns uuid`
  - `effective_price(p_item menu_items, p_list uuid) returns int`
  - `set_order_price_list(p_order_id uuid, p_price_list_id uuid, p_staff_id uuid) returns void`

- [ ] **Step 1: Estrai gli helper di asserzione condivisi**

Gli harness esistenti hanno tutti la stessa intestazione di 40 righe copiata. Non si toccano (funzionano), ma i quattro harness nuovi di questo piano la prendono da un file solo.

```bash
# scripts/db_assert.sh
# Helper condivisi degli harness DB. Da sourcare, non da eseguire:
#   source "$(dirname "$0")/db_assert.sh"
#
# psql non e' installato sull'host: ogni query passa dal container Postgres che
# `supabase start` lancia.
CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"
if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2; exit 1
fi

# -q toglie i tag di comando (BEGIN/UPDATE 1/ROLLBACK): senza, un confronto
# esatto su uno script multi-statement non sarebbe mai possibile.
db_query() { docker exec -i "$CONTAINER" psql -q -U postgres -d postgres -tAc "$1"; }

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
assert_sql_fails() {
  local label="$1" sql="$2"
  if db_query "$sql" >/dev/null 2>&1; then echo "FAIL: $label -- doveva fallire" >&2; exit 1; fi
}
# assert_sql_fails ingoia qualunque errore: un refuso nella query o una tabella
# inesistente lo farebbero passare esattamente come il rifiuto atteso. Dove il
# test protegge il denaro (o un confine di ruolo) si pretende l'SQLSTATE.
assert_sql_fails_with() {
  local expected="$1" label="$2" sql="$3" out
  if out="$(docker exec -i "$CONTAINER" psql -q -v VERBOSITY=verbose \
              -U postgres -d postgres -tAc "$sql" 2>&1)"; then
    echo "FAIL: $label -- doveva fallire con SQLSTATE $expected" >&2; exit 1
  fi
  case "$out" in
    *"ERROR:  ${expected}:"*) : ;;
    *) echo "FAIL: $label -- atteso SQLSTATE $expected, ottenuto: $out" >&2; exit 1 ;;
  esac
}
```

```bash
chmod +x scripts/db_assert.sh
```

- [ ] **Step 2: Write the failing harness**

> **Tre trappole trovate eseguendo questo task, valide per tutti gli harness del piano.**
> 1. `psql -c` **non** accetta i meta-comandi backslash: `... returning id \gset` non funziona. Per portare un valore da uno statement al successivo si usa `set_config('em18.qualcosa', ..., true)` + `current_setting`, dentro un blocco `do $$ ... $$`.
> 2. `select set_config(...)` **stampa una riga**, che finisce nel confronto dell'`assert`. Per cambiare ruolo o claim si usa `set local`, che non stampa niente.
> 3. `service_role` non ha la `select` su `orders` (e non deve averla): dopo aver chiamato una RPC come servizio, si fa `reset role` prima di asserire — come già fa `check_integrations_db.sh`.

```bash
# scripts/check_listini_db.sh
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00018_listini: risoluzione del listino, prezzo
# efficace, congelamento sull'ordine, permesso per il cambio a mano.
source "$(dirname "$0")/db_assert.sh"

# 1. RISOLUZIONE ---------------------------------------------------------------
assert t "il listino di canale batte quello di default" "
begin;
insert into price_lists (name, is_default) values ('Base', true);
insert into price_lists (name, channel) values ('Delivery', 'delivery');
select resolve_price_list('delivery', now())
     = (select id from price_lists where name = 'Delivery');
rollback;"

assert t "in sala vince la fascia oraria quando ci si cade dentro" "
begin;
insert into price_lists (name, is_default) values ('Base', true);
insert into price_lists (name, active_from, active_to)
  values ('Pranzo', time '00:00', time '23:59');
select resolve_price_list('sala', now())
     = (select id from price_lists where name = 'Pranzo');
rollback;"

assert t "fuori dalla fascia si ricade sul default" "
begin;
insert into price_lists (name, is_default) values ('Base', true);
insert into price_lists (name, active_from, active_to)
  values ('Notte', time '03:00', time '03:01');
select resolve_price_list('sala', (current_date + time '12:00') at time zone 'Europe/Rome')
     = (select id from price_lists where name = 'Base');
rollback;"

# Una fascia che scavalca la mezzanotte (22:00-02:00) e' quella che un confronto
# `between` sbaglia in silenzio: le 23 ci stanno dentro, le 12 no.
assert "t|f" "una fascia a cavallo di mezzanotte contiene le 23 e non le 12" "
begin;
insert into price_lists (name, active_from, active_to)
  values ('Dopocena', time '22:00', time '02:00');
select concat_ws('|',
  resolve_price_list('sala', (current_date + time '23:00') at time zone 'Europe/Rome') is not null,
  resolve_price_list('sala', (current_date + time '12:00') at time zone 'Europe/Rome') is not null);
rollback;"

assert t "un listino ristretto a certi giorni non vale negli altri" "
begin;
insert into price_lists (name, weekdays)
  values ('Solo domani', array[(extract(isodow from now() + interval '1 day'))::int]);
select resolve_price_list('sala', now()) is null;
rollback;"

assert t "senza nemmeno un listino si torna al prezzo di menu, non a null-panic" "
begin;
delete from price_list_items; delete from price_lists;
select resolve_price_list('sala', now()) is null;
rollback;"

# 2. PREZZO EFFICACE -----------------------------------------------------------
assert 500 "l'override del listino vince sul prezzo di menu" "
begin;
do \$\$
declare v_list uuid;
begin
  insert into price_lists (name) values ('Prova') returning id into v_list;
  insert into price_list_items (price_list_id, menu_item_id, price_cents)
    select v_list, id, 500 from menu_items where name = 'Margherita';
  perform set_config('em18.list', v_list::text, true);
end \$\$;
select effective_price(m.*, current_setting('em18.list')::uuid)
  from menu_items m where m.name = 'Margherita';
rollback;"

assert t "un piatto senza override tiene il prezzo di menu" "
begin;
do \$\$
declare v_list uuid;
begin
  insert into price_lists (name) values ('Vuoto') returning id into v_list;
  perform set_config('em18.list', v_list::text, true);
end \$\$;
select effective_price(m.*, current_setting('em18.list')::uuid) = m.price_cents
  from menu_items m where m.name = 'Margherita';
rollback;"

assert t "listino nullo = prezzo di menu" "
select effective_price(m.*, null) = m.price_cents
  from menu_items m where m.name = 'Margherita';"

# 3. CONGELAMENTO SULL'ORDINE --------------------------------------------------
# Il tavolo di prova nasce dentro la transazione: asserire sul seed condiviso si
# romperebbe appena un'altra suite lascia un ordine aperto su quel tavolo.
prepara_tavolo() {
  cat <<'SQL'
do $$
declare v_room uuid;
begin
  insert into rooms (name) values ('Sala listini') returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'L1', 4);
end $$;
SQL
}

assert 500 "la riga inviata prende il prezzo del listino dell'ordine" "
begin;
$(prepara_tavolo)
do \$\$
declare v_list uuid;
begin
  insert into price_lists (name, is_default) values ('Sera', true) returning id into v_list;
  insert into price_list_items (price_list_id, menu_item_id, price_cents)
    select v_list, id, 500 from menu_items where name = 'Margherita';
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = 'L1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1)));
  perform set_config('em18.sub', v_sub::text, true);
end \$\$;
select unit_price_cents from order_lines
 where submission_id = current_setting('em18.sub')::uuid;
rollback;"

assert 500 "cambiare il listino a meta' servizio non riprezza le righe gia' inviate" "
begin;
$(prepara_tavolo)
do \$\$
declare v_list uuid;
begin
  insert into price_lists (name, is_default) values ('Sera', true) returning id into v_list;
  insert into price_list_items (price_list_id, menu_item_id, price_cents)
    select v_list, id, 500 from menu_items where name = 'Margherita';
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = 'L1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1)));
  perform set_config('em18.sub', v_sub::text, true);
end \$\$;
reset role;
update price_list_items set price_cents = 9900;
select unit_price_cents from order_lines
 where submission_id = current_setting('em18.sub')::uuid;
rollback;"

assert t "un ordine delivery importato nasce sul listino delivery" "
begin;
do \$\$
declare v_list uuid;
begin
  insert into price_lists (name, channel) values ('Delivery', 'delivery') returning id into v_list;
  insert into external_menu_map (source, external_ref, menu_item_id)
    select 'prova', 'EXT-18', id from menu_items where name = 'Margherita';
  perform set_config('em18.list', v_list::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"role\":\"service_role\"}';
set local role service_role;
do \$\$
begin
  perform set_config('em18.order', import_external_order(
    'prova', 'REF-18', 'delivery', 1, 'Cliente',
    jsonb_build_array(jsonb_build_object('external_item_ref', 'EXT-18', 'quantity', 1)))::text,
    true);
end \$\$;
-- service_role non ha la select su orders (e non deve averla): si asserisce dopo
-- essere tornati proprietari, come fa gia' check_integrations_db.sh.
reset role;
select price_list_id = current_setting('em18.list')::uuid
  from orders where id = current_setting('em18.order')::uuid;
rollback;"

# 4. CAMBIO A MANO: E' UNA DECISIONE SUL DENARO --------------------------------
assert_sql_fails_with 42501 "senza prezzo_libero il listino non si cambia a mano" "
begin;
$(prepara_tavolo)
update staff set permissions = array[]::text[] where name = 'Mario';
insert into price_lists (name) values ('Prova');
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  perform set_order_price_list(
    open_order((select id from tables where name = 'L1'), 2,
               (select id from staff where name = 'Mario')),
    (select id from price_lists where name = 'Prova'),
    (select id from staff where name = 'Mario'));
end \$\$;
rollback;"

assert_sql_succeeds "con prezzo_libero il listino si cambia" "
begin;
$(prepara_tavolo)
update staff set permissions = array['prezzo_libero'] where name = 'Mario';
insert into price_lists (name) values ('Prova');
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  perform set_order_price_list(
    open_order((select id from tables where name = 'L1'), 2,
               (select id from staff where name = 'Mario')),
    (select id from price_lists where name = 'Prova'),
    (select id from staff where name = 'Mario'));
end \$\$;
rollback;"

# Uno staff disattivato non autorizza piu' niente, come per il prezzo libero.
assert_sql_fails_with 42501 "uno staff disattivato non cambia listino" "
begin;
$(prepara_tavolo)
update staff set permissions = array['prezzo_libero'], active = false where name = 'Mario';
insert into price_lists (name) values ('Prova');
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  perform set_order_price_list(
    open_order((select id from tables where name = 'L1'), 2,
               (select id from staff where name = 'Mario')),
    (select id from price_lists where name = 'Prova'),
    (select id from staff where name = 'Mario'));
end \$\$;
rollback;"

# Il listino si scrive solo dalla RPC. Qui non serve nemmeno arrivare alla RLS:
# `authenticated` ha la update per COLONNA su orders (solo status e closed_at,
# dal 00003), quindi Postgres nega la tabella prima ancora di valutare la policy.
assert_sql_fails_with 42501 "il listino dell'ordine non si scrive con una update diretta" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
update orders set price_list_id = null;
rollback;"

assert_sql_fails "i listini non sono scrivibili da una postazione non admin" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
insert into price_lists (name) values ('Abusivo');
rollback;"

echo "LISTINI DB OK"
```

```bash
chmod +x scripts/check_listini_db.sh
```

> Nota sull'asserzione `t|f`: `assert` confronta stringhe, e `concat_ws('|', …)` restituisce esattamente `t|f`. È la forma già usata da `check_menu_editor_db.sh` per verificare più valori in una query sola.

- [ ] **Step 3: Run the harness to verify it fails**

Run: `supabase start && ./scripts/check_listini_db.sh`
Expected: FAIL alla prima asserzione — `ERROR: relation "price_lists" does not exist`.

- [ ] **Step 4: Write the migration**

```sql
-- supabase/migrations/00018_listini.sql
--
-- Un prezzo per fascia oraria e per canale. Non un motore di listini generico:
-- una tabella di override e una funzione che sceglie quale vale, con la regola
-- che l'ordine se lo congela all'apertura.
--
-- Perche' e' bloccante: il delivery e' in v1 (spec §9) e oggi vende ai prezzi di
-- sala, cioe' regala al marketplace la sua commissione su ogni ordine.

create table price_lists (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  -- Valorizzato = e' il listino di quel canale, e batte tutto il resto.
  channel text check (channel in ('sala','asporto','delivery')),
  -- Fascia oraria nel fuso del locale; null = sempre. Le due vanno insieme.
  active_from time,
  active_to time,
  -- Giorni ISO (1 = lunedi ... 7 = domenica); null = tutti.
  weekdays int[],
  is_default boolean not null default false,
  created_at timestamptz not null default now(),
  constraint price_lists_fascia_intera
    check ((active_from is null) = (active_to is null)),
  constraint price_lists_giorni_validi
    check (weekdays is null or (weekdays <@ array[1,2,3,4,5,6,7] and weekdays <> '{}'))
);

create table price_list_items (
  price_list_id uuid not null references price_lists (id) on delete cascade,
  menu_item_id uuid not null references menu_items (id) on delete cascade,
  price_cents int not null check (price_cents >= 0),
  primary key (price_list_id, menu_item_id)
);

-- Il listino con cui l'ordine e' nato. Nullo = prezzi di menu' (tutti gli
-- ordini gia' a database, che restano quel che erano).
alter table orders add column price_list_id uuid references price_lists (id);

alter table price_lists enable row level security;
alter table price_list_items enable row level security;
grant select on price_lists, price_list_items to authenticated;
grant insert, update, delete on price_lists, price_list_items to authenticated;
revoke truncate, trigger, references on price_lists, price_list_items
  from anon, authenticated;

create policy read_price_lists on price_lists for select to authenticated using (true);
create policy read_price_list_items on price_list_items for select to authenticated using (true);
create policy admin_write_price_lists on price_lists for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy admin_write_price_list_items on price_list_items for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- Quale listino vale, dato canale e istante.
--
-- L'ordine di preferenza e' esplicito e deterministico: prima il listino di
-- canale (il delivery ha il suo e non discute), poi quello a fascia oraria, poi
-- il default, poi niente. `name` in coda perche' due listini pari merito diano
-- sempre lo stesso risultato invece di dipendere dall'ordine fisico delle righe.
--
-- La fascia che scavalca la mezzanotte (22:00-02:00) e' il caso che un
-- confronto `between` sbaglia in silenzio: si tratta a parte.
create or replace function resolve_price_list(
  p_channel text, p_at timestamptz default now()
) returns uuid language sql stable
set search_path = public, pg_temp as $$
  with momento as (
    select (p_at at time zone 'Europe/Rome')::time as ora,
           extract(isodow from (p_at at time zone 'Europe/Rome'))::int as giorno
  )
  select l.id
  from price_lists l, momento m
  where (l.channel is null or l.channel = p_channel)
    and (l.weekdays is null or m.giorno = any (l.weekdays))
    and (l.active_from is null
         or case when l.active_from <= l.active_to
                 then m.ora between l.active_from and l.active_to
                 else m.ora >= l.active_from or m.ora <= l.active_to
            end)
  order by (l.channel is not null) desc,
           (l.active_from is not null) desc,
           l.is_default desc,
           l.name
  limit 1;
$$;
revoke execute on function resolve_price_list(text, timestamptz) from public, anon;
grant execute on function resolve_price_list(text, timestamptz) to authenticated, service_role;

-- Il prezzo che vale per un piatto su un listino: l'override se c'e', il prezzo
-- di menu' altrimenti. Una funzione sola, cosi' non esiste un secondo posto dove
-- un prezzo possa nascere diverso.
create or replace function effective_price(p_item menu_items, p_list uuid)
returns int language sql stable
set search_path = public, pg_temp as $$
  select coalesce(
    (select price_cents from price_list_items
      where price_list_id = p_list and menu_item_id = p_item.id),
    p_item.price_cents);
$$;
revoke execute on function effective_price(menu_items, uuid) from public, anon;
grant execute on function effective_price(menu_items, uuid) to authenticated, service_role;

-- Cambia il listino di un ordine aperto.
--
-- E' una decisione sul denaro, quindi vuole lo stesso permesso del prezzo libero
-- (Piano 9): la risoluzione automatica per canale e orario non chiede niente a
-- nessuno, il ritocco a mano si'. E vale solo da qui in avanti: le righe gia'
-- inviate hanno il prezzo congelato e non si toccano.
create or replace function set_order_price_list(
  p_order_id uuid, p_price_list_id uuid, p_staff_id uuid
) returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('sala','cassa','admin') then
    raise exception 'ruolo non autorizzato a cambiare listino' using errcode = '42501';
  end if;
  if not exists (select 1 from staff
                  where id = p_staff_id and active
                    and 'prezzo_libero' = any (permissions)) then
    raise exception 'permesso mancante per il cambio listino' using errcode = '42501';
  end if;
  if p_price_list_id is not null
     and not exists (select 1 from price_lists where id = p_price_list_id) then
    raise exception 'listino inesistente' using errcode = '23503';
  end if;
  update orders set price_list_id = p_price_list_id
   where id = p_order_id and status = 'aperto';
  if not found then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;
end;
$$;
revoke execute on function set_order_price_list(uuid, uuid, uuid) from public, anon;
grant execute on function set_order_price_list(uuid, uuid, uuid) to authenticated;

-- LE FUNZIONI ESISTENTI CHE CAMBIANO -----------------------------------------
-- `create or replace` non ammette patch parziali: i corpi sono ricopiati per
-- intero dalla loro ultima versione (00014 per open_order, 00014 per
-- snapshot_order_line, 00011 per import_external_order) con le sole righe
-- indicate cambiate.

-- open_order: congela anche il listino, risolto sul canale 'sala' (un tavolo e'
-- sempre sala) e sull'ora di apertura. Il resto e' 00014.
create or replace function open_order(p_table_id uuid, p_covers int, p_waiter_id uuid)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  result uuid;
begin
  if station_role() not in ('sala', 'cassa', 'admin') then
    raise exception 'ruolo non autorizzato ad aprire comande' using errcode = '42501';
  end if;

  insert into orders (table_id, covers, waiter_id, cover_charge_cents, price_list_id)
  values (p_table_id, p_covers, p_waiter_id,
          coalesce((select r.cover_charge_cents
                      from tables t join rooms r on r.id = t.room_id
                     where t.id = p_table_id), 0),
          resolve_price_list('sala', now()))
  on conflict (table_id)
    where status = 'aperto' and table_id is not null
    do nothing
  returning id into result;

  if result is null then
    select id into result from orders
      where table_id = p_table_id and status = 'aperto';
  end if;
  if result is null then
    raise exception 'open_order concorrente da riprovare' using errcode = '40001';
  end if;
  return result;
end;
$$;
revoke execute on function open_order(uuid, int, uuid) from public, anon;
grant execute on function open_order(uuid, int, uuid) to authenticated;

-- snapshot_order_line: il prezzo base non e' piu' `menu_row.price_cents` ma
-- `effective_price(menu_row, <listino dell'ordine>)`. Il listino si legge nella
-- stessa query che gia' bloccava l'ordine, quindi nessuna lettura in piu'.
-- Le varianti restano scarti sul prezzo risolto: un listino che dimezza la pizza
-- non deve raddoppiare il costo della mozzarella in piu'.
-- Corpo di 00014 con le due righe cambiate.
create or replace function snapshot_order_line()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
declare
  menu_row menu_items%rowtype;
  selected jsonb;
  matched_delta int;
  delta_total bigint := 0;
  final_price bigint;
  v_price_list uuid;
begin
  select price_list_id into v_price_list from orders
   where id = new.order_id and status = 'aperto' for share;
  if not found then raise exception 'la comanda non e aperta' using errcode = '23514'; end if;
  select * into menu_row from menu_items where id = new.menu_item_id;
  if not found then raise exception 'piatto inesistente' using errcode = '23503'; end if;
  if is_sold_out(menu_row) then raise exception 'piatto esaurito' using errcode = '23514'; end if;
  if jsonb_typeof(new.variants) <> 'array' then
    raise exception 'variants deve essere un array' using errcode = '23514'; end if;
  if exists (select 1 from jsonb_array_elements(new.variants) value
             group by value having count(*) > 1) then
    raise exception 'variante duplicata' using errcode = '23514'; end if;
  for selected in select value from jsonb_array_elements(new.variants) loop
    if jsonb_typeof(selected) <> 'object' then
      raise exception 'variante malformata' using errcode = '23514'; end if;
    if (select array_agg(key order by key) from jsonb_object_keys(selected) key)
        is distinct from array['name', 'price_delta_cents'] then
      raise exception 'chiavi variante non valide' using errcode = '23514'; end if;
    if jsonb_typeof(selected->'price_delta_cents') <> 'number'
       or coalesce(selected->>'name', '') = '' then
      raise exception 'variante malformata' using errcode = '23514'; end if;
    select (allowed->>'price_delta_cents')::int into matched_delta
      from jsonb_array_elements(menu_row.variants) allowed
      where allowed->>'name' = selected->>'name'
        and (allowed->>'price_delta_cents')::int = (selected->>'price_delta_cents')::int
      limit 1;
    if not found then raise exception 'variante non presente nel menu' using errcode = '23514'; end if;
    delta_total := delta_total + matched_delta;
  end loop;
  final_price := effective_price(menu_row, v_price_list)::bigint + delta_total;
  if final_price < 0 or final_price > 2147483647 then
    raise exception 'prezzo finale fuori intervallo' using errcode = '22003'; end if;
  new.item_name := coalesce(new.name_override, menu_row.name);
  new.unit_price_cents := coalesce(new.price_override_cents, final_price::int);
  new.department := menu_row.department;
  new.vat_rate := menu_row.vat_rate;
  return new;
end;
$$;

-- import_external_order: un ordine delivery nasce sul listino del suo canale.
-- E' la ragione per cui questo task esiste. Corpo di 00011 con una riga cambiata.
create or replace function import_external_order(
  p_source text, p_external_ref text, p_channel text, p_covers int,
  p_customer_name text, p_lines jsonb
) returns uuid language plpgsql security definer
set search_path = public, extensions, pg_temp as $$
declare
  v_order uuid;
  v_submission uuid;
  v_line jsonb;
  v_item uuid;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'import consentito solo al servizio' using errcode = '42501';
  end if;
  if p_channel not in ('asporto','delivery') then
    raise exception 'canale esterno non valido' using errcode = '23514';
  end if;
  if coalesce(p_external_ref, '') = '' then
    raise exception 'riferimento esterno mancante' using errcode = '23502';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_source || ':' || p_external_ref, 0));

  select id into v_order from orders
   where external_source = p_source and external_ref = p_external_ref;
  if found then
    return v_order;
  end if;

  insert into orders (table_id, channel, covers, status, external_source, external_ref,
                      price_list_id)
    values (null, p_channel, greatest(coalesce(p_covers, 1), 1), 'aperto',
            p_source, p_external_ref, resolve_price_list(p_channel, now()))
    returning id into v_order;

  v_submission := gen_random_uuid();
  insert into order_submissions (id, order_id) values (v_submission, v_order);

  for v_line in select value from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) loop
    select menu_item_id into v_item from external_menu_map
     where source = p_source and external_ref = v_line->>'external_item_ref';
    if not found then
      raise exception 'piatto esterno non mappato: %', v_line->>'external_item_ref'
        using errcode = '23503';
    end if;
    insert into order_lines (submission_id, order_id, menu_item_id, quantity, variants, note, course)
      values (v_submission, v_order, v_item,
              greatest(coalesce((v_line->>'quantity')::int, 1), 1),
              coalesce(v_line->'variants', '[]'::jsonb),
              v_line->>'note',
              coalesce((v_line->>'course')::int, 1));
  end loop;

  return v_order;
end;
$$;
revoke execute on function import_external_order(text,text,text,int,text,jsonb)
  from public, anon, authenticated;
grant execute on function import_external_order(text,text,text,int,text,jsonb)
  to service_role;
```

- [ ] **Step 5: Run the harness to verify it passes**

Run: `supabase db reset && ./scripts/check_listini_db.sh`
Expected: `LISTINI DB OK`.

- [ ] **Step 6: Verify nothing else broke**

Run: `./scripts/check_orders_db.sh && ./scripts/check_payments_db.sh && ./scripts/check_menu_editor_db.sh && ./scripts/check_integrations_db.sh`
Expected: tutti OK. Sono gli harness che toccano le tre funzioni riscritte.

- [ ] **Step 7: Hook the harness into verify.sh**

In `scripts/verify.sh`, dopo il blocco `Menu editor DB harness`:

```bash
  echo "== Listini DB harness =="
  ./scripts/check_listini_db.sh
```

- [ ] **Step 8: Commit**

```bash
git add supabase/migrations/00018_listini.sql scripts/db_assert.sh scripts/check_listini_db.sh scripts/verify.sh
git commit -m "feat(db): i listini, e il delivery smette di vendere ai prezzi di sala"
```

---

### Task 2: EMCore e presa comanda vedono il listino

Il database adesso sa vendere a due prezzi, ma la sala vede ancora quello di menù: il cameriere leggerebbe 10,00 € sul tasto e 12,00 € sul conto. Il prezzo mostrato deve essere quello che si pagherà.

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/PriceListModels.swift`
- Modify: `Packages/EMCore/Sources/EMCore/MenuRepository.swift` (in coda, prima della `}` finale)
- Modify: `Packages/EMCore/Sources/EMCore/OrderRepository.swift` (in coda)
- Modify: `Packages/EMCore/Sources/EMCore/OrderModels.swift:149-195` (`Order` guadagna `priceListId`)
- Modify: `Packages/EMOrderTaking/Sources/EMOrderTaking/OrderTakingView.swift` (picker in toolbar)
- Test: `Packages/EMCore/Tests/EMCoreTests/PriceListTests.swift` (create)

**Interfaces:**
- Consumes: `resolve_price_list`, `effective_price`, `set_order_price_list` (Task 1); `Order`, `MenuItem`, `MenuRepository`, `OrderRepository` di `EMCore`.
- Produces:
  - `PriceList { id, name, channel: OrderChannel?, activeFrom: String?, activeTo: String?, weekdays: [Int]?, isDefault: Bool }`
  - `PriceListItem { priceListId, menuItemId, priceCents }`
  - `applyPriceList(_ overrides: [UUID: Int], to items: [MenuItem]) -> [MenuItem]`
  - `MenuRepository.priceLists() -> [PriceList]`, `.priceListItems(listId:) -> [PriceListItem]`, `.savePriceList(_:) -> PriceList`, `.setListPrice(listId:itemId:cents:)`, `.removeListPrice(listId:itemId:)`
  - `OrderRepository.setPriceList(orderId:priceListId:staffId:)`
  - `Order.priceListId: UUID?`

- [ ] **Step 1: Write the failing test**

```swift
// Packages/EMCore/Tests/EMCoreTests/PriceListTests.swift
import Foundation
import Testing
@testable import EMCore

@Suite("Listini")
struct PriceListTests {
    private func item(_ name: String, cents: Int, id: UUID = UUID()) -> MenuItem {
        MenuItem(id: id, categoryId: UUID(), name: name, priceCents: cents,
                 vatRate: 10, department: "cucina", variants: [], allergens: [],
                 soldOut: false, sort: 0)
    }

    @Test("Il prezzo di listino sostituisce quello di menù")
    func overridesPrice() {
        let margherita = item("Margherita", cents: 800)
        let caffe = item("Caffè", cents: 120)
        let listino = [margherita.id: 500]

        let applicati = applyPriceList(listino, to: [margherita, caffe])

        #expect(applicati.first { $0.id == margherita.id }?.priceCents == 500)
        #expect(applicati.first { $0.id == caffe.id }?.priceCents == 120)
    }

    @Test("Senza override il menù resta identico, oggetto per oggetto")
    func emptyListChangesNothing() {
        let piatti = [item("Margherita", cents: 800), item("Caffè", cents: 120)]
        #expect(applyPriceList([:], to: piatti) == piatti)
    }

    @Test("L'override tocca il prezzo e nient'altro: IVA, reparto e allergeni restano")
    func keepsEverythingElse() {
        let piatto = item("Margherita", cents: 800)
        let applicato = try! #require(applyPriceList([piatto.id: 500], to: [piatto]).first)
        #expect(applicato.vatRate == piatto.vatRate)
        #expect(applicato.department == piatto.department)
        #expect(applicato.allergens == piatto.allergens)
        #expect(applicato.soldOut == piatto.soldOut)
    }

    @Test("Un listino si decodifica dal JSON del database")
    func decodesFromDatabase() throws {
        let json = """
        {"id":"3F2504E0-4F89-11D3-9A0C-0305E82C3301","name":"Delivery",
         "channel":"delivery","active_from":null,"active_to":null,
         "weekdays":null,"is_default":false}
        """
        let listino = try JSONDecoder().decode(PriceList.self, from: Data(json.utf8))
        #expect(listino.name == "Delivery")
        #expect(listino.channel == .delivery)
        #expect(listino.isDefault == false)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd Packages/EMCore && swift test --filter Listini`
Expected: FAIL in compilazione — `cannot find 'applyPriceList' in scope`, `cannot find type 'PriceList'`.

- [ ] **Step 3: Write the models and the pure function**

```swift
// Packages/EMCore/Sources/EMCore/PriceListModels.swift
import Foundation

/// Un listino: un insieme di prezzi che sostituisce quello di menù per una
/// fascia oraria, un canale o entrambi.
///
/// Chi vale, dato canale e istante, lo decide il database
/// (`resolve_price_list`): qui non c'è una seconda copia di quella regola, e non
/// deve essercene una — un prezzo che nasce in due posti prima o poi nasce
/// diverso.
public struct PriceList: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    /// Il nome mostrato nel picker ("Pranzo", "Delivery").
    public let name: String
    /// Il canale di cui è il listino di default; `nil` se vale per tutti.
    public let channel: OrderChannel?
    /// L'inizio della fascia oraria come lo tiene Postgres (`"18:00:00"`);
    /// `nil` se il listino vale a ogni ora.
    public let activeFrom: String?
    /// La fine della fascia oraria; `nil` insieme ad ``activeFrom``.
    public let activeTo: String?
    /// I giorni ISO in cui vale (1 = lunedì … 7 = domenica); `nil` = tutti.
    public let weekdays: [Int]?
    /// `true` per il listino che vale quando nessun altro si applica.
    public let isDefault: Bool

    public init(id: UUID, name: String, channel: OrderChannel? = nil,
                activeFrom: String? = nil, activeTo: String? = nil,
                weekdays: [Int]? = nil, isDefault: Bool = false) {
        self.id = id
        self.name = name
        self.channel = channel
        self.activeFrom = activeFrom
        self.activeTo = activeTo
        self.weekdays = weekdays
        self.isDefault = isDefault
    }

    enum CodingKeys: String, CodingKey {
        case id, name, channel, weekdays
        case activeFrom = "active_from"
        case activeTo = "active_to"
        case isDefault = "is_default"
    }
}

/// Il prezzo di un piatto dentro un listino.
public struct PriceListItem: Codable, Sendable, Equatable, Hashable {
    public let priceListId: UUID
    public let menuItemId: UUID
    /// Il prezzo in centesimi interi che sostituisce quello di menù.
    public let priceCents: Int

    public init(priceListId: UUID, menuItemId: UUID, priceCents: Int) {
        self.priceListId = priceListId
        self.menuItemId = menuItemId
        self.priceCents = priceCents
    }

    enum CodingKeys: String, CodingKey {
        case priceListId = "price_list_id"
        case menuItemId = "menu_item_id"
        case priceCents = "price_cents"
    }
}

/// Applica gli override di un listino a un menù, per mostrare in sala il prezzo
/// che si pagherà davvero.
///
/// È l'unica cosa che il client fa con i listini: **non** decide quale listino
/// valga (lo fa il database) e **non** ricalcola il conto (i prezzi delle righe
/// li congela `snapshot_order_line`). Serve solo perché il tasto del piatto e la
/// riga del conto dicano lo stesso numero.
/// - Parameters:
///   - overrides: I prezzi del listino, per identificativo di piatto.
///   - items: Il menù come sta a database.
/// - Returns: Lo stesso menù con i prezzi sostituiti dove il listino li copre.
public func applyPriceList(_ overrides: [UUID: Int], to items: [MenuItem]) -> [MenuItem] {
    guard !overrides.isEmpty else { return items }
    return items.map { item in
        guard let prezzo = overrides[item.id], prezzo != item.priceCents else { return item }
        return MenuItem(id: item.id, categoryId: item.categoryId, name: item.name,
                        priceCents: prezzo, vatRate: item.vatRate,
                        department: item.department, variants: item.variants,
                        allergens: item.allergens, soldOut: item.soldOut,
                        soldOutAt: item.soldOutAt, sort: item.sort)
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd Packages/EMCore && swift test --filter Listini`
Expected: PASS, 4 test.

- [ ] **Step 5: Add the repository methods**

In coda a `MenuRepository`, prima della graffa di chiusura:

```swift
    /// I listini configurati, in ordine di nome.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func priceLists() async throws -> [PriceList] {
        try await client.from("price_lists").select().order("name").execute().value
    }

    /// I prezzi di un listino.
    /// - Parameter listId: Il ``PriceList`` di cui leggere gli override.
    public func priceListItems(listId: UUID) async throws -> [PriceListItem] {
        try await client.from("price_list_items").select()
            .eq("price_list_id", value: listId).execute().value
    }

    /// I prezzi di un listino in forma pronta per ``applyPriceList(_:to:)``.
    public func priceOverrides(listId: UUID) async throws -> [UUID: Int] {
        Dictionary(uniqueKeysWithValues:
            try await priceListItems(listId: listId).map { ($0.menuItemId, $0.priceCents) })
    }

    /// Crea o aggiorna un listino. `id` lo genera il chiamante, come per le
    /// categorie di menù: un `upsert` copre entrambi i casi.
    /// - Throws: Un errore di rete, o `42501` se la postazione non è admin.
    @discardableResult
    public func savePriceList(_ list: PriceList) async throws -> PriceList {
        try await client.from("price_lists").upsert(list).select().single().execute().value
    }

    /// Elimina un listino e i suoi prezzi (cascata sul database).
    /// Gli ordini che lo citavano restano validi: hanno il prezzo congelato sulle
    /// righe, e `orders.price_list_id` diventa un riferimento a nulla solo se
    /// qualcuno lo cancella — per questo il database lo vieta finché ci sono
    /// ordini che lo puntano, ed è giusto così.
    public func deletePriceList(id: UUID) async throws {
        _ = try await client.from("price_lists").delete().eq("id", value: id).execute()
    }

    /// Imposta il prezzo di un piatto dentro un listino.
    public func setListPrice(listId: UUID, itemId: UUID, cents: Int) async throws {
        _ = try await client.from("price_list_items")
            .upsert(PriceListItem(priceListId: listId, menuItemId: itemId, priceCents: cents))
            .execute()
    }

    /// Toglie l'override: il piatto torna al prezzo di menù su quel listino.
    public func removeListPrice(listId: UUID, itemId: UUID) async throws {
        _ = try await client.from("price_list_items").delete()
            .eq("price_list_id", value: listId)
            .eq("menu_item_id", value: itemId).execute()
    }
```

In coda a `OrderRepository`:

```swift
    /// Cambia a mano il listino di un ordine aperto.
    ///
    /// Vale **da qui in avanti**: le righe già inviate hanno il prezzo congelato.
    /// Il server pretende il permesso `prezzo_libero` su `staffId` e risponde
    /// `42501` a chi non ce l'ha: la decisione non è del client.
    /// - Throws: Un errore di rete o dell'RPC (`42501` senza permesso, `23514`
    ///   se l'ordine non è aperto).
    public func setPriceList(orderId: UUID, priceListId: UUID?, staffId: UUID?) async throws {
        struct Params: Encodable {
            let p_order_id: UUID; let p_price_list_id: UUID?; let p_staff_id: UUID?
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_order_id, forKey: .p_order_id)
                try c.encode(p_price_list_id, forKey: .p_price_list_id)
                try c.encode(p_staff_id, forKey: .p_staff_id)
            }
            enum CodingKeys: String, CodingKey {
                case p_order_id, p_price_list_id, p_staff_id
            }
        }
        _ = try await client.rpc("set_order_price_list", params: Params(
            p_order_id: orderId, p_price_list_id: priceListId,
            p_staff_id: staffId)).execute()
    }
```

In `OrderModels.swift`, dentro `Order`: aggiungi la proprietà, la chiave e la riga nel decoder personalizzato (che c'è già per `cover_charge_cents`):

```swift
    /// Il listino con cui l'ordine è nato, congelato all'apertura; `nil` per gli
    /// ordini aperti prima dei listini e per chi vende ai prezzi di menù.
    public let priceListId: UUID?
```
```swift
        case priceListId = "price_list_id"
```
```swift
        priceListId = try c.decodeIfPresent(UUID.self, forKey: .priceListId)
```

- [ ] **Step 6: Show the price list in presa comanda**

In `OrderTakingView`, il menù caricato passa da `applyPriceList` e la toolbar guadagna il picker. Il listino corrente si legge dall'ordine aperto del tavolo con `OrderRepository.order(id:)`.

**Da dove viene `orderId`.** La vista conosce il tavolo, non necessariamente l'ordine: apri il file e usa l'identificativo dell'ordine aperto se già ce l'ha (lo passa `SalaFlowModel` quando si entra da un tavolo occupato). Se non ce l'ha, ottienilo con `OrderRepository.openOrder(tableId:covers:waiterId:)`, che è idempotente — su un tavolo già aperto restituisce l'ordine esistente invece di crearne un secondo (`orders_one_open_per_table`). Il picker ha comunque bisogno di un ordine su cui scrivere: il listino sta sull'ordine e non sulla postazione, altrimenti due camerieri sullo stesso tavolo venderebbero a due prezzi.

```swift
    @State private var listini: [PriceList] = []
    @State private var listinoCorrente: UUID?
    @State private var prezziListino: [UUID: Int] = [:]

    /// Il menù con i prezzi del listino in corso: il tasto del piatto e la riga
    /// del conto devono dire lo stesso numero.
    private var menuMostrato: [MenuItem] { applyPriceList(prezziListino, to: items) }
```

```swift
    private func caricaListino() async {
        let menu = MenuRepository(client: client)
        listini = (try? await menu.priceLists()) ?? []
        if let orderId, let ordine = try? await OrderRepository(client: client).order(id: orderId) {
            listinoCorrente = ordine.priceListId
        }
        // Niente `flatMap` con una closure async: non compila. Un `if let` e via.
        if let listinoCorrente {
            prezziListino = (try? await menu.priceOverrides(listId: listinoCorrente)) ?? [:]
        } else {
            prezziListino = [:]
        }
    }

    /// Cambia listino a mano. Il tavolo dev'essere già aperto: il listino sta
    /// sull'ordine, non sulla postazione, altrimenti due camerieri sullo stesso
    /// tavolo venderebbero a due prezzi.
    private func cambiaListino(_ nuovo: UUID?) async {
        guard let orderId else { return }
        do {
            try await OrderRepository(client: client)
                .setPriceList(orderId: orderId, priceListId: nuovo, staffId: staff?.id)
            listinoCorrente = nuovo
            await caricaListino()
        } catch {
            avviso = String(localized: "Il cambio listino non è permesso a questa persona.",
                            bundle: .module)
        }
    }
```

Nella toolbar, accanto ai controlli esistenti:

```swift
            ToolbarItem(placement: .secondaryAction) {
                Picker(String(localized: "Listino", bundle: .module),
                       selection: Binding(get: { listinoCorrente },
                                          set: { nuovo in Task { await cambiaListino(nuovo) } })) {
                    Text(String(localized: "Prezzi di menù", bundle: .module)).tag(UUID?.none)
                    ForEach(listini) { Text($0.name).tag(UUID?.some($0.id)) }
                }
            }
```

E dove la griglia dei piatti legge `items`, sostituisci con `menuMostrato`; aggiungi `await caricaListino()` nel `.task` che già carica il menù.

- [ ] **Step 7: Run everything**

Run: `cd Packages/EMCore && swift test && cd ../EMOrderTaking && swift test`
Expected: PASS.

Run: `xcodegen generate && xcodebuild -project EasyManager.xcodeproj -scheme EasyManager -destination 'generic/platform=iOS Simulator' build | tail -3`
Expected: BUILD SUCCEEDED.

- [ ] **Step 8: Commit**

```bash
git add Packages/EMCore Packages/EMOrderTaking
git commit -m "feat(comande): la sala vede il prezzo del listino, non quello di menu'"
```

---

### Task 3: L'editor dei listini in admin

Un listino che si crea solo in SQL è un listino che non esiste: è la stessa lezione del Piano 9 sull'editor di menù. Il titolare deve poter creare "Delivery", metterci dentro i piatti che costano diverso, e vederlo applicato senza chiamare nessuno.

**Files:**
- Create: `App/Sections/ListiniView.swift`
- Modify: `App/Sections/MenuListView.swift` (una voce che porta ai listini, come per il coperto delle sale)
- Test: `AppTests/ListiniViewTests.swift` (create)

**Interfaces:**
- Consumes: `PriceList`, `PriceListItem`, `MenuRepository.priceLists()/.priceListItems(listId:)/.savePriceList(_:)/.setListPrice(listId:itemId:cents:)/.removeListPrice(listId:itemId:)/.deletePriceList(id:)`, `MenuRepository.items()`, `Money(euroText:)`.
- Produces: `ListiniView.validate(_:) -> ListiniView.Problema?` (funzione pura, testabile senza montare la view).

- [ ] **Step 1: Write the failing test**

```swift
// AppTests/ListiniViewTests.swift
import Testing
import Foundation
import EMCore
@testable import EasyManager

@Suite("Editor listini")
struct ListiniViewTests {
    private func listino(name: String = "Pranzo", from: String? = nil, to: String? = nil,
                         weekdays: [Int]? = nil) -> PriceList {
        PriceList(id: UUID(), name: name, channel: nil,
                  activeFrom: from, activeTo: to, weekdays: weekdays, isDefault: false)
    }

    @Test("Un listino senza nome non si salva")
    func rejectsEmptyName() {
        #expect(ListiniView.validate(listino(name: "   ")) == .nomeMancante)
    }

    @Test("Una fascia oraria a metà non si salva: o entrambe o nessuna")
    func rejectsHalfWindow() {
        #expect(ListiniView.validate(listino(from: "18:00:00", to: nil)) == .fasciaIncompleta)
        #expect(ListiniView.validate(listino(from: nil, to: "22:00:00")) == .fasciaIncompleta)
    }

    @Test("Un elenco di giorni vuoto non si salva: vuoto vuol dire mai")
    func rejectsEmptyWeekdays() {
        #expect(ListiniView.validate(listino(weekdays: [])) == .giorniVuoti)
    }

    @Test("Una fascia a cavallo di mezzanotte è valida, non è un errore di battitura")
    func acceptsOvernightWindow() {
        #expect(ListiniView.validate(listino(from: "22:00:00", to: "02:00:00")) == nil)
    }

    @Test("Un listino completo passa")
    func acceptsComplete() {
        #expect(ListiniView.validate(listino(from: "12:00:00", to: "15:00:00",
                                             weekdays: [1, 2, 3, 4, 5])) == nil)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodegen generate && xcodebuild test -project EasyManager.xcodeproj -scheme EasyManager -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:EasyManagerTests/ListiniViewTests`
Expected: FAIL in compilazione — `cannot find 'ListiniView' in scope`.

- [ ] **Step 3: Write the view**

```swift
// App/Sections/ListiniView.swift
import SwiftUI
import EMCore
import EMHardwareKit

/// I listini del locale: si creano, si datano (fascia oraria, giorni, canale) e
/// si riempiono di prezzi.
///
/// Vive nella sezione Menù del ruolo admin, accanto al coperto delle sale: scrive
/// su `price_lists` e `price_list_items`, che hanno la policy `admin_write_*`.
/// Da un'altra postazione il server risponde `42501` e il salvataggio si ferma
/// con un avviso, senza chiudere la scheda.
struct ListiniView: View {
    /// Perché un listino non è salvabile.
    enum Problema: Equatable { case nomeMancante, fasciaIncompleta, giorniVuoti }

    /// Controlla un listino prima del salvataggio.
    ///
    /// `nonisolated` per necessità, non per gusto: `View` è `@MainActor` e un
    /// membro statico che ne eredita l'isolamento fa cadere il controllo
    /// dinamico dell'esecutore nei test, che non montano la view.
    nonisolated static func validate(_ list: PriceList) -> Problema? {
        if list.name.trimmingCharacters(in: .whitespaces).isEmpty { return .nomeMancante }
        if (list.activeFrom == nil) != (list.activeTo == nil) { return .fasciaIncompleta }
        if let giorni = list.weekdays, giorni.isEmpty { return .giorniVuoti }
        return nil
    }

    let client: SupabaseClient

    @State private var listini: [PriceList] = []
    @State private var piatti: [MenuItem] = []
    @State private var avviso: String?

    var body: some View {
        List {
            Section("Listini") {
                ForEach(listini) { listino in
                    NavigationLink(value: listino) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(listino.name).font(.headline)
                            Text(descrizione(listino))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { indici in
                    Task { await elimina(indici.map { listini[$0].id }) }
                }
            }
            if let avviso {
                Section { Text(avviso).foregroundStyle(.red) }
            }
        }
        .overlay {
            if listini.isEmpty {
                ContentUnavailableView("Nessun listino", systemImage: "eurosign.arrow.circlepath",
                    description: Text("Senza listini si vende ai prezzi di menù, ovunque e a ogni ora."))
            }
        }
        .navigationTitle("Listini")
        .navigationDestination(for: PriceList.self) { listino in
            PrezziListinoView(client: client, listino: listino, piatti: piatti)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Nuovo", systemImage: "plus") { Task { await crea() } }
            }
        }
        .task { await carica() }
    }

    /// "Delivery · sempre" oppure "Pranzo · 12:00-15:00 · lun-ven".
    private func descrizione(_ l: PriceList) -> String {
        var pezzi: [String] = []
        if let canale = l.channel { pezzi.append(canale.rawValue) }
        if let da = l.activeFrom, let a = l.activeTo {
            pezzi.append("\(da.prefix(5))-\(a.prefix(5))")
        }
        if let giorni = l.weekdays {
            let nomi = ["lun", "mar", "mer", "gio", "ven", "sab", "dom"]
            pezzi.append(giorni.sorted().compactMap { nomi[safe: $0 - 1] }.joined(separator: " "))
        }
        if l.isDefault { pezzi.append(String(localized: "predefinito")) }
        return pezzi.isEmpty ? String(localized: "sempre") : pezzi.joined(separator: " · ")
    }

    private func carica() async {
        let menu = MenuRepository(client: client)
        listini = (try? await menu.priceLists()) ?? []
        piatti = (try? await menu.items()) ?? []
    }

    private func crea() async {
        let nuovo = PriceList(id: UUID(), name: String(localized: "Nuovo listino"))
        await salva(nuovo)
    }

    private func salva(_ listino: PriceList) async {
        if let problema = Self.validate(listino) {
            avviso = messaggio(problema); return
        }
        do {
            _ = try await MenuRepository(client: client).savePriceList(listino)
            avviso = nil
            await carica()
        } catch {
            avviso = String(localized: "Il salvataggio è stato rifiutato: solo la postazione admin può toccare i listini.")
        }
    }

    private func elimina(_ ids: [UUID]) async {
        do {
            for id in ids { try await MenuRepository(client: client).deletePriceList(id: id) }
            await carica()
        } catch {
            // Un listino citato da un ordine non si cancella: lo storico non si riscrive.
            avviso = String(localized: "Questo listino è usato da ordini esistenti e non si può cancellare.")
        }
    }

    private func messaggio(_ p: Problema) -> String {
        switch p {
        case .nomeMancante: String(localized: "Il listino ha bisogno di un nome.")
        case .fasciaIncompleta: String(localized: "La fascia oraria vuole inizio e fine, o nessuno dei due.")
        case .giorniVuoti: String(localized: "Nessun giorno selezionato vuol dire mai: togli il filtro o scegline uno.")
        }
    }
}

/// I prezzi dentro un listino: un piatto per riga, il prezzo di menù come
/// segnaposto e un campo per l'override. Svuotare il campo toglie l'override.
struct PrezziListinoView: View {
    let client: SupabaseClient
    let listino: PriceList
    let piatti: [MenuItem]

    @State private var prezzi: [UUID: Int] = [:]
    @State private var avviso: String?

    var body: some View {
        List(piatti) { piatto in
            HStack {
                Text(piatto.name)
                Spacer()
                Text("€ \(Money(cents: piatto.priceCents).formatted())")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                TextField("—", text: campo(piatto.id))
                    .multilineTextAlignment(.trailing)
                    .frame(width: 90)
                    .monospacedDigit()
            }
        }
        .navigationTitle(listino.name)
        .task { prezzi = (try? await MenuRepository(client: client)
                            .priceOverrides(listId: listino.id)) ?? [:] }
        .overlay(alignment: .bottom) {
            if let avviso { Text(avviso).font(.footnote).foregroundStyle(.red).padding() }
        }
    }

    /// Il campo di un piatto: legge i centesimi, scrive solo se il testo è un
    /// importo valido. `Money(euroText:)` conosce i separatori della lingua e
    /// rifiuta il resto — un prezzo non si indovina.
    private func campo(_ itemId: UUID) -> Binding<String> {
        Binding(
            get: { prezzi[itemId].map { Money(cents: $0).formatted() } ?? "" },
            set: { testo in
                let repo = MenuRepository(client: client)
                if testo.trimmingCharacters(in: .whitespaces).isEmpty {
                    prezzi[itemId] = nil
                    Task { try? await repo.removeListPrice(listId: listino.id, itemId: itemId) }
                } else if let importo = Money(euroText: testo) {
                    prezzi[itemId] = importo.cents
                    Task {
                        do { try await repo.setListPrice(listId: listino.id, itemId: itemId,
                                                         cents: importo.cents) }
                        catch { avviso = String(localized: "Prezzo non salvato: postazione non admin.") }
                    }
                }
            })
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `xcodegen generate && xcodebuild test -project EasyManager.xcodeproj -scheme EasyManager -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:EasyManagerTests/ListiniViewTests`
Expected: PASS, 5 test.

- [ ] **Step 5: Reach it from the Menù section**

In `MenuListView`, accanto alla voce che porta al coperto delle sale (`CopertoSaleView`), aggiungi:

```swift
                NavigationLink {
                    ListiniView(client: client)
                } label: {
                    Label("Listini", systemImage: "eurosign.arrow.circlepath")
                }
```

- [ ] **Step 6: Full verify**

Run: `EM_IT=1 ./scripts/verify.sh`
Expected: `VERIFY OK`, incluso `LISTINI DB OK`.

Smoke manuale: admin crea il listino "Delivery" con canale delivery e la Margherita a 12,00 €; un ordine importato da delivery la fattura 12,00 €, un tavolo di sala la fattura 8,00 €.

- [ ] **Step 7: Commit**

```bash
git add App/Sections/ListiniView.swift App/Sections/MenuListView.swift AppTests/ListiniViewTests.swift
git commit -m "feat(admin): i listini si creano e si riempiono dall'app"
```

---
### Task 4: Il banco — scontrini che si parcheggiano e si richiamano

Al banco: stai battendo, arriva qualcuno che vuole solo il caffè, metti da parte il conto in corso, incassi il veloce, riprendi (§1.4). Oggi il checkout è sempre legato a un ordine legato a un tavolo, e il banco puro non ha un posto dove stare.

**La scelta lazy, dichiarata:** non si aprono ordini senza tavolo. Si marca una sala come banco (`rooms.is_counter`), i suoi "tavoli" diventano gli slot di parcheggio, e **tutto il resto funziona senza toccare una riga**: `open_order`, `submit_order`, routing di stampa, KDS, split, coperto, incasso. L'unico indice che serviva — «un conto aperto per slot» — esiste già (`orders_one_open_per_table`), e il limite naturale di 4-5 parcheggi è il numero di slot che il titolare crea.

```
ponytail: il banco e' una sala nascosta con N slot. Il tetto e' N: oltre, servono
ordini con table_id null e un canale 'banco', che vuol dire riscrivere submit_order.
```

**Files:**
- Create: `supabase/migrations/00019_banco.sql`
- Create: `scripts/check_banco_db.sh`
- Modify: `scripts/verify.sh` (aggancio harness)
- Modify: `Packages/EMCore/Sources/EMCore/OrderModels.swift` (`Room.isCounter`, `TableStatus.isCounter`)
- Modify: `Packages/EMCore/Sources/EMCore/OrderRepository.swift` (in coda: `cancelOrder`)
- Modify: `Packages/EMFloorPlanManager/Sources/EMFloorPlanManager/FloorPlanModel.swift` (la mappa salta le sale banco)
- Modify: `App/Sections/ContiView.swift` (barra dei conti parcheggiati)
- Modify: `App/Sections/CopertoSaleView.swift` (interruttore «sala banco»)
- Test: `Packages/EMFloorPlanManager/Tests/EMFloorPlanManagerTests/CounterRoomTests.swift` (create)

**Interfaces:**
- Consumes: `rooms`, `tables`, `orders`, `table_status`, `open_order` (Task 1).
- Produces:
  - `rooms.is_counter boolean not null default false`
  - `table_status.is_counter` (colonna in coda alla vista)
  - `cancel_order(p_order_id uuid) returns void`
  - `Room.isCounter: Bool`, `TableStatus.isCounter: Bool`
  - `OrderRepository.cancelOrder(_ orderId: UUID) async throws`

- [ ] **Step 1: Write the failing harness**

```bash
# scripts/check_banco_db.sh
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00019_banco: la sala banco, i suoi slot, e
# l'annullamento di un conto parcheggiato.
source "$(dirname "$0")/db_assert.sh"

assert t "una sala puo' dichiararsi banco" "
begin;
insert into rooms (name, is_counter) values ('Banco', true) returning is_counter;
rollback;"

assert f "una sala normale non lo e'" "
begin;
insert into rooms (name) values ('Sala prova') returning is_counter;
rollback;"

assert t "la vista dei tavoli dice se lo slot e' di banco" "
begin;
do \$\$
declare v_room uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1);
  perform set_config('em19.room', v_room::text, true);
end \$\$;
select is_counter from table_status where room_id = current_setting('em19.room')::uuid;
rollback;"

# Il banco non e' un caso speciale: un conto parcheggiato si apre, si riempie e
# si incassa dalle stesse funzioni di un tavolo qualunque.
assert 1 "uno slot di banco apre un conto come un tavolo qualunque" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1) returning id into v_table;
  perform set_config('em19.table', v_table::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
begin
  perform submit_order(gen_random_uuid(), current_setting('em19.table')::uuid, 1,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Bruschetta'),
      'quantity', 1)));
end \$\$;
select count(*) from orders
 where table_id = current_setting('em19.table')::uuid and status = 'aperto';
rollback;"

assert 1 "piu' slot = piu' conti parcheggiati insieme" "
begin;
do \$\$
declare v_room uuid; v_b1 uuid; v_b2 uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1) returning id into v_b1;
  insert into tables (room_id, name, seats) values (v_room, 'B2', 1) returning id into v_b2;
  perform set_config('em19.room', v_room::text, true);
  perform set_config('em19.b1', v_b1::text, true);
  perform set_config('em19.b2', v_b2::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
begin
  perform open_order(current_setting('em19.b1')::uuid, 1, null);
  perform open_order(current_setting('em19.b2')::uuid, 1, null);
end \$\$;
select count(distinct id) - 1 from orders o
 join tables t on t.id = o.table_id
 where t.room_id = current_setting('em19.room')::uuid and o.status = 'aperto';
rollback;"

# «Svuotare uno scontrino»: il conto sbagliato si annulla, non si cancella.
assert annullato "un conto parcheggiato si annulla e lo slot torna libero" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1) returning id into v_table;
  perform set_config('em19.table', v_table::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_order uuid;
begin
  v_order := open_order(current_setting('em19.table')::uuid, 1, null);
  perform cancel_order(v_order);
  perform set_config('em19.order', v_order::text, true);
end \$\$;
select status from orders where id = current_setting('em19.order')::uuid;
rollback;"

assert 0 "annullato lo slot risulta libero nella vista" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1) returning id into v_table;
  perform set_config('em19.table', v_table::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
begin
  perform cancel_order(open_order(current_setting('em19.table')::uuid, 1, null));
end \$\$;
select count(*) from table_status
 where table_id = current_setting('em19.table')::uuid and occupied;
rollback;"

# Un conto gia' incassato non si annulla: sarebbe la porta per far sparire soldi
# gia' battuti su un documento fiscale.
assert_sql_fails_with 23514 "un conto con incassi sopra non si annulla" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1) returning id into v_table;
  perform set_config('em19.table', v_table::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_order uuid;
begin
  v_order := open_order(current_setting('em19.table')::uuid, 1, null);
  perform submit_order(gen_random_uuid(), current_setting('em19.table')::uuid, 1, null,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Bruschetta'),
      'quantity', 1)));
  perform record_payment(v_order, 'contanti', 100, null, null, null, null);
  perform cancel_order(v_order);
end \$\$;
rollback;"

assert_sql_fails_with 42501 "la cucina non annulla i conti" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cucina\"}}';
set local role authenticated;
select cancel_order(gen_random_uuid());
rollback;"

# La colonna nuova di rooms nasce protetta dal guardiano fail-closed di 00015:
# senza ruolo admin non si tocca. Si riapre la policy dentro la transazione per
# provare che la seconda linea di difesa c'e'.
assert_sql_fails_with 42501 "il flag banco non si cambia senza essere admin" "
begin;
do \$\$
declare v_room uuid;
begin
  insert into rooms (name) values ('Prova banco') returning id into v_room;
  perform set_config('em19.room', v_room::text, true);
end \$\$;
create policy prova_sala_rooms on rooms for update to authenticated
  using (station_role() = 'sala') with check (station_role() = 'sala');
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
update rooms set is_counter = true where id = current_setting('em19.room')::uuid;
rollback;"

echo "BANCO DB OK"
```

```bash
chmod +x scripts/check_banco_db.sh
```

- [ ] **Step 2: Run the harness to verify it fails**

Run: `./scripts/check_banco_db.sh`
Expected: FAIL alla prima asserzione — `column "is_counter" of relation "rooms" does not exist`.

- [ ] **Step 3: Write the migration**

```sql
-- supabase/migrations/00019_banco.sql
--
-- Il servizio al banco: si batte un conto, arriva chi vuole solo il caffe', si
-- mette da parte il primo, si incassa il veloce, si riprende.
--
-- Nessuna entita' nuova. Una sala si dichiara «banco»: i suoi tavoli sono gli
-- slot di parcheggio, e tutto il resto — apertura, comanda, stampa, KDS, split,
-- incasso — continua a funzionare com'e'. L'indice `orders_one_open_per_table`
-- garantisce gia' un conto per slot, e il numero di parcheggi possibili e' il
-- numero di slot che il titolare crea.
--
-- Il prezzo di questa scelta: oltre gli slot creati non si parcheggia. Per un
-- banco vero sono quattro o cinque, e chi ne volesse infiniti dovrebbe passare a
-- ordini senza tavolo, cioe' riscrivere submit_order. Non vale il cambio.

alter table rooms add column is_counter boolean not null default false;

-- La vista dice a chi disegna se quella riga e' uno slot di banco: la mappa di
-- sala li salta, la cassa mostra solo quelli. `create or replace view` ammette
-- di aggiungere colonne in coda, non di cambiarne di esistenti: il corpo e'
-- quello di 00013 (ultima versione della vista) con la join su `rooms` e
-- `rm.is_counter` in fondo alla select.
create or replace view table_status with (security_invoker = true) as
select t.id as table_id, t.room_id, t.name, t.seats, t.pos_x, t.pos_y, t.shape,
       o.id as order_id, o.covers, o.opened_at,
       (o.id is not null) as occupied,
       r.starts_at as reserved_at,
       r.customer_name as reserved_name,
       coalesce(p.ready_count, 0) as ready_count,
       rm.is_counter
from tables t
join rooms rm on rm.id = t.room_id
left join orders o on o.table_id = t.id and o.status = 'aperto'
left join lateral (
  select rr.starts_at, rr.customer_name
  from reservations rr
  where rr.table_id = t.id
    and rr.status in ('attesa','confermata')
    and rr.starts_at between now() - interval '30 minutes' and now() + interval '3 hours'
  order by rr.starts_at
  limit 1
) r on true
left join lateral (
  select count(*)::int as ready_count
  from order_lines l
  where l.order_id = o.id and l.status = 'pronta'
) p on true;
grant select on table_status to authenticated;
revoke all on table table_status from anon;

-- «Svuotare uno scontrino»: il conto sbagliato si annulla.
--
-- Non si cancella: le righe sono gia' passate in cucina e nel magazzino, e un
-- delete le farebbe sparire dallo storico come se non fossero mai esistite. Un
-- conto con incassi sopra non si annulla affatto — quello e' un reso (Task 8),
-- che e' un documento fiscale, non una gomma da cancellare.
create or replace function cancel_order(p_order_id uuid)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('sala','cassa','admin') then
    raise exception 'ruolo non autorizzato ad annullare un conto' using errcode = '42501';
  end if;
  if exists (select 1 from payments where order_id = p_order_id) then
    raise exception 'un conto con incassi registrati non si annulla: si fa un reso'
      using errcode = '23514';
  end if;
  update orders set status = 'annullato', closed_at = now()
   where id = p_order_id and status = 'aperto';
  if not found then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;
end;
$$;
revoke execute on function cancel_order(uuid) from public, anon;
grant execute on function cancel_order(uuid) to authenticated;
```

> Il corpo qui sopra è copiato da `supabase/migrations/00013_pass_badge.sql:7-31`, l'ultima migrazione che ridefinisce la vista, con due sole aggiunte: `join rooms rm on rm.id = t.room_id` e `rm.is_counter` in fondo alla select. Se nel frattempo una migrazione più recente l'avesse ridefinita ancora, vince quella: si riparte dal suo corpo e si aggiungono le stesse due righe.

- [ ] **Step 4: Run the harness to verify it passes**

Run: `supabase db reset && ./scripts/check_banco_db.sh`
Expected: `BANCO DB OK`.

Run: `./scripts/check_orders_db.sh && ./scripts/check_reservations_db.sh && ./scripts/check_kitchen_db.sh`
Expected: OK — sono gli harness che leggono `table_status`.

- [ ] **Step 5: Write the failing Swift test**

```swift
// Packages/EMFloorPlanManager/Tests/EMFloorPlanManagerTests/CounterRoomTests.swift
import Foundation
import Testing
import EMCore
@testable import EMFloorPlanManager

@Suite("Sale banco")
@MainActor
struct CounterRoomTests {
    @Test("La mappa di sala non disegna le sale di banco né i loro slot")
    func hidesCounterRooms() {
        let sala = Room(id: UUID(), name: "Sala", sort: 0)
        let banco = Room(id: UUID(), name: "Banco", sort: 1, isCounter: true)
        let tavolo = TableStatus.preview("1", seats: 2, occupied: false, room: sala.id)
        let slot = TableStatus.preview("B1", seats: 1, occupied: true,
                                       room: banco.id, isCounter: true)

        let model = FloorPlanModel()
        model.apply(rooms: [sala, banco], tables: [tavolo, slot])

        #expect(model.rooms.map(\.id) == [sala.id])
        #expect(model.tables.map(\.name) == ["1"])
    }

    @Test("Senza sale di banco la mappa resta quella di prima")
    func keepsEverythingWhenNoCounter() {
        let sala = Room(id: UUID(), name: "Sala", sort: 0)
        let model = FloorPlanModel()
        model.apply(rooms: [sala], tables: TableStatus.previewMix)
        #expect(model.tables.count == TableStatus.previewMix.count)
    }
}
```

- [ ] **Step 6: Run it to verify it fails**

Run: `cd Packages/EMFloorPlanManager && swift test --filter "Sale banco"`
Expected: FAIL in compilazione — `Room` non ha `isCounter`.

- [ ] **Step 7: Implement the Swift side**

In `OrderModels.swift`, `Room` guadagna il campo (con default nell'inizializzatore, così le preview e i widget restano validi):

```swift
    /// `true` per una sala che è il banco: i suoi tavoli sono gli slot dei conti
    /// parcheggiati, e la mappa di sala non la disegna.
    public let isCounter: Bool
```
```swift
    public init(id: UUID, name: String, sort: Int, coverChargeCents: Int = 0,
                isCounter: Bool = false) {
        self.id = id
        self.name = name
        self.sort = sort
        self.coverChargeCents = coverChargeCents
        self.isCounter = isCounter
    }
```
```swift
        case isCounter = "is_counter"
```

`Room` ha il decoder sintetizzato: `isCounter` non è opzionale, quindi contro un database non migrato la lettura delle sale fallirebbe. Come per `ready_count` e `cover_charge_cents`, si scrive il decoder a mano con «manca = falso»:

```swift
    /// `is_counter` è arrivato dopo (migrazione `00019`): contro un database non
    /// ancora migrato il decoder sintetizzato farebbe fallire il caricamento
    /// della mappa invece di mostrarla senza banco. Qui manca = falso.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        sort = try c.decode(Int.self, forKey: .sort)
        coverChargeCents = try c.decodeIfPresent(Int.self, forKey: .coverChargeCents) ?? 0
        isCounter = try c.decodeIfPresent(Bool.self, forKey: .isCounter) ?? false
    }
```

In `TableStatus`: campo `public let isCounter: Bool`, parametro `isCounter: Bool = false` in coda all'inizializzatore, `case isCounter = "is_counter"` e nel decoder `isCounter = try c.decodeIfPresent(Bool.self, forKey: .isCounter) ?? false`. Nella `preview(_:seats:occupied:covers:room:)` aggiungi `isCounter: Bool = false` e passalo.

In `FloorPlanModel.apply(rooms:tables:)`, in testa al corpo:

```swift
        // Le sale di banco non stanno sulla mappa: i loro "tavoli" sono slot di
        // parcheggio della cassa, e disegnarli in sala confonderebbe e basta.
        let visibili = rooms.filter { !$0.isCounter }
        let idVisibili = Set(visibili.map(\.id))
        let rooms = visibili
        let tables = tables.filter { idVisibili.contains($0.roomId) }
```

In coda a `OrderRepository`:

```swift
    /// Annulla un conto aperto: le righe restano nello storico, lo slot (o il
    /// tavolo) torna libero. Un conto con incassi registrati non si annulla — il
    /// server risponde `23514` — perché quello è un reso, non una cancellazione.
    /// - Throws: Un errore di rete o dell'RPC.
    public func cancelOrder(_ orderId: UUID) async throws {
        struct Params: Encodable { let p_order_id: UUID }
        _ = try await client.rpc("cancel_order", params: Params(p_order_id: orderId)).execute()
    }
```

- [ ] **Step 8: Run the Swift test**

Run: `cd Packages/EMFloorPlanManager && swift test && cd ../EMCore && swift test`
Expected: PASS.

- [ ] **Step 9: The parked bills bar in cassa**

In `ContiView`, i conti si dividono in due: i tavoli occupati (come oggi) e gli slot di banco, che stanno in cima perché è lì che si lavora al banco.

```swift
    private var occupied: [TableStatus] { tables.filter { $0.occupied && !$0.isCounter } }
    private var parcheggiati: [TableStatus] { tables.filter { $0.occupied && $0.isCounter } }
    private var slotLiberi: [TableStatus] { tables.filter { !$0.occupied && $0.isCounter } }
```

```swift
        List {
            if !parcheggiati.isEmpty || !slotLiberi.isEmpty {
                Section("Banco") {
                    ForEach(parcheggiati) { slot in
                        if let orderId = slot.orderId {
                            NavigationLink(value: orderId) {
                                Label(slot.name, systemImage: "tray.full")
                            }
                            .swipeActions {
                                Button("Svuota", systemImage: "trash", role: .destructive) {
                                    Task { await svuota(orderId) }
                                }
                            }
                        }
                    }
                    ForEach(slotLiberi) { slot in
                        Label(slot.name, systemImage: "tray")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section("Tavoli") {
                ForEach(occupied) { table in
                    // …la ForEach che c'è già oggi, invariata…
                }
            }
        }
```

```swift
    /// «Svuota»: annulla il conto parcheggiato. Chiede conferma perché le righe
    /// sono già andate in cucina; se il conto ha incassi sopra il server rifiuta
    /// e lo si dice, invece di far sparire il bottone.
    private func svuota(_ orderId: UUID) async {
        do {
            try await OrderRepository(client: client).cancelOrder(orderId)
            await load()
        } catch {
            errore = String(localized: "Questo conto ha già degli incassi: si chiude con un reso, non svuotandolo.")
        }
    }
```

(`@State private var errore: String?` e una `Section` che lo mostra in rosso, come nelle altre viste.)

- [ ] **Step 10: The admin switch**

In `CopertoSaleView`, la riga di sala guadagna l'interruttore. Serve un `MenuRepository.setCounterRoom(roomId:isCounter:)`, gemello di `setCoverCharge`:

```swift
    /// Dichiara (o revoca) una sala come banco.
    /// - Throws: Un errore di rete, o `42501` da una postazione non admin.
    public func setCounterRoom(roomId: UUID, isCounter: Bool) async throws {
        struct P: Encodable { let is_counter: Bool }
        _ = try await client.from("rooms").update(P(is_counter: isCounter))
            .eq("id", value: roomId).execute()
    }
```

E in `RigaCoperto`, sotto il campo del coperto:

```swift
            Toggle("Sala banco", isOn: Binding(
                get: { room.isCounter },
                set: { nuovo in Task { await onCounterChange(nuovo) } }))
```

con `let onCounterChange: (Bool) async -> Void` passato da `CopertoSaleView`, che chiama `setCounterRoom` e ricarica. Nel footer della sezione, la frase che spiega cosa cambia:

```swift
                Text("Una sala di banco non compare sulla mappa: i suoi tavoli sono gli slot dove la cassa parcheggia gli scontrini.",
                     bundle: .main)
```

- [ ] **Step 11: Hook the harness and full verify**

In `scripts/verify.sh`, dopo il blocco dei listini:

```bash
  echo "== Banco DB harness =="
  ./scripts/check_banco_db.sh
```

Run: `EM_IT=1 ./scripts/verify.sh`
Expected: `VERIFY OK`, incluso `BANCO DB OK`.

Smoke manuale: admin crea la sala "Banco" con l'interruttore acceso e 4 tavoli B1-B4 → la mappa di sala non li mostra → in Conti compare la sezione Banco con 4 slot liberi → si batte un caffè su B1, si parcheggia tornando indietro, si batte un altro conto su B2, si incassa, si riprende B1.

- [ ] **Step 12: Commit**

```bash
git add supabase/migrations/00019_banco.sql scripts/check_banco_db.sh scripts/verify.sh Packages/EMCore Packages/EMFloorPlanManager App/Sections/ContiView.swift App/Sections/CopertoSaleView.swift
git commit -m "feat(cassa): il banco parcheggia e richiama gli scontrini"
```

---

### Task 5: L'esito della trasmissione entra in `FiscalOutcome`

«Una RT che non trasmette è un problema con l'Agenzia delle Entrate di cui ti accorgi settimane dopo» (§1.7). Oggi `EpsonFiscalRegister` legge il numero di documento e butta tutto il resto della risposta.

Questo task è **solo hardware**: il tipo che descrive l'esito, la domanda da fare alla RT, e la lettura della risposta. Chi lo registra e chi lo mostra vengono dopo.

**⚠️ Da confermare sul dispositivo reale.** I nomi degli elementi Epson qui sotto vengono dal manuale Fiscal ePOS-Print, non da una prova su una FP-81 II. La regola che li rende innocui: **quello che non si riconosce resta `sconosciuto`, mai `ok`**. Un badge «?» manda qualcuno a controllare; un falso «ok» no. Se la RT del locale risponde diversamente, si corregge `EpsonFiscalRegister.transmission(from:)` — è l'unico punto da toccare, ed è coperto da test con risposte finte.

**Files:**
- Modify: `Packages/EMHardwareKit/Sources/EMHardwareKit/FiscalReceipt.swift:77-88` (`FiscalOutcome`) e `:73-85` di `Devices.swift` (protocollo `FiscalRegister`)
- Modify: `Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/FiscalXML.swift` (la query di stato)
- Modify: `Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/EpsonFiscalRegister.swift`
- Test: `Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests/EpsonTransmissionTests.swift` (create)

**Interfaces:**
- Consumes: `FakeEpsonServer` (già nei test del pacchetto), `EPOSResponse.check(_:)`.
- Produces:
  - `enum FiscalTransmission: String, Sendable, Equatable, CaseIterable { case sconosciuto, ok, errore }`
  - `FiscalOutcome.transmission: FiscalTransmission`, `.transmissionDetail: String?`, `.rawResponse: String?`
  - `FiscalRegister.transmissionReport() async throws -> FiscalOutcome` (con implementazione di default che risponde `.sconosciuto`)
  - `FiscalXML.transmissionQuery(operatorID:) -> String`

- [ ] **Step 1: Write the failing test**

```swift
// Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests/EpsonTransmissionTests.swift
import Testing
import EMHardwareKit
@testable import EMEpsonEPOS

@Suite("Esito trasmissione")
struct EpsonTransmissionTests {
    @Test("Una trasmissione riuscita si legge come ok")
    func readsSuccess() async throws {
        let server = try FakeEpsonServer(responding: """
        <response success="true" code="" status="0">
        <addInfo><lastTransmissionOutcome>0</lastTransmissionOutcome>
        <lastTransmissionDate>02/08/2026</lastTransmissionDate></addInfo></response>
        """)
        defer { server.stop() }

        let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
        let esito = try await rt.transmissionReport()
        #expect(esito.transmission == .ok)
        #expect(esito.rawResponse?.contains("lastTransmissionOutcome") == true)
    }

    @Test("Un codice diverso da zero è un errore, e il dettaglio si conserva")
    func readsFailure() async throws {
        let server = try FakeEpsonServer(responding: """
        <response success="true" code="" status="0">
        <addInfo><lastTransmissionOutcome>2</lastTransmissionOutcome>
        <lastTransmissionDate>02/08/2026</lastTransmissionDate></addInfo></response>
        """)
        defer { server.stop() }

        let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
        let esito = try await rt.transmissionReport()
        #expect(esito.transmission == .errore)
        #expect(esito.transmissionDetail?.contains("2") == true)
    }

    @Test("Una risposta che non parla di trasmissione resta sconosciuta, mai ok")
    func unknownIsNeverOK() async throws {
        // È la regola che rende innocuo l'aver dedotto i nomi dal manuale invece
        // che da una FP vera: se cambiano, si vede un "?" e si va a guardare.
        let server = try FakeEpsonServer(responding: #"<response success="true" code="" status="0"/>"#)
        defer { server.stop() }

        let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
        #expect(try await rt.transmissionReport().transmission == .sconosciuto)
    }

    @Test("Una RT che rifiuta la domanda solleva, non risponde 'ok'")
    func deviceRefusalThrows() async throws {
        let server = try FakeEpsonServer(responding: #"<response success="false" code="EPTR_COVER_OPEN" status="4"/>"#)
        defer { server.stop() }

        let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
        await #expect(throws: HardwareError.coverOpen) { _ = try await rt.transmissionReport() }
    }

    @Test("Un driver che non sa rispondere non inventa: sconosciuto")
    func defaultImplementationIsHonest() async throws {
        struct MutoRT: FiscalRegister {
            func receipt(_ r: FiscalReceipt) async throws -> FiscalOutcome {
                FiscalOutcome(documentNumber: "1")
            }
            func dailyClose() async throws {}
            func checkHealth() async throws {}
        }
        #expect(try await MutoRT().transmissionReport().transmission == .sconosciuto)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd Packages/EMEpsonEPOS && swift test --filter "Esito trasmissione"`
Expected: FAIL in compilazione — `value of type 'EpsonFiscalRegister' has no member 'transmissionReport'`.

- [ ] **Step 3: Extend the domain types**

In `FiscalReceipt.swift`, prima di `FiscalOutcome`:

```swift
/// Com'è andata l'ultima trasmissione telematica dei corrispettivi all'Agenzia
/// delle Entrate.
///
/// `sconosciuto` non è un ripiego: è la risposta corretta quando il dispositivo
/// non dice niente di comprensibile. Un badge «?» manda qualcuno a controllare,
/// un falso `ok` lascia scoprire il problema settimane dopo, che è esattamente
/// il guaio che questo tipo esiste per evitare.
public enum FiscalTransmission: String, Sendable, Equatable, CaseIterable {
    /// Il dispositivo non ha riportato un esito interpretabile.
    case sconosciuto
    /// L'ultimo invio è andato a buon fine.
    case ok
    /// L'ultimo invio è stato rifiutato o non è partito.
    case errore
}
```

E `FiscalOutcome` guadagna tre campi, tutti con default, così ogni chiamante esistente continua a compilare:

```swift
public struct FiscalOutcome: Sendable, Equatable {
    /// Il numero di documento assegnato dal registratore telematico.
    public var documentNumber: String
    /// Il numero dell'ultimo rapporto Z, se la RT lo riporta.
    public var zNumber: String?
    /// L'esito dell'ultima trasmissione telematica, se il dispositivo lo riporta.
    public var transmission: FiscalTransmission
    /// Il dettaglio grezzo dell'esito (codice, messaggio), da mostrare a chi deve
    /// capire cosa è andato storto.
    public var transmissionDetail: String?
    /// La risposta del dispositivo per intero, conservata nel registro: quando si
    /// discute con l'assistenza è l'unica cosa che conta.
    public var rawResponse: String?

    /// Crea l'esito con il numero di documento e, se disponibili, il numero Z e
    /// l'esito di trasmissione.
    public init(documentNumber: String, zNumber: String? = nil,
                transmission: FiscalTransmission = .sconosciuto,
                transmissionDetail: String? = nil, rawResponse: String? = nil) {
        self.documentNumber = documentNumber
        self.zNumber = zNumber
        self.transmission = transmission
        self.transmissionDetail = transmissionDetail
        self.rawResponse = rawResponse
    }
}
```

In `Devices.swift`, il protocollo `FiscalRegister` guadagna il metodo **con default**: un driver che non sa rispondere non deve essere costretto a mentire né a rompersi.

```swift
    /// Chiede al dispositivo com'è andata l'ultima trasmissione telematica.
    /// - Returns: Un ``FiscalOutcome`` il cui ``FiscalOutcome/transmission`` porta
    ///   l'esito; il numero di documento non è significativo qui.
    /// - Throws: Un ``HardwareError`` se il dispositivo non risponde o rifiuta.
    func transmissionReport() async throws -> FiscalOutcome
}

public extension FiscalRegister {
    /// Un driver che non sa interrogare la trasmissione risponde `sconosciuto`.
    /// Mai `ok`: la differenza fra «non lo so» e «è andata bene» è tutta la
    /// ragione per cui questo metodo esiste.
    func transmissionReport() async throws -> FiscalOutcome {
        FiscalOutcome(documentNumber: "", transmission: .sconosciuto)
    }
```

- [ ] **Step 4: Implement the Epson side**

In `FiscalXML.swift`:

```swift
    /// La domanda da fare alla RT per sapere com'è andato l'ultimo invio dei
    /// corrispettivi.
    ///
    /// - Important: comando ed elementi vengono dal manuale Fiscal ePOS-Print,
    ///   **non da una prova su una FP-81 II**. Se il dispositivo del locale
    ///   risponde altro, si corregge qui e in
    ///   ``EpsonFiscalRegister/transmission(from:)``: sono i due soli punti, e
    ///   sono coperti dai test con risposte finte.
    public static func transmissionQuery(operatorID: String = "1") -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <Service>
        <printerCommand>
        <queryPrinterStatus operator="\(operatorID)" statusType="6" />
        </printerCommand>
        </Service>
        """
    }
```

In `EpsonFiscalRegister.swift`:

```swift
    /// Chiede alla RT l'esito dell'ultima trasmissione telematica.
    /// - Returns: Un ``FiscalOutcome`` con l'esito; il numero di documento è vuoto.
    /// - Throws: Un `HardwareError` se la RT non risponde o rifiuta la domanda.
    public func transmissionReport() async throws -> FiscalOutcome {
        let body = try await send(FiscalXML.transmissionQuery())
        let (esito, dettaglio) = Self.transmission(from: body)
        return FiscalOutcome(documentNumber: "", zNumber: element("zRepNumber", in: body),
                             transmission: esito, transmissionDetail: dettaglio,
                             rawResponse: body)
    }

    /// Traduce la risposta della RT in un esito di trasmissione.
    ///
    /// Convenzione delle RT italiane: `0` è «inviato e accettato», qualunque
    /// altro numero è un rifiuto o un invio non riuscito. Se l'elemento non c'è
    /// — o non è un numero — l'esito resta `sconosciuto`: non si indovina, si
    /// segnala che non si sa.
    static func transmission(from xml: String) -> (FiscalTransmission, String?) {
        guard let grezzo = elementValue("lastTransmissionOutcome", in: xml) else {
            return (.sconosciuto, nil)
        }
        guard let codice = Int(grezzo.trimmingCharacters(in: .whitespaces)) else {
            return (.sconosciuto, grezzo)
        }
        let data = elementValue("lastTransmissionDate", in: xml)
        let dettaglio = "esito \(codice)" + (data.map { " del \($0)" } ?? "")
        return (codice == 0 ? .ok : .errore, dettaglio)
    }

    /// Come ``element(_:in:)``, ma statica: serve a ``transmission(from:)``, che
    /// è statica per essere provabile senza montare un driver e un server.
    static func elementValue(_ name: String, in xml: String) -> String? {
        guard let open = xml.range(of: "<\(name)>"),
              let close = xml.range(of: "</\(name)>", range: open.upperBound..<xml.endIndex)
        else { return nil }
        return String(xml[open.upperBound..<close.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
```

E `element(_:in:)`, che è privata e identica, diventa una riga sola che delega:

```swift
    private func element(_ name: String, in xml: String) -> String? {
        Self.elementValue(name, in: xml)
    }
```

- [ ] **Step 5: Run test to verify it passes**

Run: `cd Packages/EMEpsonEPOS && swift test`
Expected: PASS, inclusi i test Epson già esistenti (`FiscalOutcome` ha guadagnato solo campi con default).

- [ ] **Step 6: Verify no other conformance broke**

Run: `cd Packages/EMHardwareKit && swift test && cd ../EMCheckout && swift test`
Expected: PASS. `FakeFiscalRegister` nei test di `EMCheckout` non implementa `transmissionReport()` e non deve: prende quella di default.

- [ ] **Step 7: Commit**

```bash
git add Packages/EMHardwareKit Packages/EMEpsonEPOS
git commit -m "feat(hardware): la RT dice com'e' andato l'invio all'AdE, e non lo buttiamo piu'"
```

---

### Task 6: Migrazione 00020 — il registro dei documenti fiscali

`EMEpsonEPOS` sa **emettere**. Non esiste da nessuna parte un registro di cosa è stato emesso: oggi c'è solo `payments.fiscal_document`, una stringa attaccata a un incasso, che non sa dire se il documento è stato trasmesso, non regge un reso e non si può sfogliare (§1.7).

Questa migrazione porta anche il cambio più delicato del piano: **`revenue_today` smette di sommare gli ordini chiusi e somma i pagamenti della giornata**, meno i resi. Va fatto qui e non dopo, perché il Task 9 (sospesi) rompe l'equivalenza «chiuso = incassato» su cui la vecchia formula si reggeva; e farlo adesso lo tiene separato dal task che ne ha bisogno, dove sarebbe passato inosservato.

**Files:**
- Create: `supabase/migrations/00020_documenti_fiscali.sql`
- Create: `scripts/check_fiscal_db.sh`
- Modify: `scripts/verify.sh`
- Create: `Packages/EMCore/Sources/EMCore/FiscalDocumentModels.swift`
- Modify: `Packages/EMCore/Sources/EMCore/CheckoutRepository.swift` (in coda)
- Modify: `Packages/EMCheckout/Sources/EMCheckout/CheckoutModel.swift:136-143` (`settle()`)
- Test: `Packages/EMCheckout/Tests/EMCheckoutTests/CheckoutModelIntegrationTests.swift` (un test nuovo)

**Interfaces:**
- Consumes: `orders`, `payments`, `staff`, `station_role()`; `FiscalOutcome` esteso (Task 5).
- Produces:
  - tabella `fiscal_documents(id, kind, order_id, parent_document_id, doc_number, doc_date, total_cents, transmission_status, transmission_detail, raw_response, staff_id, created_at)`
  - `record_fiscal_document(p_kind, p_order_id, p_parent_document_id, p_doc_number, p_total_cents, p_transmission_status, p_transmission_detail, p_raw_response, p_staff_id) returns uuid`
  - `set_transmission_status(p_doc_date date, p_status text, p_detail text, p_raw text) returns int`
  - `revenue_today(p_tz)` ridefinita sui pagamenti
  - `FiscalDocument`, `FiscalDocumentKind`, `TransmissionStatus` in `EMCore`
  - `CheckoutRepository.recordFiscalDocument(...) -> UUID`, `.fiscalDocuments(from:to:) -> [FiscalDocument]`, `.setTransmissionStatus(date:status:detail:raw:) -> Int`

- [ ] **Step 1: Write the failing harness**

```bash
# scripts/check_fiscal_db.sh
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00020_documenti_fiscali: il registro, l'esito di
# trasmissione, e l'incasso di giornata che adesso conta i pagamenti.
source "$(dirname "$0")/db_assert.sh"

assert_sql_fails_with 42501 "la sala non registra documenti fiscali" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
select record_fiscal_document('scontrino', null, null, '0001', 1000,
                              'sconosciuto', null, null, null);
rollback;"

assert scontrino "la cassa registra uno scontrino" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
select kind from fiscal_documents where id = record_fiscal_document(
  'scontrino', null, null, '0001', 1000, 'ok', null, '<response/>', null);
rollback;"

assert_sql_fails_with 23514 "un tipo di documento inventato viene rifiutato" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
select record_fiscal_document('fattura', null, null, '0001', 1000,
                              'sconosciuto', null, null, null);
rollback;"

assert_sql_fails_with 23514 "un esito di trasmissione inventato viene rifiutato" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
select record_fiscal_document('scontrino', null, null, '0001', 1000,
                              'boh', null, null, null);
rollback;"

assert sconosciuto "senza esito il documento nasce sconosciuto, mai ok" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
select transmission_status from fiscal_documents where id = record_fiscal_document(
  'scontrino', null, null, '0002', 1000, null, null, null, null);
rollback;"

assert t "un reso punta al documento che rettifica" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_padre uuid; v_reso uuid;
begin
  v_padre := record_fiscal_document('scontrino', null, null, '0003', 1000,
                                    'ok', null, null, null);
  v_reso := record_fiscal_document('reso', null, v_padre, '0004', 400,
                                   'ok', null, null, null);
  perform set_config('em20.reso', v_reso::text, true);
  perform set_config('em20.padre', v_padre::text, true);
end \$\$;
select parent_document_id = current_setting('em20.padre')::uuid
  from fiscal_documents where id = current_setting('em20.reso')::uuid;
rollback;"

assert_sql_fails "il registro non si riscrive con una update diretta" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
insert into fiscal_documents (kind, doc_number, total_cents) values ('scontrino','X',1);
rollback;"

# La verifica di trasmissione timbra tutti i documenti di una giornata.
assert 2 "la verifica timbra i documenti di quella data" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
begin
  perform record_fiscal_document('scontrino', null, null, '0005', 1000, null, null, null, null);
  perform record_fiscal_document('scontrino', null, null, '0006', 2000, null, null, null, null);
end \$\$;
select set_transmission_status(current_date, 'errore', 'RT non collegata', '<x/>');
rollback;"

assert errore "...e i documenti timbrati lo dicono" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_doc uuid;
begin
  v_doc := record_fiscal_document('scontrino', null, null, '0007', 1000, null, null, null, null);
  perform set_transmission_status(current_date, 'errore', 'RT non collegata', '<x/>');
  perform set_config('em20.doc', v_doc::text, true);
end \$\$;
select transmission_status from fiscal_documents where id = current_setting('em20.doc')::uuid;
rollback;"

# INCASSO DI GIORNATA ---------------------------------------------------------
# La formula cambia: non piu' «le righe degli ordini chiusi oggi» ma «i pagamenti
# di oggi, meno i resi di oggi». Per un ordine aperto e pagato per intero il
# numero e' identico a prima; per un sospeso (Task 9) e per un reso non lo e', ed
# e' li' che la vecchia formula mentiva.
assert 1500 "l'incasso di oggi sono i pagamenti di oggi" "
begin;
delete from payments; delete from fiscal_documents;
do \$\$
declare v_order uuid;
begin
  insert into orders (table_id, channel, covers, status)
    values (null, 'asporto', 1, 'aperto') returning id into v_order;
  insert into payments (order_id, method, amount_cents) values (v_order, 'contanti', 1000);
  insert into payments (order_id, method, amount_cents) values (v_order, 'pos', 500);
end \$\$;
select revenue_today();
rollback;"

assert 600 "un reso di oggi si sottrae dall'incasso di oggi" "
begin;
delete from payments; delete from fiscal_documents;
do \$\$
declare v_order uuid;
begin
  insert into orders (table_id, channel, covers, status)
    values (null, 'asporto', 1, 'aperto') returning id into v_order;
  insert into payments (order_id, method, amount_cents) values (v_order, 'contanti', 1000);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
select record_fiscal_document('reso', null, null, 'R1', 400, 'ok', null, null, null);
reset role;
select revenue_today();
rollback;"

assert 0 "i pagamenti di ieri non contano oggi" "
begin;
delete from payments; delete from fiscal_documents;
do \$\$
declare v_order uuid;
begin
  insert into orders (table_id, channel, covers, status)
    values (null, 'asporto', 1, 'aperto') returning id into v_order;
  insert into payments (order_id, method, amount_cents, created_at)
    values (v_order, 'contanti', 1000, now() - interval '1 day');
end \$\$;
select revenue_today();
rollback;"

echo "FISCAL DB OK"
```

```bash
chmod +x scripts/check_fiscal_db.sh
```

- [ ] **Step 2: Run the harness to verify it fails**

Run: `./scripts/check_fiscal_db.sh`
Expected: FAIL — `function record_fiscal_document(...) does not exist`.

- [ ] **Step 3: Write the migration**

```sql
-- supabase/migrations/00020_documenti_fiscali.sql
--
-- Il registro di cio' che la RT ha davvero emesso.
--
-- Finora l'unica traccia era `payments.fiscal_document`: una stringa attaccata a
-- un incasso. Non sa dire se il documento e' stato trasmesso all'Agenzia delle
-- Entrate, non regge un reso (che fiscalmente e' un documento che ne rettifica un
-- altro, non una cancellazione) e non si puo' sfogliare.
--
-- `payments.fiscal_document` resta dov'e': e' il legame incasso-documento e non
-- si tocca. Questo registro sta accanto, e risponde a domande diverse.
--
-- Niente 'fattura' fra i tipi: il titolare ha detto che il locale emette solo
-- scontrini e resi (decisione del 2026-08-03). Il giorno che servisse e' una
-- `check` da allargare, non un buco lasciato aperto adesso.

create table fiscal_documents (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('scontrino','reso','preconto')),
  order_id uuid references orders (id) on delete set null,
  -- Il reso punta al documento che rettifica.
  parent_document_id uuid references fiscal_documents (id),
  doc_number text,
  doc_date date not null default current_date,
  total_cents int not null,
  transmission_status text not null default 'sconosciuto'
    check (transmission_status in ('sconosciuto','ok','errore')),
  transmission_detail text,
  -- `text` e non `xml`: qui finisce anche la risposta di una RT che sta
  -- rispondendo male, e il tipo `xml` la rifiuterebbe proprio nel momento in cui
  -- conservarla serve di piu'.
  raw_response text,
  staff_id uuid references staff (id),
  created_at timestamptz not null default now(),
  constraint fiscal_documents_reso_ha_un_padre
    check (kind <> 'reso' or parent_document_id is not null)
);
create index fiscal_documents_by_date on fiscal_documents (doc_date desc);
create index fiscal_documents_by_order on fiscal_documents (order_id);

alter table fiscal_documents enable row level security;
grant select on fiscal_documents to authenticated;
revoke insert, update, delete on fiscal_documents from anon, authenticated;
revoke truncate, trigger, references on fiscal_documents from anon, authenticated;
create policy read_fiscal_documents on fiscal_documents for select to authenticated
  using (true);

-- La scrittura passa solo di qui, come per payments: un registro fiscale che si
-- puo' scrivere con una insert diretta non e' un registro.
create or replace function record_fiscal_document(
  p_kind text, p_order_id uuid, p_parent_document_id uuid, p_doc_number text,
  p_total_cents int, p_transmission_status text, p_transmission_detail text,
  p_raw_response text, p_staff_id uuid
) returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_id uuid;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato a registrare documenti fiscali'
      using errcode = '42501';
  end if;
  insert into fiscal_documents (kind, order_id, parent_document_id, doc_number,
                                total_cents, transmission_status,
                                transmission_detail, raw_response, staff_id)
    values (p_kind, p_order_id, p_parent_document_id, p_doc_number,
            p_total_cents, coalesce(p_transmission_status, 'sconosciuto'),
            p_transmission_detail, p_raw_response, p_staff_id)
    returning id into v_id;
  return v_id;
end;
$$;
revoke execute on function record_fiscal_document(text,uuid,uuid,text,int,text,text,text,uuid)
  from public, anon;
grant execute on function record_fiscal_document(text,uuid,uuid,text,int,text,text,text,uuid)
  to authenticated;

-- Timbra l'esito di trasmissione su tutti i documenti di una giornata.
--
-- La trasmissione dei corrispettivi e' per giornata, non per scontrino: la RT
-- risponde «l'ultimo invio e' andato cosi'», e quell'esito vale per i documenti
-- di quel giorno. Ritorna quanti ne ha timbrati, cosi' la schermata puo' dire
-- «12 documenti verificati» invece di un silenzio.
create or replace function set_transmission_status(
  p_doc_date date, p_status text, p_detail text, p_raw text
) returns int language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_count int;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  if p_status not in ('sconosciuto','ok','errore') then
    raise exception 'esito di trasmissione non valido' using errcode = '23514';
  end if;
  update fiscal_documents
     set transmission_status = p_status,
         transmission_detail = p_detail,
         raw_response = coalesce(p_raw, raw_response)
   where doc_date = p_doc_date;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;
revoke execute on function set_transmission_status(date,text,text,text) from public, anon;
grant execute on function set_transmission_status(date,text,text,text) to authenticated;

-- INCASSO DI GIORNATA, RIFATTO SUI PAGAMENTI ---------------------------------
--
-- Fino a qui `revenue_today` sommava le righe (piu' il coperto) degli ordini
-- *chiusi* oggi. Reggeva su un'equivalenza che sta per saltare: «chiuso» ha
-- voluto dire «incassato» finche' non e' esistito il conto sospeso, che e' chiuso
-- e non incassato (Task 9). Con la vecchia formula un sospeso avrebbe gonfiato
-- l'incasso del giorno del pasto e non avrebbe mai contato il giorno del saldo:
-- soldi contati quando non c'erano e mai piu' dopo.
--
-- La nuova definizione e' quella che un cassiere userebbe: **quanto e' entrato
-- oggi**, meno i resi di oggi. Per un conto aperto e pagato per intero il numero
-- e' identico a prima. Per il sospeso conta il giorno del saldo, che e' quando i
-- soldi arrivano davvero.
--
-- Nota su cosa resta incluso, per non fingere di aver risolto anche questo: uno
-- sconto punti (Piano 7) e' registrato come pagamento di metodo `altro`, quindi
-- entra nel totale esattamente come entrava prima. Toglierlo cambierebbe il
-- significato di questo numero e va discusso col titolare, non deciso qui.
--
-- security definer e search_path vuoto come le versioni precedenti (00005, 00016).
create or replace function revenue_today(p_tz text default 'Europe/Rome')
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select (
    coalesce((select sum(p.amount_cents::bigint) from public.payments p
               where (p.created_at at time zone p_tz)::date
                   = (now() at time zone p_tz)::date), 0)
    - coalesce((select sum(d.total_cents::bigint) from public.fiscal_documents d
                 where d.kind = 'reso'
                   and (d.created_at at time zone p_tz)::date
                     = (now() at time zone p_tz)::date), 0)
  )::bigint;
$$;
```

- [ ] **Step 4: Run the harness to verify it passes**

Run: `supabase db reset && ./scripts/check_fiscal_db.sh`
Expected: `FISCAL DB OK`.

Run: `./scripts/check_payments_db.sh`
Expected: OK. Se un'asserzione sull'incasso di giornata lì dentro dava per buona la vecchia formula, va aggiornata **e commentata**: la formula è cambiata di proposito, non per caso.

- [ ] **Step 5: Add the Swift models and repository**

```swift
// Packages/EMCore/Sources/EMCore/FiscalDocumentModels.swift
import Foundation

/// Il tipo di un documento emesso dal registratore telematico.
///
/// Non c'è `fattura`: il locale emette scontrini e resi (decisione del titolare,
/// 2026-08-03). Aggiungerla vuol dire allargare la `check` sul database e
/// scrivere il documento — non è un caso dimenticato.
public enum FiscalDocumentKind: String, Codable, Sendable, CaseIterable {
    /// Documento commerciale di vendita.
    case scontrino
    /// Documento di reso, che rettifica uno scontrino precedente.
    case reso
    /// Preconto: non è fiscale, ma è un documento che il locale stampa e che
    /// vale la pena ritrovare.
    case preconto
}

/// L'esito dell'invio telematico all'Agenzia delle Entrate, come sta a database.
///
/// Gemello di `EMHardwareKit.FiscalTransmission`, che è la stessa cosa vista dal
/// dispositivo. Sono due tipi perché i pacchetti non si importano fra loro: chi
/// li traduce è l'app, in una riga.
public enum TransmissionStatus: String, Codable, Sendable, CaseIterable {
    case sconosciuto, ok, errore
}

/// Un documento emesso, come sta nel registro.
public struct FiscalDocument: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let kind: FiscalDocumentKind
    /// L'ordine da cui nasce, se c'è.
    public let orderId: UUID?
    /// Il documento rettificato, per i resi.
    public let parentDocumentId: UUID?
    /// Il numero assegnato dalla RT.
    public let docNumber: String?
    /// La data del documento (giornata fiscale).
    public let docDate: Date
    /// Il totale in centesimi interi.
    public let totalCents: Int
    /// Com'è andato l'invio telematico.
    public let transmissionStatus: TransmissionStatus
    /// Il dettaglio dell'esito, da mostrare a chi deve capire cosa è successo.
    public let transmissionDetail: String?
    public let createdAt: Date

    public init(id: UUID, kind: FiscalDocumentKind, orderId: UUID?,
                parentDocumentId: UUID?, docNumber: String?, docDate: Date,
                totalCents: Int, transmissionStatus: TransmissionStatus,
                transmissionDetail: String?, createdAt: Date) {
        self.id = id
        self.kind = kind
        self.orderId = orderId
        self.parentDocumentId = parentDocumentId
        self.docNumber = docNumber
        self.docDate = docDate
        self.totalCents = totalCents
        self.transmissionStatus = transmissionStatus
        self.transmissionDetail = transmissionDetail
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, kind
        case orderId = "order_id"
        case parentDocumentId = "parent_document_id"
        case docNumber = "doc_number"
        case docDate = "doc_date"
        case totalCents = "total_cents"
        case transmissionStatus = "transmission_status"
        case transmissionDetail = "transmission_detail"
        case createdAt = "created_at"
    }
}
```

In coda a `CheckoutRepository`:

```swift
    /// Registra un documento emesso nel registro fiscale.
    /// - Returns: L'identificativo del documento creato.
    /// - Throws: Un errore di rete o dell'RPC (`42501` da una postazione che non
    ///   è cassa o admin).
    @discardableResult
    public func recordFiscalDocument(
        kind: FiscalDocumentKind, orderId: UUID?, parentDocumentId: UUID?,
        docNumber: String?, totalCents: Int, transmissionStatus: TransmissionStatus,
        transmissionDetail: String?, rawResponse: String?, staffId: UUID?
    ) async throws -> UUID {
        struct Params: Encodable {
            let p_kind: String; let p_order_id: UUID?; let p_parent_document_id: UUID?
            let p_doc_number: String?; let p_total_cents: Int
            let p_transmission_status: String; let p_transmission_detail: String?
            let p_raw_response: String?; let p_staff_id: UUID?

            // encode (non encodeIfPresent) così i nil viaggiano come `null` e la
            // RPC riceve sempre tutti e 9 i parametri: PostgREST risolve
            // l'overload per arità.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_kind, forKey: .p_kind)
                try c.encode(p_order_id, forKey: .p_order_id)
                try c.encode(p_parent_document_id, forKey: .p_parent_document_id)
                try c.encode(p_doc_number, forKey: .p_doc_number)
                try c.encode(p_total_cents, forKey: .p_total_cents)
                try c.encode(p_transmission_status, forKey: .p_transmission_status)
                try c.encode(p_transmission_detail, forKey: .p_transmission_detail)
                try c.encode(p_raw_response, forKey: .p_raw_response)
                try c.encode(p_staff_id, forKey: .p_staff_id)
            }
            enum CodingKeys: String, CodingKey {
                case p_kind, p_order_id, p_parent_document_id, p_doc_number
                case p_total_cents, p_transmission_status, p_transmission_detail
                case p_raw_response, p_staff_id
            }
        }
        return try await client.rpc("record_fiscal_document", params: Params(
            p_kind: kind.rawValue, p_order_id: orderId,
            p_parent_document_id: parentDocumentId, p_doc_number: docNumber,
            p_total_cents: totalCents, p_transmission_status: transmissionStatus.rawValue,
            p_transmission_detail: transmissionDetail, p_raw_response: rawResponse,
            p_staff_id: staffId)).execute().value
    }

    /// I documenti emessi in un intervallo di giornate fiscali, dal più recente.
    public func fiscalDocuments(from: Date, to: Date) async throws -> [FiscalDocument] {
        let giorno = Date.ISO8601FormatStyle(dateSeparator: .dash,
                                             timeZone: .current).year().month().day()
        return try await client.from("fiscal_documents").select()
            .gte("doc_date", value: from.formatted(giorno))
            .lte("doc_date", value: to.formatted(giorno))
            .order("created_at", ascending: false).execute().value
    }

    /// Timbra l'esito di trasmissione sui documenti di una giornata.
    /// - Returns: Quanti documenti sono stati timbrati.
    @discardableResult
    public func setTransmissionStatus(date: Date, status: TransmissionStatus,
                                      detail: String?, raw: String?) async throws -> Int {
        struct Params: Encodable {
            let p_doc_date: String; let p_status: String
            let p_detail: String?; let p_raw: String?
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_doc_date, forKey: .p_doc_date)
                try c.encode(p_status, forKey: .p_status)
                try c.encode(p_detail, forKey: .p_detail)
                try c.encode(p_raw, forKey: .p_raw)
            }
            enum CodingKeys: String, CodingKey { case p_doc_date, p_status, p_detail, p_raw }
        }
        let giorno = Date.ISO8601FormatStyle(dateSeparator: .dash,
                                             timeZone: .current).year().month().day()
        return try await client.rpc("set_transmission_status", params: Params(
            p_doc_date: date.formatted(giorno), p_status: status.rawValue,
            p_detail: detail, p_raw: raw)).execute().value
    }
```

- [ ] **Step 6: `settle()` registra il documento**

In `CheckoutModel`, il metodo `settle()` diventa:

```swift
    /// Batte lo scontrino di tutto il conto, ne timbra il numero sull'incasso e
    /// lo registra nel registro fiscale. Solo a saldo.
    ///
    /// La registrazione **non** è dentro una transazione con la battitura: se
    /// l'app muore fra le due, il documento esiste sulla RT e non nel registro.
    /// È il male minore fra i due possibili: il contrario — registrare prima e
    /// battere dopo — creerebbe documenti che non esistono, e sarebbe peggio.
    /// L'incoerenza si vede subito (un numero della RT che manca nel registro) e
    /// si rimedia dalla schermata Documenti.
    public func settle() async throws {
        guard outstanding <= .zero else { throw CheckoutError.notFullyPaid(missing: outstanding) }
        let receipt = buildFiscalReceipt(bill: bill, payments: payments)
        let out = try await fiscal.receipt(receipt)     // errori fiscali risalgono al chiamante
        try await checkout.stampFiscalDocument(orderId: orderId, document: out.documentNumber)
        try? await checkout.recordFiscalDocument(
            kind: .scontrino, orderId: orderId, parentDocumentId: nil,
            docNumber: out.documentNumber, totalCents: bill.total.cents,
            transmissionStatus: TransmissionStatus(rawValue: out.transmission.rawValue) ?? .sconosciuto,
            transmissionDetail: out.transmissionDetail, rawResponse: out.rawResponse,
            staffId: staffId)
        await load()
    }
```

- [ ] **Step 7: Write the integration test**

In `CheckoutModelIntegrationTests.swift`, un test nuovo:

```swift
    @Test func settlingLeavesADocumentInTheFiscalRegister() async throws {
        let client = try await loggedCassa()
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "D1" })
        let item = try #require(try await MenuRepository(client: client)
            .items().first { $0.name == "Bruschetta" })
        let lines = try await OrderRepository(client: client).submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 1)])
        let orderId = try #require(lines.first).orderId

        let model = CheckoutModel(client: client, orderId: orderId, staffId: nil,
                                  fiscal: FakeFiscalRegister(), terminal: nil)
        await model.load()
        await model.takeCash(model.outstanding)
        try await model.settle()

        // Il registro sa cosa e' stato emesso, non solo che qualcuno ha pagato.
        let oggi = Date()
        let documenti = try await CheckoutRepository(client: client)
            .fiscalDocuments(from: oggi, to: oggi)
        let mio = try #require(documenti.first { $0.orderId == orderId })
        #expect(mio.kind == .scontrino)
        #expect(mio.totalCents == model.bill.total.cents)
        // La RT finta non parla di trasmissione: sconosciuto, mai "ok".
        #expect(mio.transmissionStatus == .sconosciuto)
    }
```

- [ ] **Step 8: Run everything**

Run: `cd Packages/EMCore && swift test && cd ../EMCheckout && EM_IT=1 swift test`
Expected: PASS.

- [ ] **Step 9: Hook the harness**

In `scripts/verify.sh`, dopo il blocco del banco:

```bash
  echo "== Fiscal DB harness =="
  ./scripts/check_fiscal_db.sh
```

- [ ] **Step 10: Commit**

```bash
git add supabase/migrations/00020_documenti_fiscali.sql scripts/check_fiscal_db.sh scripts/verify.sh Packages/EMCore Packages/EMCheckout
git commit -m "feat(fiscale): un registro di cio' che la RT ha emesso, e l'incasso conta i soldi entrati"
```

---
### Task 7: La schermata Documenti in admin

Il registro esiste ma non lo vede nessuno. iPratico ha una sezione con «oggi, ultima settimana, ultimo mese» e una intera intitolata `AGENZIA DELLE ENTRATE`: la seconda dice quanto spesso il tema si presenta.

**Files:**
- Create: `App/Sections/DocumentiView.swift`
- Modify: `App/Shell/RoleShellView.swift` (sezione nuova per admin e cassa)
- Test: `AppTests/DocumentiViewTests.swift` (create)

**Interfaces:**
- Consumes: `FiscalDocument`, `TransmissionStatus`, `CheckoutRepository.fiscalDocuments(from:to:)/.setTransmissionStatus(date:status:detail:raw:)`, `HardwareComposer.buildRegistry(from:)`, `FiscalRegister.transmissionReport()`.
- Produces: `DocumentiView.Periodo` (`.oggi`, `.settimana`, `.mese`) con `DocumentiView.intervallo(_:from:) -> (Date, Date)`, funzione pura.

- [ ] **Step 1: Write the failing test**

```swift
// AppTests/DocumentiViewTests.swift
import Testing
import Foundation
@testable import EasyManager

@Suite("Documenti fiscali")
struct DocumentiViewTests {
    /// Un istante fisso: un test sul tempo che chiama `Date()` fallisce a
    /// mezzanotte e passa tutto il resto del giorno.
    private var riferimento: Date {
        DateComponents(calendar: .current, timeZone: .current,
                       year: 2026, month: 8, day: 3, hour: 15).date!
    }

    @Test("Oggi è un giorno solo, non da mezzanotte a chissà quando")
    func todayIsOneDay() {
        let (da, a) = DocumentiView.intervallo(.oggi, from: riferimento)
        #expect(Calendar.current.isDate(da, inSameDayAs: riferimento))
        #expect(Calendar.current.isDate(a, inSameDayAs: riferimento))
    }

    @Test("L'ultima settimana copre sette giorni contando oggi")
    func lastWeekIsSevenDays() {
        let (da, a) = DocumentiView.intervallo(.settimana, from: riferimento)
        let giorni = Calendar.current.dateComponents([.day], from: da, to: a).day
        #expect(giorni == 6)   // 6 differenze = 7 giorni inclusi
    }

    @Test("L'ultimo mese arriva a trenta giorni indietro")
    func lastMonthIsThirtyDays() {
        let (da, a) = DocumentiView.intervallo(.mese, from: riferimento)
        #expect(Calendar.current.dateComponents([.day], from: da, to: a).day == 29)
    }

    @Test("Un errore di trasmissione si riconosce a colpo d'occhio")
    func failureIsLoud() {
        #expect(DocumentiView.simbolo(.errore) == "exclamationmark.triangle.fill")
        #expect(DocumentiView.simbolo(.ok) == "checkmark.circle.fill")
        // Sconosciuto non è un errore e non è un ok: è un "vai a guardare".
        #expect(DocumentiView.simbolo(.sconosciuto) == "questionmark.circle")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodegen generate && xcodebuild test -project EasyManager.xcodeproj -scheme EasyManager -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:EasyManagerTests/DocumentiViewTests`
Expected: FAIL in compilazione — `cannot find 'DocumentiView' in scope`.

- [ ] **Step 3: Write the view**

```swift
// App/Sections/DocumentiView.swift
import SwiftUI
import EMCore
import EMHardwareKit

/// I documenti emessi dal registratore telematico: oggi, ultima settimana,
/// ultimo mese — e com'è andato l'invio all'Agenzia delle Entrate.
///
/// Il badge rosso è la ragione per cui questa schermata esiste: una RT che non
/// trasmette è un problema di cui, senza un posto dove guardare, ci si accorge
/// settimane dopo.
struct DocumentiView: View {
    /// L'ampiezza dello sguardo. Sono i tre di iPratico, e sono quelli giusti:
    /// oggi per il servizio, la settimana per il controllo, il mese per il
    /// commercialista.
    enum Periodo: String, CaseIterable, Identifiable {
        case oggi, settimana, mese
        var id: Self { self }
        var titolo: String {
            switch self {
            case .oggi: String(localized: "Oggi")
            case .settimana: String(localized: "Settimana")
            case .mese: String(localized: "Mese")
            }
        }
    }

    /// L'intervallo di giornate fiscali coperto da un periodo.
    ///
    /// `nonisolated` e con l'istante passato da fuori: così è una funzione pura,
    /// provabile senza montare la view e senza dipendere da che ora è.
    nonisolated static func intervallo(_ periodo: Periodo,
                                       from now: Date) -> (Date, Date) {
        let cal = Calendar.current
        let fine = cal.startOfDay(for: now)
        let giorniIndietro: Int = switch periodo {
        case .oggi: 0
        case .settimana: 6
        case .mese: 29
        }
        return (cal.date(byAdding: .day, value: -giorniIndietro, to: fine) ?? fine, fine)
    }

    /// Il simbolo di un esito. Tre simboli diversi di proposito: «non lo so» non
    /// deve somigliare a «è andata bene».
    nonisolated static func simbolo(_ stato: TransmissionStatus) -> String {
        switch stato {
        case .ok: "checkmark.circle.fill"
        case .errore: "exclamationmark.triangle.fill"
        case .sconosciuto: "questionmark.circle"
        }
    }

    nonisolated static func colore(_ stato: TransmissionStatus) -> Color {
        switch stato {
        case .ok: .green
        case .errore: .red
        case .sconosciuto: .secondary
        }
    }

    let client: SupabaseClient

    @State private var periodo: Periodo = .oggi
    @State private var documenti: [FiscalDocument] = []
    @State private var loading = false
    @State private var avviso: String?

    private var inErrore: Int {
        documenti.filter { $0.transmissionStatus == .errore }.count
    }

    var body: some View {
        List {
            if inErrore > 0 {
                Section {
                    Label("\(inErrore) documenti non trasmessi all'Agenzia delle Entrate",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
            Section {
                ForEach(documenti) { doc in
                    HStack(spacing: 12) {
                        Image(systemName: Self.simbolo(doc.transmissionStatus))
                            .foregroundStyle(Self.colore(doc.transmissionStatus))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(doc.kind.rawValue.capitalized) \(doc.docNumber ?? "—")")
                                .font(.headline)
                            Text(doc.docDate, format: .dateTime.day().month().year())
                                .font(.caption).foregroundStyle(.secondary)
                            if let dettaglio = doc.transmissionDetail,
                               doc.transmissionStatus == .errore {
                                Text(dettaglio).font(.caption).foregroundStyle(.red)
                            }
                        }
                        Spacer()
                        Text("€ \(Money(cents: doc.totalCents).formatted())")
                            .monospacedDigit()
                            // Un reso è denaro che esce: si legge come tale.
                            .foregroundStyle(doc.kind == .reso ? .red : .primary)
                    }
                }
            }
            if let avviso {
                Section { Text(avviso).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .overlay {
            if documenti.isEmpty && !loading {
                ContentUnavailableView("Nessun documento", systemImage: "doc.text",
                    description: Text("In questo periodo la cassa non ha emesso niente."))
            }
        }
        .navigationTitle("Documenti")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Periodo", selection: $periodo) {
                    ForEach(Periodo.allCases) { Text($0.titolo).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Verifica invio", systemImage: "antenna.radiowaves.left.and.right") {
                    Task { await verificaInvio() }
                }
            }
        }
        .task(id: periodo) { await carica() }
    }

    private func carica() async {
        loading = true; defer { loading = false }
        let (da, a) = Self.intervallo(periodo, from: Date())
        documenti = (try? await CheckoutRepository(client: client)
            .fiscalDocuments(from: da, to: a)) ?? []
    }

    /// Chiede alla RT com'è andato l'ultimo invio e lo timbra sui documenti di
    /// oggi. La trasmissione dei corrispettivi è per giornata, non per scontrino:
    /// l'esito che la RT riporta vale per la giornata in corso.
    private func verificaInvio() async {
        guard let rows = try? await DeviceRepository(client: client).devices() else { return }
        let registry = await HardwareComposer.buildRegistry(from: rows)
        guard let rt = try? await registry.fiscalRegister() else {
            avviso = String(localized: "Nessun registratore fiscale configurato in Hardware.")
            return
        }
        do {
            let esito = try await rt.transmissionReport()
            let stato = TransmissionStatus(rawValue: esito.transmission.rawValue) ?? .sconosciuto
            let quanti = try await CheckoutRepository(client: client).setTransmissionStatus(
                date: Date(), status: stato, detail: esito.transmissionDetail,
                raw: esito.rawResponse)
            avviso = String(localized: "\(quanti) documenti verificati.")
            await carica()
        } catch let e as HardwareError {
            avviso = e.displayMessage
        } catch {
            avviso = String(describing: error)
        }
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `xcodegen generate && xcodebuild test -project EasyManager.xcodeproj -scheme EasyManager -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:EasyManagerTests/DocumentiViewTests`
Expected: PASS, 4 test.

- [ ] **Step 5: Add the section to the shell**

In `RoleShellView.swift`, in `RoleSection`:

```swift
    case documenti = "documenti"
```
```swift
        case .documenti: "Documenti"
```
```swift
        case .documenti: "doc.text.magnifyingglass"
```
```swift
        case .admin: [.hardware, .menu, .personale, .magazzino, .agenda, .clienti, .documenti, .integrazioni, .cerca]
        case .cassa: [.incasso, .conti, .documenti, .agenda, .clienti]
```
```swift
        case .documenti: DocumentiView(client: model.client)
```

Sta in entrambi i ruoli di proposito: il titolare ci guarda per controllare, la cassa ci va quando deve fare un reso (Task 8).

- [ ] **Step 6: Build and commit**

Run: `xcodebuild -project EasyManager.xcodeproj -scheme EasyManager -destination 'generic/platform=iOS Simulator' build | tail -3`
Expected: BUILD SUCCEEDED.

```bash
git add App/Sections/DocumentiView.swift App/Shell/RoleShellView.swift AppTests/DocumentiViewTests.swift
git commit -m "feat(fiscale): i documenti emessi si sfogliano, e un invio fallito si vede"
```

---

### Task 8: Il reso merce

Un reso non è un `delete`: è un documento che ne rettifica un altro, con il riferimento all'originale. Oggi non esiste da nessuna parte (§1.7).

**Files:**
- Modify: `Packages/EMHardwareKit/Sources/EMHardwareKit/FiscalReceipt.swift` (tipo `FiscalRefund`)
- Modify: `Packages/EMHardwareKit/Sources/EMHardwareKit/Devices.swift` (`FiscalRegister.refund(_:)`)
- Modify: `Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/FiscalXML.swift` (`refund(_:operatorID:)`)
- Modify: `Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/EpsonFiscalRegister.swift`
- Create: `App/Sections/ResoView.swift`
- Modify: `App/Sections/DocumentiView.swift` (uno swipe che apre il reso)
- Test: `Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests/EpsonRefundTests.swift` (create)

**Interfaces:**
- Consumes: `FiscalReceipt.Line`, `FiscalOutcome`, `EPOSResponse.check(_:)`, `CheckoutRepository.recordFiscalDocument(...)`, `OrderRepository.lines(orderId:)`.
- Produces:
  - `FiscalRefund { lines: [FiscalReceipt.Line], originalDocumentNumber: String, originalDate: Date, total: Money }`
  - `FiscalRegister.refund(_ refund: FiscalRefund) async throws -> FiscalOutcome` (default: `HardwareError.rejected`)
  - `FiscalXML.refund(_:operatorID:) -> String`

- [ ] **Step 1: Write the failing test**

```swift
// Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests/EpsonRefundTests.swift
import Foundation
import Testing
import EMHardwareKit
@testable import EMEpsonEPOS

@Suite("Reso merce")
struct EpsonRefundTests {
    private func reso() -> FiscalRefund {
        FiscalRefund(
            lines: [.init(description: "Vino della casa", quantity: 1,
                          unitPrice: Money(cents: 1200), department: 3)],
            originalDocumentNumber: "0042",
            originalDate: DateComponents(calendar: .current, timeZone: .current,
                                         year: 2026, month: 8, day: 1).date!)
    }

    @Test("Il reso porta le righe rese e il riferimento all'originale")
    func buildsRefundRows() {
        let xml = FiscalXML.refund(reso())
        #expect(xml.contains("<printRecRefund"))
        #expect(xml.contains("description=\"Vino della casa\""))
        #expect(xml.contains("unitPrice=\"12.00\""))
        // Senza il riferimento al documento originale non e' un reso, e' una
        // vendita negativa: la RT lo rifiuta e l'AdE pure.
        #expect(xml.contains("0042"))
        #expect(xml.contains("01/08/2026"))
    }

    @Test("Il totale di un reso è la somma delle righe rese")
    func totalIsTheSumOfLines() {
        #expect(reso().total == Money(cents: 1200))
    }

    @Test("Un reso accettato torna col suo numero di documento")
    func readsRefundDocumentNumber() async throws {
        let server = try FakeEpsonServer(responding: """
        <response success="true" code="" status="0">
        <addInfo><fiscalReceiptNumber>0100</fiscalReceiptNumber></addInfo></response>
        """)
        defer { server.stop() }

        let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
        #expect(try await rt.refund(reso()).documentNumber == "0100")
    }

    @Test("Una RT che rifiuta il reso solleva, e nessuno registra niente")
    func refusedRefundThrows() async throws {
        let server = try FakeEpsonServer(responding: #"<response success="false" code="EPTR_REC_EMPTY" status="12"/>"#)
        defer { server.stop() }

        let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
        await #expect(throws: HardwareError.paperOut) { _ = try await rt.refund(reso()) }
    }

    @Test("Un driver che non sa fare resi lo dice invece di fingere")
    func defaultRefusesHonestly() async throws {
        struct MutoRT: FiscalRegister {
            func receipt(_ r: FiscalReceipt) async throws -> FiscalOutcome {
                FiscalOutcome(documentNumber: "1")
            }
            func dailyClose() async throws {}
            func checkHealth() async throws {}
        }
        await #expect(throws: HardwareError.self) { _ = try await MutoRT().refund(reso()) }
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd Packages/EMEpsonEPOS && swift test --filter "Reso merce"`
Expected: FAIL in compilazione — `cannot find type 'FiscalRefund'`.

- [ ] **Step 3: Add the domain type and the protocol method**

In `FiscalReceipt.swift`, dopo `FiscalReceipt`:

```swift
/// Un documento di reso: le righe restituite e il riferimento al documento che
/// rettifica.
///
/// Il riferimento non è un dettaglio di cortesia: un reso senza l'originale non
/// è un reso, è una vendita negativa — la RT lo rifiuta e l'Agenzia delle
/// Entrate anche.
public struct FiscalRefund: Sendable, Equatable {
    /// Le righe restituite, con la quantità resa (non quella venduta).
    public var lines: [FiscalReceipt.Line]
    /// Il numero del documento originale.
    public var originalDocumentNumber: String
    /// La data del documento originale.
    public var originalDate: Date

    /// Crea un documento di reso.
    public init(lines: [FiscalReceipt.Line], originalDocumentNumber: String,
                originalDate: Date) {
        self.lines = lines
        self.originalDocumentNumber = originalDocumentNumber
        self.originalDate = originalDate
    }

    /// Il totale reso: la somma delle righe.
    public var total: Money { lines.reduce(Money.zero) { $0 + $1.total } }
}
```

In `Devices.swift`, nel protocollo `FiscalRegister`:

```swift
    /// Emette un documento di reso che rettifica un documento precedente.
    /// - Parameter refund: Le righe rese e il riferimento all'originale.
    /// - Returns: L'esito con il numero del documento di reso.
    /// - Throws: Un ``HardwareError`` se la RT rifiuta o non risponde.
    func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome
```

e nell'estensione con i default, accanto a `transmissionReport()`:

```swift
    /// Un driver che non sa emettere resi lo dice. Non restituisce un esito
    /// finto: chi lo chiama deve poter mostrare all'operatore perché il reso non
    /// si può fare, invece di registrarne uno che non è mai stato stampato.
    func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome {
        throw HardwareError.rejected(code: "no-refund",
                                     message: "questo dispositivo non emette resi")
    }
```

- [ ] **Step 4: Implement the Epson side**

In `FiscalXML.swift`:

```swift
    /// Serializza un documento di reso nell'XML Fiscal ePOS-Print.
    ///
    /// - Important: il riferimento al documento originale viaggia in un
    ///   `printRecMessage` di tipo 4, che è la forma documentata per il
    ///   «documento commerciale emesso per reso merce». Come per
    ///   ``transmissionQuery(operatorID:)``, **va confermato sulla RT del
    ///   locale** con una battitura di prova: se la RT lo rifiuta, il documento
    ///   non esce e nessuno registra niente — il rifiuto risale come
    ///   `HardwareError`, che è il comportamento giusto.
    public static func refund(_ refund: FiscalRefund, operatorID: String = "1") -> String {
        let giorno = Date.FormatStyle(date: .numeric, time: .omitted)
            .day(.twoDigits).month(.twoDigits).year(.defaultDigits)
            .locale(Locale(identifier: "it_IT"))
        var rows = "<beginFiscalReceipt operator=\"\(operatorID)\" />"
        rows += "<printRecMessage operator=\"\(operatorID)\" messageType=\"4\""
            + " message=\"\(escape("RESO DOC \(refund.originalDocumentNumber)"
                                   + " DEL \(refund.originalDate.formatted(giorno))"))\" />"
        for line in refund.lines {
            rows += "<printRecRefund operator=\"\(operatorID)\""
                + " description=\"\(escape(line.description))\""
                + " quantity=\"\(line.quantity)\""
                + " unitPrice=\"\(line.unitPrice.xmlValue)\""
                + " department=\"\(line.department)\" justification=\"1\" />"
        }
        rows += "<printRecTotal operator=\"\(operatorID)\" description=\"\(escape(label(.contanti)))\""
            + " payment=\"\(refund.total.xmlValue)\" paymentType=\"\(paymentCode(.contanti))\""
            + " index=\"0\" justification=\"1\" />"
        rows += "<endFiscalReceipt operator=\"\(operatorID)\" />"

        return """
        <?xml version="1.0" encoding="utf-8"?>
        <Service>
        <printerFiscalReceipt>
        \(rows)
        </printerFiscalReceipt>
        </Service>
        """
    }
```

In `EpsonFiscalRegister.swift`:

```swift
    /// Emette un documento di reso sul registratore telematico.
    /// - Parameter refund: Le righe rese e il riferimento all'originale.
    /// - Returns: L'esito con il numero del documento di reso.
    /// - Throws: Un `HardwareError`: `malformedResponse` se la RT non riporta il
    ///   numero, un altro caso se rifiuta o non risponde.
    public func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome {
        let body = try await send(FiscalXML.refund(refund))
        guard let number = element("fiscalReceiptNumber", in: body) else {
            throw HardwareError.malformedResponse("manca fiscalReceiptNumber")
        }
        let (esito, dettaglio) = Self.transmission(from: body)
        return FiscalOutcome(documentNumber: number, zNumber: element("zRepNumber", in: body),
                             transmission: esito, transmissionDetail: dettaglio,
                             rawResponse: body)
    }
```

- [ ] **Step 5: Run test to verify it passes**

Run: `cd Packages/EMEpsonEPOS && swift test && cd ../EMHardwareKit && swift test && cd ../EMCheckout && swift test`
Expected: PASS ovunque.

- [ ] **Step 6: The reso screen**

```swift
// App/Sections/ResoView.swift
import SwiftUI
import EMCore
import EMHardwareKit

/// Il reso di un documento: si spuntano le righe che tornano indietro, la RT
/// emette il documento di reso e il registro lo lega all'originale.
///
/// Un reso non cancella niente: lo scontrino di partenza resta emesso e
/// trasmesso, e il reso è un secondo documento che lo rettifica. È il motivo per
/// cui non c'è nessun bottone «annulla scontrino» da nessuna parte.
struct ResoView: View {
    let client: SupabaseClient
    let documento: FiscalDocument
    let staffId: UUID?

    @State private var righe: [OrderLine] = []
    @State private var quantita: [UUID: Int] = [:]
    @State private var inCorso = false
    @State private var avviso: String?
    @State private var fatto = false
    @Environment(\.dismiss) private var dismiss

    private var totale: Money {
        righe.reduce(Money.zero) { somma, riga in
            somma + Money(cents: riga.unitPriceCents * (quantita[riga.id] ?? 0))
        }
    }

    var body: some View {
        Form {
            Section("Righe da rendere") {
                ForEach(righe) { riga in
                    Stepper(value: Binding(get: { quantita[riga.id] ?? 0 },
                                           set: { quantita[riga.id] = $0 }),
                            in: 0...riga.quantity) {
                        HStack {
                            Text(riga.itemName)
                            Spacer()
                            Text("\(quantita[riga.id] ?? 0) di \(riga.quantity)")
                                .foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
            }
            Section {
                LabeledContent("Totale reso") {
                    Text("€ \(totale.formatted())").bold().monospacedDigit()
                }
                Button("Emetti il reso") { Task { await emetti() } }
                    .disabled(totale <= .zero || inCorso)
            }
            if let avviso {
                Section { Text(avviso).foregroundStyle(.red) }
            }
        }
        .navigationTitle("Reso \(documento.docNumber ?? "")")
        .task { await carica() }
        .alert("Reso emesso", isPresented: $fatto) {
            Button("OK", role: .cancel) { dismiss() }
        } message: { Text("Il documento di reso è stato battuto e registrato.") }
    }

    private func carica() async {
        guard let orderId = documento.orderId else {
            avviso = String(localized: "Questo documento non è legato a un ordine: il reso va fatto a mano sulla RT.")
            return
        }
        righe = (try? await OrderRepository(client: client).lines(orderId: orderId)) ?? []
    }

    private func emetti() async {
        inCorso = true; defer { inCorso = false }
        let daRendere = righe.compactMap { riga -> FiscalReceipt.Line? in
            let q = quantita[riga.id] ?? 0
            guard q > 0 else { return nil }
            return FiscalReceipt.Line(description: riga.itemName, quantity: q,
                                      unitPrice: Money(cents: riga.unitPriceCents),
                                      department: fiscalDepartment(forVat: riga.vatRate))
        }
        guard !daRendere.isEmpty else { return }

        guard let rows = try? await DeviceRepository(client: client).devices(),
              let rt = try? await HardwareComposer.buildRegistry(from: rows).fiscalRegister()
        else {
            avviso = String(localized: "Nessun registratore fiscale configurato in Hardware.")
            return
        }
        let reso = FiscalRefund(lines: daRendere,
                                originalDocumentNumber: documento.docNumber ?? "",
                                originalDate: documento.docDate)
        do {
            // Prima si batte, poi si registra: se l'ordine fosse inverso il
            // registro conterrebbe resi che non sono mai usciti dalla stampante.
            let esito = try await rt.refund(reso)
            try await CheckoutRepository(client: client).recordFiscalDocument(
                kind: .reso, orderId: documento.orderId, parentDocumentId: documento.id,
                docNumber: esito.documentNumber, totalCents: reso.total.cents,
                transmissionStatus: TransmissionStatus(rawValue: esito.transmission.rawValue) ?? .sconosciuto,
                transmissionDetail: esito.transmissionDetail, rawResponse: esito.rawResponse,
                staffId: staffId)
            fatto = true
        } catch let e as HardwareError {
            avviso = e.displayMessage
        } catch {
            avviso = String(describing: error)
        }
    }
}
```

> `fiscalDepartment(forVat:)` vive in `EMCheckout`, che l'app importa già (`ContiView`). Se il compilatore non lo trova, aggiungi `import EMCheckout` in testa al file: è l'app a comporre, quindi può importarli entrambi.

In `DocumentiView`, la riga di uno scontrino guadagna lo swipe:

```swift
                    .swipeActions {
                        if doc.kind == .scontrino {
                            NavigationLink(value: doc) { Label("Reso", systemImage: "arrow.uturn.left") }
                        }
                    }
```

e la destinazione, sulla `List`:

```swift
        .navigationDestination(for: FiscalDocument.self) { doc in
            ResoView(client: client, documento: doc, staffId: nil)
        }
```

`FiscalDocument` deve essere `Hashable` per fare da valore di navigazione: aggiungi `Hashable` alla dichiarazione in `FiscalDocumentModels.swift` (tutti i suoi campi lo sono già).

- [ ] **Step 7: Full verify**

Run: `EM_IT=1 ./scripts/verify.sh`
Expected: `VERIFY OK`.

Smoke manuale (con RT vera o simulata): si incassa un conto → in Documenti compare lo scontrino → swipe → Reso → si spunta una riga → esce il documento di reso → in Documenti c'è, in rosso, e l'incasso di giornata è sceso di quell'importo.

- [ ] **Step 8: Commit**

```bash
git add Packages/EMHardwareKit Packages/EMEpsonEPOS Packages/EMCore App/Sections/ResoView.swift App/Sections/DocumentiView.swift
git commit -m "feat(fiscale): il reso e' un documento che rettifica, non una cancellazione"
```

---

### Task 9: Migrazione 00021 — il conto sospeso

Il buco più grosso della ricerca funzionale (§1.1): il conto lasciato aperto in capo a una persona, non a un tavolo. L'habitué che «segna», il rappresentante che passa venerdì, il tavolo di lavoro che paga a fine mese. Oggi un sospeso o tiene il tavolo occupato per sempre, o sparisce dai conti — e il locale tiene un quaderno.

**Come si registra, fiscalmente.** Sospendere non vuol dire «non battere». Vuol dire battere il documento commerciale con l'importo **non riscosso** (che è il metodo `nonRiscosso` che `EMHardwareKit` ha già, codice pagamento 3): la vendita è registrata il giorno del pasto, come deve essere, e l'incasso successivo non è una seconda vendita. Per questo il Task 6 viene prima: il documento va nel registro.

**Files:**
- Create: `supabase/migrations/00021_sospesi.sql`
- Create: `scripts/check_sospesi_db.sh`
- Modify: `scripts/verify.sh`
- Modify: `Packages/EMCore/Sources/EMCore/OrderModels.swift` (`Order.settledCustomerId`)
- Modify: `Packages/EMCore/Sources/EMCore/LoyaltyModels.swift` (`CustomerOpenBalance`)
- Modify: `Packages/EMCore/Sources/EMCore/CheckoutRepository.swift` (in coda)
- Modify: `Packages/EMCore/Sources/EMCore/LoyaltyRepository.swift` (in coda)

**Interfaces:**
- Consumes: `orders`, `payments`, `customers`, `record_payment` (ultima versione: 00016).
- Produces:
  - `orders.settled_customer_id uuid references customers(id)`
  - vista `customer_open_balance(customer_id, name, card_code, charged_cents, paid_cents, balance_cents, oldest_at, orders_count)`
  - `suspend_order(p_order_id uuid, p_customer_id uuid) returns void`
  - `record_payment(...)` che accetta anche il saldo di un sospeso
  - `Order.settledCustomerId: UUID?`, `CustomerOpenBalance`
  - `CheckoutRepository.suspendOrder(orderId:customerId:)`
  - `LoyaltyRepository.openBalances() -> [CustomerOpenBalance]`, `.suspendedOrders(customerId:) -> [Order]`

- [ ] **Step 1: Write the failing harness**

```bash
# scripts/check_sospesi_db.sh
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00021_sospesi: il conto in capo a una persona, il
# saldo che ne resta, e l'incasso che arriva giorni dopo.
source "$(dirname "$0")/db_assert.sh"

# Prepara un conto da 10,00 € sul tavolo indicato e lascia l'id in em21.order.
# Il piatto e' la Bruschetta (senza ricetta) per non muovere il magazzino di
# un'altra suite, come gia' fanno i test di EMCheckout.
prepara_conto() {
  cat <<'SQL'
do $$
declare v_sub uuid := gen_random_uuid(); v_order uuid;
begin
  perform submit_order(v_sub, (select id from tables where name = 'SOSPESO'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Bruschetta'),
      'quantity', 1)));
  select order_id into v_order from order_submissions where id = v_sub;
  perform set_config('em21.order', v_order::text, true);
end $$;
SQL
}

# Un tavolo dedicato, creato dentro ogni transazione: asserire sul seed condiviso
# si romperebbe appena un'altra suite lascia un ordine aperto lì sopra.
prepara_tavolo() {
  cat <<'SQL'
do $$
declare v_room uuid;
begin
  insert into rooms (name) values ('Sala sospesi') returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'SOSPESO', 4);
end $$;
SQL
}

assert chiuso "sospendere chiude il conto e libera il tavolo" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
end \$\$;
select status from orders where id = current_setting('em21.order')::uuid;
rollback;"

assert t "il conto sospeso resta in capo al cliente" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
end \$\$;
select settled_customer_id = (select id from customers limit 1)
  from orders where id = current_setting('em21.order')::uuid;
rollback;"

assert t "il saldo del cliente e' quello che deve" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
end \$\$;
select balance_cents = (
  select coalesce(sum(unit_price_cents::bigint * quantity), 0)
    from order_lines where order_id = current_setting('em21.order')::uuid)
  + (select covers::bigint * cover_charge_cents from orders
      where id = current_setting('em21.order')::uuid)
from customer_open_balance where customer_id = (select id from customers limit 1);
rollback;"

assert_sql_fails_with 23514 "un conto gia' saldato non si sospende" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
declare v_dovuto bigint;
begin
  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_dovuto
    from order_lines where order_id = current_setting('em21.order')::uuid;
  select v_dovuto + covers::bigint * cover_charge_cents into v_dovuto
    from orders where id = current_setting('em21.order')::uuid;
  perform record_payment(current_setting('em21.order')::uuid, 'contanti',
                         v_dovuto::int, null, null, null, null);
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
end \$\$;
rollback;"

assert_sql_fails_with 23503 "non si sospende in capo a un cliente che non esiste" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
select suspend_order(current_setting('em21.order')::uuid, gen_random_uuid());
rollback;"

assert_sql_fails_with 42501 "la sala non sospende conti" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
select suspend_order(gen_random_uuid(), gen_random_uuid());
rollback;"

# IL SALDO, GIORNI DOPO -------------------------------------------------------
assert 0 "saldare un sospeso azzera il debito" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
declare v_dovuto bigint;
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_dovuto
    from order_lines where order_id = current_setting('em21.order')::uuid;
  select v_dovuto + covers::bigint * cover_charge_cents into v_dovuto
    from orders where id = current_setting('em21.order')::uuid;
  perform record_payment(current_setting('em21.order')::uuid, 'contanti',
                         v_dovuto::int, null, null, null, null);
end \$\$;
select count(*) from customer_open_balance
 where customer_id = (select id from customers limit 1);
rollback;"

assert_sql_fails_with 23514 "non si incassa piu' del dovuto su un sospeso" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
  perform record_payment(current_setting('em21.order')::uuid, 'contanti',
                         999999, null, null, null, null);
end \$\$;
rollback;"

assert_sql_fails_with 23514 "un conto chiuso e NON sospeso non riapre alla cassa" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
declare v_dovuto bigint;
begin
  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_dovuto
    from order_lines where order_id = current_setting('em21.order')::uuid;
  select v_dovuto + covers::bigint * cover_charge_cents into v_dovuto
    from orders where id = current_setting('em21.order')::uuid;
  perform record_payment(current_setting('em21.order')::uuid, 'contanti',
                         v_dovuto::int, null, null, null, null);
  -- ora e' chiuso e pagato: un altro incasso sopra non ci va
  perform record_payment(current_setting('em21.order')::uuid, 'contanti',
                         100, null, null, null, null);
end \$\$;
rollback;"

# L'INCASSO DI GIORNATA (la ragione per cui il Task 6 ha rifatto revenue_today) -
assert 0 "un sospeso non entra nell'incasso del giorno del pasto" "
begin;
delete from payments; delete from fiscal_documents;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
end \$\$;
reset role;
select revenue_today();
rollback;"

assert 500 "...e ci entra il giorno in cui il cliente paga" "
begin;
delete from payments; delete from fiscal_documents;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
  perform record_payment(current_setting('em21.order')::uuid, 'contanti',
                         500, null, null, null, null);
end \$\$;
reset role;
select revenue_today();
rollback;"

echo "SOSPESI DB OK"
```

```bash
chmod +x scripts/check_sospesi_db.sh
```

- [ ] **Step 2: Run the harness to verify it fails**

Run: `./scripts/check_sospesi_db.sh`
Expected: FAIL — `function suspend_order(uuid, uuid) does not exist`.

- [ ] **Step 3: Write the migration**

```sql
-- supabase/migrations/00021_sospesi.sql
--
-- Il conto sospeso: chiuso, ma in capo a una persona invece che a un tavolo.
--
-- Non e' uno stato nuovo. Un sospeso e' la combinazione di tre cose che esistono
-- gia': l'ordine e' `chiuso` (quindi il tavolo e' libero), ha
-- `settled_customer_id` valorizzato, e i pagamenti non coprono il dovuto. Uno
-- stato in piu' avrebbe voluto dire rivedere ogni `where status = ...` del
-- sistema; cosi' il tavolo si libera, il KDS smette di mostrarlo e la mappa lo
-- dimentica senza che nessuna di quelle query sappia cos'e' un sospeso.
--
-- Il documento fiscale lo emette la cassa PRIMA di chiamare questa funzione, con
-- l'importo non riscosso: la vendita si registra il giorno del pasto, e
-- l'incasso di giorni dopo non e' una seconda vendita.

alter table orders add column settled_customer_id uuid references customers (id);
create index orders_by_settled_customer on orders (settled_customer_id)
  where settled_customer_id is not null;

-- Quanto deve, chi deve, e da quanto.
--
-- La lateral filtra gli ordini gia' saldati (`on conto.dovuto > conto.pagato`):
-- cosi' `oldest_at` e' davvero il piu' vecchio non pagato, e non la prima volta
-- che quel cliente ha mangiato qui. Un cliente che non deve niente non compare
-- affatto, che e' quello che serve a una sezione «Da saldare».
create view customer_open_balance with (security_invoker = true) as
select c.id                                            as customer_id,
       c.name,
       c.card_code,
       sum(conto.dovuto)::bigint                       as charged_cents,
       sum(conto.pagato)::bigint                       as paid_cents,
       (sum(conto.dovuto) - sum(conto.pagato))::bigint as balance_cents,
       min(o.closed_at)                                as oldest_at,
       count(*)::int                                   as orders_count
from customers c
join orders o
  on o.settled_customer_id = c.id and o.status = 'chiuso'
join lateral (
  select coalesce((select sum(ol.unit_price_cents::bigint * ol.quantity)
                     from order_lines ol where ol.order_id = o.id), 0)
         + (o.covers::bigint * o.cover_charge_cents)                 as dovuto,
         coalesce((select sum(p.amount_cents::bigint)
                     from payments p where p.order_id = o.id), 0)    as pagato
) conto on conto.dovuto > conto.pagato
group by c.id, c.name, c.card_code;
grant select on customer_open_balance to authenticated;

-- Lascia il conto in sospeso su un cliente.
--
-- Chiude l'ordine senza incassarlo: e' l'unico posto del sistema dove un ordine
-- si chiude con dei soldi ancora da prendere, e per questo pretende un cliente
-- a cui intestarlo. Senza, il debito non sarebbe di nessuno.
create or replace function suspend_order(p_order_id uuid, p_customer_id uuid)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_total bigint;
  v_paid bigint;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato a lasciare in sospeso' using errcode = '42501';
  end if;
  if not exists (select 1 from customers where id = p_customer_id) then
    raise exception 'cliente inesistente' using errcode = '23503';
  end if;

  perform 1 from orders where id = p_order_id and status = 'aperto' for update;
  if not found then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;

  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_total
    from order_lines where order_id = p_order_id;
  select v_total + coalesce(covers::bigint * cover_charge_cents, 0) into v_total
    from orders where id = p_order_id;
  select coalesce(sum(amount_cents::bigint), 0) into v_paid
    from payments where order_id = p_order_id;

  if v_paid >= v_total then
    raise exception 'il conto e gia saldato: non c e niente da sospendere'
      using errcode = '23514';
  end if;

  update orders
     set settled_customer_id = p_customer_id,
         status = 'chiuso',
         closed_at = now()
   where id = p_order_id;
end;
$$;
revoke execute on function suspend_order(uuid, uuid) from public, anon;
grant execute on function suspend_order(uuid, uuid) to authenticated;

-- record_payment: incassa anche un sospeso.
--
-- Fin qui pretendeva un ordine `aperto`, ed era giusto: un conto chiuso e'
-- incassato, e riaprirlo sarebbe stata la porta per riscrivere i conti di ieri.
-- Il sospeso e' l'unica eccezione, ed e' stretta: ordine chiuso, intestato a un
-- cliente, e per non piu' di quello che resta da prendere.
--
-- Corpo di 00016 con: la lettura di stato e cliente al posto del solo lock, il
-- ramo del sospeso, il tetto sull'importo, e la chiusura che scatta solo per gli
-- ordini che erano aperti (un sospeso e' gia' chiuso).
create or replace function record_payment(
  p_order_id uuid, p_method text, p_amount_cents int,
  p_pos_reference text, p_fiscal_document text, p_staff_id uuid, p_customer_id uuid
) returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_payment uuid;
  v_total bigint;
  v_paid bigint;
  v_status text;
  v_settled uuid;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato a incassare' using errcode = '42501';
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 then
    raise exception 'importo non valido' using errcode = '23514';
  end if;

  -- Blocca l'ordine: serializza incassi concorrenti sullo stesso conto.
  select status, settled_customer_id into v_status, v_settled
    from orders where id = p_order_id for update;
  if not found then
    raise exception 'ordine inesistente' using errcode = '23514';
  end if;

  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_total
    from order_lines where order_id = p_order_id;
  -- Il coperto congelato sull'ordine: non e' una riga, ma e' dovuto lo stesso.
  select v_total + coalesce(covers::bigint * cover_charge_cents, 0) into v_total
    from orders where id = p_order_id;
  select coalesce(sum(amount_cents::bigint), 0) into v_paid
    from payments where order_id = p_order_id;

  if v_status = 'aperto' then
    null;   -- la strada normale
  elsif v_status = 'chiuso' and v_settled is not null and v_paid < v_total then
    -- Saldo di un sospeso. Piu' del residuo non si prende: un importo digitato
    -- storto creerebbe un credito fantasma che nessuna schermata mostra.
    if p_amount_cents::bigint > v_total - v_paid then
      raise exception 'importo superiore a quanto resta da saldare' using errcode = '23514';
    end if;
  else
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;

  insert into payments (order_id, method, amount_cents, pos_reference,
                        fiscal_document, staff_id, customer_id)
    values (p_order_id, p_method, p_amount_cents, p_pos_reference,
            p_fiscal_document, p_staff_id, p_customer_id)
    returning id into v_payment;

  if v_status = 'aperto' and v_paid + p_amount_cents::bigint >= v_total then
    update orders set status = 'chiuso', closed_at = now() where id = p_order_id;
  end if;
  return v_payment;
end;
$$;
```

- [ ] **Step 4: Run the harness to verify it passes**

Run: `supabase db reset && ./scripts/check_sospesi_db.sh`
Expected: `SOSPESI DB OK`.

Run: `./scripts/check_payments_db.sh && ./scripts/check_loyalty_db.sh && ./scripts/check_fiscal_db.sh`
Expected: OK. `record_payment` è riscritta: sono gli harness che la esercitano.

- [ ] **Step 5: Extend the Swift models**

In `OrderModels.swift`, `Order`:

```swift
    /// Il cliente a cui il conto è intestato quando è stato lasciato in sospeso;
    /// `nil` per tutti gli altri. Un ordine `chiuso` con questo campo valorizzato
    /// e i pagamenti sotto il totale **è** un sospeso: non c'è uno stato apposta.
    public let settledCustomerId: UUID?
```
```swift
        case settledCustomerId = "settled_customer_id"
```
```swift
        settledCustomerId = try c.decodeIfPresent(UUID.self, forKey: .settledCustomerId)
```

In `LoyaltyModels.swift`:

```swift
/// Quanto un cliente deve ancora, sui conti lasciati in sospeso
/// (vista `customer_open_balance`).
///
/// Chi non deve niente non compare: la vista non lo restituisce affatto.
public struct CustomerOpenBalance: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let cardCode: String?
    /// Il totale addebitato sui conti ancora scoperti, in centesimi.
    public let chargedCents: Int
    /// Quanto è già stato versato su quei conti.
    public let paidCents: Int
    /// Quanto resta da saldare.
    public let balanceCents: Int
    /// Da quando è aperto il più vecchio conto scoperto.
    public let oldestAt: Date?
    /// Su quanti conti è distribuito il debito.
    public let ordersCount: Int

    public init(id: UUID, name: String, cardCode: String?, chargedCents: Int,
                paidCents: Int, balanceCents: Int, oldestAt: Date?, ordersCount: Int) {
        self.id = id
        self.name = name
        self.cardCode = cardCode
        self.chargedCents = chargedCents
        self.paidCents = paidCents
        self.balanceCents = balanceCents
        self.oldestAt = oldestAt
        self.ordersCount = ordersCount
    }

    enum CodingKeys: String, CodingKey {
        case name
        case id = "customer_id"
        case cardCode = "card_code"
        case chargedCents = "charged_cents"
        case paidCents = "paid_cents"
        case balanceCents = "balance_cents"
        case oldestAt = "oldest_at"
        case ordersCount = "orders_count"
    }
}
```

In coda a `CheckoutRepository`:

```swift
    /// Lascia il conto in sospeso in capo a un cliente: l'ordine si chiude, il
    /// tavolo si libera, il debito resta.
    ///
    /// Il documento fiscale con l'importo non riscosso va battuto **prima** di
    /// chiamarla: la vendita si registra il giorno del pasto.
    /// - Throws: Un errore di rete o dell'RPC (`42501` da una postazione che non
    ///   incassa, `23503` se il cliente non esiste, `23514` se il conto è già
    ///   saldato o non è aperto).
    public func suspendOrder(orderId: UUID, customerId: UUID) async throws {
        struct Params: Encodable { let p_order_id: UUID; let p_customer_id: UUID }
        _ = try await client.rpc("suspend_order", params: Params(
            p_order_id: orderId, p_customer_id: customerId)).execute()
    }
```

In coda a `LoyaltyRepository`:

```swift
    /// I clienti che hanno conti da saldare, dal debito più alto.
    public func openBalances() async throws -> [CustomerOpenBalance] {
        try await client.from("customer_open_balance").select()
            .order("balance_cents", ascending: false).execute().value
    }

    /// I conti sospesi di un cliente, dal più vecchio.
    public func suspendedOrders(customerId: UUID) async throws -> [Order] {
        try await client.from("orders").select()
            .eq("settled_customer_id", value: customerId)
            .eq("status", value: "chiuso")
            .order("closed_at").execute().value
    }
```

- [ ] **Step 6: Run the package tests and hook the harness**

Run: `cd Packages/EMCore && swift test`
Expected: PASS.

In `scripts/verify.sh`, dopo il blocco fiscale:

```bash
  echo "== Sospesi DB harness =="
  ./scripts/check_sospesi_db.sh
```

- [ ] **Step 7: Commit**

```bash
git add supabase/migrations/00021_sospesi.sql scripts/check_sospesi_db.sh scripts/verify.sh Packages/EMCore
git commit -m "feat(db): il conto sospeso, in capo a una persona e non a un tavolo"
```

---

### Task 10: Sospendere in cassa, saldare da Clienti

**Files:**
- Modify: `Packages/EMCheckout/Sources/EMCheckout/FiscalMapping.swift` (`buildFiscalReceipt` con il non riscosso)
- Modify: `Packages/EMCheckout/Sources/EMCheckout/CheckoutModel.swift`
- Modify: `Packages/EMCheckout/Sources/EMCheckout/CheckoutView.swift`
- Modify: `Packages/EMLoyalty/Sources/EMLoyalty/LoyaltyModel.swift` e `ClientiView.swift`
- Modify: `App/Shell/RoleShellView.swift` (la destinazione di navigazione per i conti sospesi)
- Test: `Packages/EMCheckout/Tests/EMCheckoutTests/SuspendedBillTests.swift` (create)

**Interfaces:**
- Consumes: `CheckoutRepository.suspendOrder(orderId:customerId:)`, `LoyaltyRepository.openBalances()/.suspendedOrders(customerId:)`, `Order.settledCustomerId`, `FiscalDocumentKind`, `TransmissionStatus`.
- Produces:
  - `buildFiscalReceipt(bill:payments:unpaid:) -> FiscalReceipt` (parametro nuovo con default `.zero`)
  - `CheckoutModel.isSuspended: Bool`, `.suspend() async`
  - `LoyaltyModel.openBalances: [CustomerOpenBalance]`, `.suspendedOrders(of:) async -> [Order]`

- [ ] **Step 1: Write the failing test**

```swift
// Packages/EMCheckout/Tests/EMCheckoutTests/SuspendedBillTests.swift
import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import EMCheckout

@Suite("Conto sospeso")
struct SuspendedBillTests {
    private func bill(cents: Int) -> Bill {
        Bill(lines: [OrderLine(id: UUID(), orderId: UUID(), menuItemId: UUID(),
                               itemName: "Bruschetta", unitPriceCents: cents,
                               department: "cucina", vatRate: 10, quantity: 1,
                               variants: [], note: nil, course: 1,
                               status: .servita, createdAt: Date())],
             covers: 0, coverChargeCents: 0)
    }

    @Test("Il documento di un sospeso porta l'importo come non riscosso")
    func unpaidBecomesNonRiscosso() {
        let receipt = buildFiscalReceipt(bill: bill(cents: 1000), payments: [],
                                         unpaid: Money(cents: 1000))
        #expect(receipt.payments.count == 1)
        #expect(receipt.payments.first?.method == .nonRiscosso)
        #expect(receipt.payments.first?.amount == Money(cents: 1000))
        // Il totale delle righe non cambia: la vendita e' quella, cambia come e'
        // stata (non) pagata.
        #expect(receipt.total == Money(cents: 1000))
    }

    @Test("Un acconto e il resto in sospeso stanno insieme sullo stesso documento")
    func partialPaymentPlusUnpaid() {
        let acconto = Payment(id: UUID(), orderId: UUID(), method: .contanti,
                              amountCents: 400, posReference: nil, fiscalDocument: nil,
                              customerId: nil, staffId: nil, createdAt: Date())
        let receipt = buildFiscalReceipt(bill: bill(cents: 1000), payments: [acconto],
                                         unpaid: Money(cents: 600))
        #expect(receipt.payments.map(\.method) == [.contanti, .nonRiscosso])
        #expect(receipt.payments.reduce(Money.zero) { $0 + $1.amount } == Money(cents: 1000))
    }

    @Test("Senza sospeso il documento è identico a prima")
    func noUnpaidChangesNothing() {
        let pagato = Payment(id: UUID(), orderId: UUID(), method: .contanti,
                             amountCents: 1000, posReference: nil, fiscalDocument: nil,
                             customerId: nil, staffId: nil, createdAt: Date())
        let receipt = buildFiscalReceipt(bill: bill(cents: 1000), payments: [pagato])
        #expect(receipt.payments.map(\.method) == [.contanti])
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd Packages/EMCheckout && swift test --filter "Conto sospeso"`
Expected: FAIL in compilazione — `extra argument 'unpaid' in call`.

- [ ] **Step 3: Extend `buildFiscalReceipt`**

In `FiscalMapping.swift`, la firma guadagna un parametro con default (così i due chiamanti esistenti restano validi) e in coda ai pagamenti si aggiunge il non riscosso:

```swift
/// Costruisce il documento commerciale da battere: le righe del conto con il loro
/// reparto fiscale, il coperto come ultima riga, e i pagamenti registrati tradotti
/// nei metodi della RT.
///
/// Il coperto è dovuto ma non è una riga d'ordine: senza questa riga la RT
/// batterebbe un totale più basso di quanto si è incassato.
///
/// - Parameter unpaid: L'importo lasciato in sospeso, che entra sul documento
///   come `nonRiscosso`. È così che un conto sospeso si registra: la vendita
///   risulta il giorno del pasto, e l'incasso di giorni dopo non è una seconda
///   vendita. `.zero` (il default) per un conto saldato.
public func buildFiscalReceipt(bill: Bill, payments: [Payment],
                               unpaid: Money = .zero) -> FiscalReceipt {
    var lines = bill.lines.map {
        FiscalReceipt.Line(description: $0.name, quantity: $0.quantity,
                           unitPrice: $0.unitPrice,
                           department: fiscalDepartment(forVat: $0.vatRate))
    }
    if bill.coverCharge > .zero {
        lines.append(FiscalReceipt.Line(
            description: String(localized: "Coperto", bundle: .module),
            quantity: bill.covers, unitPrice: Money(cents: bill.coverChargeCents),
            department: fiscalDepartment(forVat: coverChargeVat)))
    }
    var righePagamento = payments.map {
        FiscalReceipt.Payment(method: fiscalMethod($0.method),
                              amount: Money(cents: $0.amountCents))
    }
    if unpaid > .zero {
        righePagamento.append(FiscalReceipt.Payment(method: .nonRiscosso, amount: unpaid))
    }
    return FiscalReceipt(lines: lines, payments: righePagamento)
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd Packages/EMCheckout && swift test`
Expected: PASS, inclusi i test di split e coperto già esistenti.

- [ ] **Step 5: `CheckoutModel` sa sospendere e sa di essere un sospeso**

In `CheckoutModel`, nuovo stato e nuovo metodo:

```swift
    /// `true` quando questo conto è già stato lasciato in sospeso: si può ancora
    /// incassare, ma **non** si batte un secondo scontrino — la vendita è già
    /// stata registrata il giorno del pasto.
    public private(set) var isSuspended = false
```

in `load()`, dopo aver letto l'ordine:

```swift
            isSuspended = letto.settledCustomerId != nil && letto.status == .chiuso
```

e il metodo nuovo:

```swift
    /// Lascia il conto in sospeso in capo al cliente agganciato.
    ///
    /// Batte il documento commerciale con l'importo residuo come **non
    /// riscosso** — che è come la legge vuole sia registrato un corrispettivo non
    /// incassato — lo mette nel registro, e solo allora chiude l'ordine
    /// intestandolo al cliente. In quest'ordine: se la RT rifiuta, il conto resta
    /// aperto e il tavolo occupato, che è la situazione recuperabile.
    /// - Throws: `CheckoutError.noCustomer` se non c'è un cliente agganciato, o
    ///   l'errore della RT.
    public func suspend() async throws {
        guard let customer else { throw CheckoutError.noCustomer }
        guard outstanding > .zero else { throw CheckoutError.nothingToSuspend }
        let receipt = buildFiscalReceipt(bill: bill, payments: payments, unpaid: outstanding)
        let out = try await fiscal.receipt(receipt)
        try await checkout.stampFiscalDocument(orderId: orderId, document: out.documentNumber)
        try? await checkout.recordFiscalDocument(
            kind: .scontrino, orderId: orderId, parentDocumentId: nil,
            docNumber: out.documentNumber, totalCents: bill.total.cents,
            transmissionStatus: TransmissionStatus(rawValue: out.transmission.rawValue) ?? .sconosciuto,
            transmissionDetail: out.transmissionDetail, rawResponse: out.rawResponse,
            staffId: staffId)
        try await checkout.suspendOrder(orderId: orderId, customerId: customer.id)
        await load()
    }
```

e i casi d'errore:

```swift
public enum CheckoutError: Error, Equatable {
    case notFullyPaid(missing: Money)
    /// Si è chiesto di sospendere senza aver agganciato un cliente: il debito
    /// dev'essere di qualcuno.
    case noCustomer
    /// Non c'è niente da sospendere: il conto è già saldato.
    case nothingToSuspend
}
```

- [ ] **Step 6: I due bottoni in cassa**

In `CheckoutView`, nella sezione `Cliente`, sotto il riscatto punti:

```swift
                    if model.outstanding > .zero && !model.isSuspended {
                        Button("Lascia in sospeso su \(cliente.name)",
                               systemImage: "clock.arrow.circlepath") {
                            Task {
                                do { try await model.suspend(); showSuspended = true }
                                catch { /* model.lastError è già a schermo */ }
                            }
                        }
                    }
```

e il blocco finale cambia: su un conto sospeso non si batte un secondo scontrino.

```swift
            } else if model.isSuspended {
                Section {
                    Label("Conto già in sospeso: lo scontrino è stato battuto il giorno del pasto.",
                          systemImage: "checkmark.seal")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                Section {
                    Button("Batti scontrino e chiudi") { /* …com'è oggi… */ }
                        .buttonStyle(.borderedProminent)
                }
            }
```

con `@State private var showSuspended = false` e l'alert:

```swift
        .alert("Conto in sospeso", isPresented: $showSuspended) {
            Button("OK", role: .cancel) {}
        } message: { Text("Lo scontrino è stato battuto come non riscosso. Il tavolo è libero.") }
```

- [ ] **Step 7: «Da saldare» in Clienti**

In `LoyaltyModel`:

```swift
    /// I clienti che hanno conti da saldare. Vuoto è la condizione normale.
    public private(set) var openBalances: [CustomerOpenBalance] = []
```

nel metodo `load()`, accanto al caricamento dei clienti:

```swift
        openBalances = (try? await repository.openBalances()) ?? []
```

e:

```swift
    /// I conti sospesi di un cliente, dal più vecchio.
    public func suspendedOrders(of customerId: UUID) async -> [Order] {
        (try? await repository.suspendedOrders(customerId: customerId)) ?? []
    }
```

In `ClientiView`, in cima alla `List`, prima della sezione «Clienti»:

```swift
            if !model.openBalances.isEmpty {
                Section("Da saldare") {
                    ForEach(model.openBalances) { saldo in
                        NavigationLink(value: saldo.id) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(saldo.name).font(.headline)
                                    if let da = saldo.oldestAt {
                                        Text("dal \(da.formatted(date: .abbreviated, time: .omitted)) · \(saldo.ordersCount) conti")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text("€ \(Money(cents: saldo.balanceCents).formatted())")
                                    .bold().monospacedDigit().foregroundStyle(.orange)
                            }
                        }
                    }
                }
            }
```

- [ ] **Step 8: L'app compone la navigazione**

`EMLoyalty` non può importare `EMCheckout` (i pacchetti feature non si importano fra loro): la destinazione la mette l'app. In `RoleShellView.content(for:)`:

```swift
        case .clienti:
            ClientiView(client: model.client,
                        scanner: CameraBarcodeSource.isAvailable ? CameraBarcodeSource() : nil)
                // Un tap su un cliente con debito porta ai suoi conti sospesi, e
                // da lì al checkout. Il legame fra i due pacchetti lo fa qui
                // l'app, che è l'unico compositore (spec §4).
                .navigationDestination(for: UUID.self) { customerId in
                    SospesiDiClienteView(client: model.client, customerId: customerId,
                                         staff: staff)
                }
```

e la vista di mezzo, che sta nell'app perché tocca entrambi i mondi:

```swift
// App/Sections/SospesiDiClienteView.swift
import SwiftUI
import EMCore
import EMHardwareKit
import EMCheckout

/// I conti che un cliente ha lasciato in sospeso: uno per riga, un tap per
/// saldarlo. Il checkout che si apre non batte un secondo scontrino — quello è
/// già stato emesso il giorno del pasto, come non riscosso.
struct SospesiDiClienteView: View {
    let client: SupabaseClient
    let customerId: UUID
    let staff: Staff

    @State private var ordini: [Order] = []
    @State private var fiscal: (any FiscalRegister)?
    @State private var terminal: (any PaymentTerminal)?

    var body: some View {
        List(ordini) { ordine in
            NavigationLink {
                if let fiscal {
                    CheckoutView(client: client, orderId: ordine.id, staffId: staff.id,
                                 fiscal: fiscal, terminal: terminal)
                } else {
                    ContentUnavailableView("Registratore fiscale non configurato",
                        systemImage: "printer.dotmatrix")
                }
            } label: {
                LabeledContent {
                    Text(ordine.closedAt ?? ordine.openedAt,
                         format: .dateTime.day().month().year())
                        .foregroundStyle(.secondary)
                } label: {
                    Text("Conto del \(ordine.openedAt, format: .dateTime.day().month())")
                }
            }
        }
        .overlay {
            if ordini.isEmpty {
                ContentUnavailableView("Nessun conto in sospeso", systemImage: "checkmark.seal")
            }
        }
        .navigationTitle("Da saldare")
        .task {
            ordini = (try? await LoyaltyRepository(client: client)
                .suspendedOrders(customerId: customerId)) ?? []
            if let rows = try? await DeviceRepository(client: client).devices() {
                let registry = await HardwareComposer.buildRegistry(from: rows)
                fiscal = try? await registry.fiscalRegister()
                terminal = try? await registry.paymentTerminal()
            }
        }
    }
}
```

- [ ] **Step 9: Full verify**

Run: `EM_IT=1 ./scripts/verify.sh`
Expected: `VERIFY OK`, incluso `SOSPESI DB OK`.

Smoke manuale: si apre un tavolo, si batte un piatto, in cassa si aggancia un cliente e si tocca «Lascia in sospeso» → la RT stampa con «Non riscosso» → il tavolo è libero → in Clienti compare «Da saldare» con l'importo → si tocca, si apre il conto, si incassa in contanti → il cliente sparisce da «Da saldare» e l'incasso di oggi è salito di quell'importo.

- [ ] **Step 10: Commit**

```bash
git add Packages/EMCheckout Packages/EMLoyalty App/Sections/SospesiDiClienteView.swift App/Shell/RoleShellView.swift
git commit -m "feat(cassa): il conto si lascia in sospeso e si salda dai clienti"
```

---
### Task 11: I buoni pasto

Il titolare ha detto che il locale li accetta. Un buono pasto non è contante e non è elettronico: è un titolo che il locale incassa dall'emittente, e ha una regola sua — **non dà resto**. Un buono da 8,00 € su un conto da 6,00 € vale 6,00 €, e i 2,00 € non tornano indietro a nessuno.

**Files:**
- Create: `supabase/migrations/00022_buoni_pasto.sql`
- Modify: `scripts/check_payments_db.sh` (due asserzioni in coda)
- Modify: `Packages/EMCore/Sources/EMCore/OrderModels.swift:427-429` (`CheckoutPaymentMethod`)
- Modify: `Packages/EMHardwareKit/Sources/EMHardwareKit/FiscalReceipt.swift:63-70` (`PaymentMethod`)
- Modify: `Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/FiscalXML.swift:10-24` (codice ed etichetta)
- Modify: `Packages/EMCheckout/Sources/EMCheckout/FiscalMapping.swift` (`fiscalMethod`)
- Modify: `Packages/EMCheckout/Sources/EMCheckout/Bill.swift` (`voucherAmount`)
- Modify: `Packages/EMCheckout/Sources/EMCheckout/CheckoutModel.swift` (`takeVoucher`)
- Modify: `Packages/EMCheckout/Sources/EMCheckout/CheckoutView.swift`
- Test: `Packages/EMCheckout/Tests/EMCheckoutTests/VoucherTests.swift` (create)

**Interfaces:**
- Consumes: `payments`, `record_payment` (versione 00021), `Money`.
- Produces:
  - `payments.method` accetta `'buono_pasto'`
  - `CheckoutPaymentMethod.buonoPasto`, `PaymentMethod.buonoPasto`
  - `voucherAmount(value:count:outstanding:) -> Money`
  - `CheckoutModel.takeVoucher(value:count:) async`

- [ ] **Step 1: Write the failing test**

```swift
// Packages/EMCheckout/Tests/EMCheckoutTests/VoucherTests.swift
import Testing
import EMHardwareKit
import EMCore
@testable import EMCheckout

@Suite("Buoni pasto")
struct VoucherTests {
    @Test("Due buoni da 8 € su un conto da 20 € valgono 16 €")
    func addsUpBelowTheBill() {
        #expect(voucherAmount(value: Money(cents: 800), count: 2,
                              outstanding: Money(cents: 2000)) == Money(cents: 1600))
    }

    @Test("Un buono da 8 € su un conto da 6 € vale 6 €: il resto non si dà")
    func neverGivesChange() {
        // È la regola che distingue un buono dal contante, e l'unica ragione per
        // cui questa funzione esiste invece di una moltiplicazione a schermo.
        #expect(voucherAmount(value: Money(cents: 800), count: 1,
                              outstanding: Money(cents: 600)) == Money(cents: 600))
    }

    @Test("Un conto già saldato non assorbe buoni")
    func nothingLeftTakesNothing() {
        #expect(voucherAmount(value: Money(cents: 800), count: 1,
                              outstanding: .zero) == .zero)
    }

    @Test("Zero buoni, zero importo")
    func zeroCount() {
        #expect(voucherAmount(value: Money(cents: 800), count: 0,
                              outstanding: Money(cents: 2000)) == .zero)
    }

    @Test("Il buono pasto sulla RT non è né contante né elettronico")
    func hasItsOwnFiscalMethod() {
        #expect(fiscalMethod(.buonoPasto) == .buonoPasto)
        #expect(fiscalMethod(.contanti) == .contanti)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd Packages/EMCheckout && swift test --filter "Buoni pasto"`
Expected: FAIL in compilazione — `cannot find 'voucherAmount' in scope`.

- [ ] **Step 3: Write the migration**

```sql
-- supabase/migrations/00022_buoni_pasto.sql
--
-- I buoni pasto sono un metodo di pagamento a se': non contante (non danno
-- resto) e non elettronico (li si incassa dall'emittente, non dal circuito).
-- Tenerli sotto 'altro' avrebbe voluto dire non poterli mai contare, ed e'
-- proprio contarli che serve quando si manda la distinta all'emittente.
alter table payments drop constraint payments_method_check;
alter table payments add constraint payments_method_check
  check (method in ('contanti','pos','altro','buono_pasto'));
```

> Il nome del vincolo generato da Postgres per un `check` inline su colonna è `<tabella>_<colonna>_check`. Verificalo prima con
> `docker exec -i supabase_db_easymanager psql -U postgres -d postgres -tAc "select conname from pg_constraint where conrelid = 'payments'::regclass and contype = 'c'"`
> e usa il nome che risponde: un `drop constraint` sul nome sbagliato fa fallire la migrazione, che è meglio del contrario ma va evitato.

- [ ] **Step 4: Extend the harness**

In coda a `scripts/check_payments_db.sh`, prima dell'`echo` finale:

```bash
# --- Buoni pasto (00022) ----------------------------------------------------
assert_sql_succeeds "un buono pasto e' un metodo valido" "
begin;
do \$\$
declare v_order uuid;
begin
  insert into orders (table_id, channel, covers, status)
    values (null, 'asporto', 1, 'aperto') returning id into v_order;
  insert into payments (order_id, method, amount_cents)
    values (v_order, 'buono_pasto', 800);
end \$\$;
rollback;"

assert_sql_fails_with 23514 "un metodo inventato resta rifiutato" "
begin;
do \$\$
declare v_order uuid;
begin
  insert into orders (table_id, channel, covers, status)
    values (null, 'asporto', 1, 'aperto') returning id into v_order;
  insert into payments (order_id, method, amount_cents)
    values (v_order, 'bitcoin', 800);
end \$\$;
rollback;"
```

Run: `supabase db reset && ./scripts/check_payments_db.sh`
Expected: `PAYMENTS DB OK` (o l'`echo` finale che quel file già usa).

- [ ] **Step 5: Extend the types**

`EMCore/OrderModels.swift`:

```swift
/// Il metodo di un ``Payment`` come persistito (schema §5). Distinto dal
/// `PaymentMethod` fiscale di EMHardwareKit: qui è il dato, là è come lo batte la RT.
public enum CheckoutPaymentMethod: String, Codable, Sendable, CaseIterable {
    case contanti, pos, altro
    /// Buono pasto (ticket restaurant). Non è contante — non dà resto — e non è
    /// elettronico: si incassa dall'emittente, e per farlo bisogna saper dire
    /// quanti se ne sono presi.
    case buonoPasto = "buono_pasto"
}
```

`EMHardwareKit/FiscalReceipt.swift`, in `PaymentMethod`:

```swift
    /// Buono pasto: sulla RT ha un descrittore proprio, distinto da contante ed
    /// elettronico.
    case buonoPasto
```

`EMEpsonEPOS/FiscalXML.swift`: il codice diventa una coppia (tipo, indice), perché è così che le RT italiane distinguono i descrittori dentro lo stesso tipo di pagamento.

```swift
    /// Codici pagamento della RT: tipo e indice del descrittore.
    ///
    /// 0 contanti, 2 elettronico, 3 non riscosso. Il buono pasto sta sul tipo 3
    /// con indice 1, che è la configurazione più comune sulle RT italiane
    /// (i ticket sono corrispettivo non riscosso in contante, e l'indice sceglie
    /// il descrittore).
    ///
    // ponytail: tipo e indice sono la manopola di taratura, come la mappa dei
    // reparti IVA in EMCheckout/FiscalMapping. Se la RT del locale ha i ticket
    // altrove si cambia QUI, e basta. Un valore sbagliato non perde denaro:
    // sbaglia la ripartizione sul rapporto Z, e si vede con una battitura di
    // prova prima del go-live (vedi la checklist finale del piano).
    static func paymentCode(_ method: PaymentMethod) -> (type: Int, index: Int) {
        switch method {
        case .contanti: (0, 0)
        case .elettronico: (2, 0)
        case .nonRiscosso: (3, 0)
        case .buonoPasto: (3, 1)
        }
    }

    static func label(_ method: PaymentMethod) -> String {
        switch method {
        case .contanti: "Contante"
        case .elettronico: "Elettronico"
        case .nonRiscosso: "Non riscosso"
        case .buonoPasto: "Buono pasto"
        }
    }
```

e nel corpo di `receipt(_:operatorID:)`, dove oggi c'è `index="0"`:

```swift
        for payment in receipt.payments {
            let codice = paymentCode(payment.method)
            rows += "<printRecTotal operator=\"\(operatorID)\""
                + " description=\"\(escape(label(payment.method)))\""
                + " payment=\"\(payment.amount.xmlValue)\""
                + " paymentType=\"\(codice.type)\""
                + " index=\"\(codice.index)\" justification=\"1\" />"
        }
```

(Lo stesso in `refund(_:operatorID:)` del Task 8, che usa `paymentCode(.contanti)`.)

`EMCheckout/FiscalMapping.swift`:

```swift
public func fiscalMethod(_ method: CheckoutPaymentMethod) -> PaymentMethod {
    switch method {
    case .contanti:   .contanti
    case .pos:        .elettronico
    case .altro:      .nonRiscosso
    case .buonoPasto: .buonoPasto
    }
}
```

- [ ] **Step 6: The no-change rule**

In coda a `EMCheckout/Bill.swift`:

```swift
/// Quanto vale, sul conto, un pugno di buoni pasto.
///
/// Mai più di quanto resta da pagare: un buono da 8,00 € su un conto da 6,00 €
/// vale 6,00 €, e i 2,00 € non tornano indietro. È la differenza fra un buono e
/// il contante, ed è il motivo per cui questa funzione esiste invece di una
/// moltiplicazione fatta a schermo.
/// - Parameters:
///   - value: Il valore facciale di un buono.
///   - count: Quanti buoni consegna il cliente.
///   - outstanding: Quanto resta da incassare.
/// - Returns: L'importo da registrare come pagamento.
public func voucherAmount(value: Money, count: Int, outstanding: Money) -> Money {
    guard count > 0, value > .zero, outstanding > .zero else { return .zero }
    return Money(cents: min(value.cents * count, outstanding.cents))
}
```

In `CheckoutModel`:

```swift
    /// Incassa una quota in buoni pasto. L'eccedenza si perde: non si dà resto
    /// su un buono, e registrarne il valore pieno gonfierebbe l'incasso di
    /// denaro che nessuno ha ricevuto.
    /// - Parameters:
    ///   - value: Il valore facciale del buono.
    ///   - count: Quanti buoni.
    public func takeVoucher(value: Money, count: Int) async {
        await record(method: .buonoPasto,
                     amount: voucherAmount(value: value, count: count, outstanding: outstanding),
                     posReference: nil)
    }
```

- [ ] **Step 7: The control in cassa**

In `CheckoutView`, dentro la sezione `Incassa`:

```swift
                    DisclosureGroup("Buoni pasto") {
                        TextField("Valore del buono", text: $valoreBuono)
                            .multilineTextAlignment(.trailing)
                        Stepper("\(numeroBuoni) buoni", value: $numeroBuoni, in: 1...20)
                        if let valore = Money(euroText: valoreBuono) {
                            let quota = voucherAmount(value: valore, count: numeroBuoni,
                                                      outstanding: model.outstanding)
                            Button("Incassa € \(quota.formatted())") {
                                Task { await model.takeVoucher(value: valore, count: numeroBuoni) }
                            }
                            .disabled(quota <= .zero)
                            if valore.cents * numeroBuoni > model.outstanding.cents {
                                Text("Il valore in più non si restituisce.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
```

con `@State private var valoreBuono = ""` e `@State private var numeroBuoni = 1`.

- [ ] **Step 8: Run everything**

Run: `cd Packages/EMCheckout && swift test && cd ../EMEpsonEPOS && swift test && cd ../EMCore && swift test`
Expected: PASS. I test Epson che asseriscono `paymentType="0"` e `paymentType="2"` continuano a valere.

- [ ] **Step 9: Commit**

```bash
git add supabase/migrations/00022_buoni_pasto.sql scripts/check_payments_db.sh Packages/EMCore Packages/EMHardwareKit Packages/EMEpsonEPOS Packages/EMCheckout
git commit -m "feat(cassa): i buoni pasto, senza resto e con un metodo tutto loro"
```

---

## Parte F — Menù composti

Il titolare ha chiesto che l'applicativo li supporti tutti: menù di lavoro a prezzo unico, formule, poke e piadine da comporre. Un solo meccanismo li copre entrambi — gruppi di scelta con cardinalità `min`/`max` — e sta **sopra** le varianti, non dentro: le opzioni puntano a piatti veri, così il routing per reparto e lo scarico di magazzino per ricetta continuano a funzionare senza toccarli.

Queste tre task non dipendono dalle prime cinque parti e non le toccano.

### Task 12: Migrazione 00023 — la composizione

**Files:**
- Create: `supabase/migrations/00023_menu_composto.sql`
- Create: `scripts/check_combo_db.sh`
- Modify: `scripts/verify.sh`

**Interfaces:**
- Consumes: `menu_items`, `order_lines`, `submit_order` (00015), `snapshot_order_line` (00018), `prevent_order_line_snapshot_change` (00014), `kitchen_lines` (00006).
- Produces:
  - `combo_groups(id, menu_item_id, name, min_choices, max_choices, sort)`
  - `combo_options(id, group_id, menu_item_id, price_delta_cents)`
  - `order_lines.parent_line_id`, `order_lines.combo_delta_cents`
  - `combo_delta(p_menu_item_id uuid, p_choices jsonb) returns int`
  - `submit_order` accetta `choices` nelle righe
  - `kitchen_lines.parent_line_id`

- [ ] **Step 1: Write the failing harness**

```bash
# scripts/check_combo_db.sh
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00023_menu_composto: cardinalita', prezzo sul
# contenitore, righe figlie in cucina.
source "$(dirname "$0")/db_assert.sh"

# Un menu' di lavoro finto: contenitore a 12,00 €, un gruppo "Primo" con due
# opzioni (una con supplemento), obbligatorio e unico.
prepara_combo() {
  cat <<'SQL'
do $$
declare v_cat uuid; v_menu uuid; v_gruppo uuid;
begin
  select id into v_cat from menu_categories limit 1;
  insert into menu_items (category_id, name, price_cents, department)
    values (v_cat, 'Menu di lavoro', 1200, 'cucina') returning id into v_menu;
  insert into combo_groups (menu_item_id, name, min_choices, max_choices)
    values (v_menu, 'Primo', 1, 1) returning id into v_gruppo;
  insert into combo_options (group_id, menu_item_id, price_delta_cents)
    select v_gruppo, id, 0 from menu_items where name = 'Bruschetta';
  insert into combo_options (group_id, menu_item_id, price_delta_cents)
    select v_gruppo, id, 200 from menu_items where name = 'Margherita';
  perform set_config('em23.menu', v_menu::text, true);
  perform set_config('em23.gruppo', v_gruppo::text, true);
end $$;
SQL
}

# 1. CARDINALITA' -------------------------------------------------------------
assert_sql_fails_with 23514 "un gruppo che ammette meno del minimo non si crea" "
begin;
do \$\$
declare v_menu uuid;
begin
  select id into v_menu from menu_items limit 1;
  insert into combo_groups (menu_item_id, name, min_choices, max_choices)
    values (v_menu, 'Impossibile', 3, 1);
end \$\$;
rollback;"

assert_sql_fails_with 23514 "un menu' composto inviato senza scelte non entra in comanda" "
begin;
$(prepara_combo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  perform submit_order(gen_random_uuid(), (select id from tables where name = '1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em23.menu'), 'quantity', 1)));
end \$\$;
rollback;"

assert_sql_fails_with 23514 "una scelta mancante viene rifiutata" "
begin;
$(prepara_combo)
select combo_delta(current_setting('em23.menu')::uuid, '[]'::jsonb);
rollback;"

assert_sql_fails_with 23514 "due scelte dove ne e' ammessa una vengono rifiutate" "
begin;
$(prepara_combo)
select combo_delta(current_setting('em23.menu')::uuid, jsonb_build_array(
  jsonb_build_object('group_id', current_setting('em23.gruppo'),
                     'menu_item_id', (select id from menu_items where name = 'Bruschetta')),
  jsonb_build_object('group_id', current_setting('em23.gruppo'),
                     'menu_item_id', (select id from menu_items where name = 'Margherita'))));
rollback;"

assert_sql_fails_with 23514 "un'opzione che non appartiene al piatto viene rifiutata" "
begin;
$(prepara_combo)
select combo_delta(current_setting('em23.menu')::uuid, jsonb_build_array(
  jsonb_build_object('group_id', current_setting('em23.gruppo'),
                     'menu_item_id', (select id from menu_items where name = 'Tiramisu'))));
rollback;"

assert 200 "il supplemento dell'opzione entra nel delta" "
begin;
$(prepara_combo)
select combo_delta(current_setting('em23.menu')::uuid, jsonb_build_array(
  jsonb_build_object('group_id', current_setting('em23.gruppo'),
                     'menu_item_id', (select id from menu_items where name = 'Margherita'))));
rollback;"

# 2. PREZZO: TUTTO SUL CONTENITORE -------------------------------------------
assert 1400 "il prezzo del menu' e' contenitore piu' supplementi" "
begin;
$(prepara_combo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = '1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em23.menu'),
      'quantity', 1,
      'choices', jsonb_build_array(jsonb_build_object(
        'group_id', current_setting('em23.gruppo'),
        'menu_item_id', (select id from menu_items where name = 'Margherita'))))));
  perform set_config('em23.sub', v_sub::text, true);
end \$\$;
select unit_price_cents from order_lines
 where submission_id = current_setting('em23.sub')::uuid and parent_line_id is null;
rollback;"

assert 0 "la riga figlia non ha prezzo proprio" "
begin;
$(prepara_combo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = '2'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em23.menu'),
      'quantity', 1,
      'choices', jsonb_build_array(jsonb_build_object(
        'group_id', current_setting('em23.gruppo'),
        'menu_item_id', (select id from menu_items where name = 'Margherita'))))));
  perform set_config('em23.sub', v_sub::text, true);
end \$\$;
select unit_price_cents from order_lines
 where submission_id = current_setting('em23.sub')::uuid and parent_line_id is not null;
rollback;"

# 3. LA CUCINA VEDE COSA DEVE FARE -------------------------------------------
assert t "la riga figlia arriva in cucina col suo reparto e col padre" "
begin;
$(prepara_combo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = '3'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em23.menu'),
      'quantity', 1,
      'choices', jsonb_build_array(jsonb_build_object(
        'group_id', current_setting('em23.gruppo'),
        'menu_item_id', (select id from menu_items where name = 'Margherita'))))));
  perform set_config('em23.sub', v_sub::text, true);
end \$\$;
select exists (
  select 1 from kitchen_lines k
   where k.item_name = 'Margherita' and k.parent_line_id is not null
     and k.id in (select id from order_lines
                   where submission_id = current_setting('em23.sub')::uuid));
rollback;"

assert 2 "due menu' fanno due figlie, non una" "
begin;
$(prepara_combo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = '4'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em23.menu'),
      'quantity', 2,
      'choices', jsonb_build_array(jsonb_build_object(
        'group_id', current_setting('em23.gruppo'),
        'menu_item_id', (select id from menu_items where name = 'Margherita'))))));
  perform set_config('em23.sub', v_sub::text, true);
end \$\$;
select quantity from order_lines
 where submission_id = current_setting('em23.sub')::uuid and parent_line_id is not null;
rollback;"

# 4. UN PIATTO NORMALE RESTA NORMALE -----------------------------------------
assert 0 "un piatto senza gruppi non genera figlie e non cambia prezzo" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = '5'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Bruschetta'),
      'quantity', 1)));
  perform set_config('em23.sub', v_sub::text, true);
end \$\$;
select count(*) from order_lines
 where submission_id = current_setting('em23.sub')::uuid and parent_line_id is not null;
rollback;"

assert_sql_fails "un ingrediente esaurito blocca il menu' composto" "
begin;
$(prepara_combo)
do \$\$ begin
  perform set_sold_out(id, true) from menu_items where name = 'Margherita';
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  perform submit_order(gen_random_uuid(), (select id from tables where name = '1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em23.menu'),
      'quantity', 1,
      'choices', jsonb_build_array(jsonb_build_object(
        'group_id', current_setting('em23.gruppo'),
        'menu_item_id', (select id from menu_items where name = 'Margherita'))))));
end \$\$;
rollback;"

echo "COMBO DB OK"
```

```bash
chmod +x scripts/check_combo_db.sh
```

- [ ] **Step 2: Run the harness to verify it fails**

Run: `./scripts/check_combo_db.sh`
Expected: FAIL — `relation "combo_groups" does not exist`.

- [ ] **Step 3: Write the migration**

```sql
-- supabase/migrations/00023_menu_composto.sql
--
-- Il menu' composto: un piatto che e' un percorso guidato. Scegli la base, poi N
-- ingredienti, poi la salsa; oppure primo + secondo + caffe' a prezzo unico.
-- Un meccanismo solo, con la cardinalita' come dato: `min = max = 1` fa il menu'
-- fisso, `min = 1, max = 5` fa il poke. Il titolare ha chiesto che l'applicativo
-- li sappia fare tutti, e questa e' la forma che li fa tutti senza casi speciali.
--
-- Sta SOPRA le varianti, non dentro. Una variante e' una scelta piatta su un
-- piatto ("bene cotta"); qui le opzioni sono piatti veri, con il loro reparto e
-- la loro ricetta. E' questo che fa funzionare gratis due cose che altrimenti
-- andrebbero riscritte: la comanda va alla stampante del reparto giusto, e lo
-- scarico di magazzino per ricetta (Piano 6) scatta sugli ingredienti veri.
--
-- Il prezzo sta tutto sul contenitore: la riga figlia vale zero. Cosi' il conto
-- ha una riga per menu' con un prezzo solo, che e' come lo legge il cliente, e
-- la cucina ha una riga per cosa deve cucinare, che e' come lo legge il cuoco.

create table combo_groups (
  id uuid primary key default gen_random_uuid(),
  menu_item_id uuid not null references menu_items (id) on delete cascade,
  name text not null,
  min_choices int not null default 1 check (min_choices >= 0),
  max_choices int not null default 1,
  sort int not null default 0,
  constraint combo_groups_cardinalita
    check (max_choices >= min_choices and max_choices > 0)
);
create index combo_groups_by_item on combo_groups (menu_item_id, sort);

create table combo_options (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references combo_groups (id) on delete cascade,
  menu_item_id uuid not null references menu_items (id),
  price_delta_cents int not null default 0,
  unique (group_id, menu_item_id)
);

alter table combo_groups enable row level security;
alter table combo_options enable row level security;
grant select on combo_groups, combo_options to authenticated;
grant insert, update, delete on combo_groups, combo_options to authenticated;
revoke truncate, trigger, references on combo_groups, combo_options
  from anon, authenticated;
create policy read_combo_groups on combo_groups for select to authenticated using (true);
create policy read_combo_options on combo_options for select to authenticated using (true);
create policy admin_write_combo_groups on combo_groups for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy admin_write_combo_options on combo_options for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- La riga figlia punta al contenitore. `on delete cascade`: togliere il menu'
-- dalla comanda toglie quello che ci stava dentro, che e' l'unico comportamento
-- che non lascia orfani in cucina.
alter table order_lines add column parent_line_id uuid
  references order_lines (id) on delete cascade;
create index order_lines_by_parent on order_lines (parent_line_id)
  where parent_line_id is not null;

-- Il supplemento delle scelte, congelato sulla riga come tutto il resto.
alter table order_lines add column combo_delta_cents int not null default 0;

-- Valida le scelte di un menu' composto e ne restituisce il supplemento.
--
-- Solleva se: una scelta non appartiene a un gruppo di quel piatto, o se un
-- gruppo non ha il numero di scelte che pretende. Un menu' di lavoro senza
-- primo non e' un menu' di lavoro scontato: e' un errore di battitura.
create or replace function combo_delta(p_menu_item_id uuid, p_choices jsonb)
returns int language plpgsql stable
set search_path = public, pg_temp as $$
declare
  v_group record;
  v_choice jsonb;
  v_count int;
  v_delta_riga int;
  v_delta bigint := 0;
begin
  if p_choices is null or jsonb_typeof(p_choices) <> 'array' then
    raise exception 'choices deve essere un array' using errcode = '23514';
  end if;

  for v_choice in select value from jsonb_array_elements(p_choices) loop
    if jsonb_typeof(v_choice) <> 'object'
       or (select array_agg(key order by key) from jsonb_object_keys(v_choice) key)
          is distinct from array['group_id', 'menu_item_id'] then
      raise exception 'scelta malformata' using errcode = '23514';
    end if;
    select o.price_delta_cents into v_delta_riga
      from combo_options o
      join combo_groups g on g.id = o.group_id
     where g.menu_item_id = p_menu_item_id
       and g.id = (v_choice->>'group_id')::uuid
       and o.menu_item_id = (v_choice->>'menu_item_id')::uuid;
    if not found then
      raise exception 'opzione non prevista per questo piatto' using errcode = '23514';
    end if;
    v_delta := v_delta + v_delta_riga;
  end loop;

  for v_group in select * from combo_groups where menu_item_id = p_menu_item_id loop
    select count(*) into v_count
      from jsonb_array_elements(p_choices) c
     where (c.value->>'group_id')::uuid = v_group.id;
    if v_count < v_group.min_choices or v_count > v_group.max_choices then
      raise exception 'il gruppo % vuole da % a % scelte, ne ha %',
        v_group.name, v_group.min_choices, v_group.max_choices, v_count
        using errcode = '23514';
    end if;
  end loop;

  if v_delta < -2147483648 or v_delta > 2147483647 then
    raise exception 'supplemento fuori intervallo' using errcode = '22003';
  end if;
  return v_delta::int;
end;
$$;
revoke execute on function combo_delta(uuid, jsonb) from public, anon;
grant execute on function combo_delta(uuid, jsonb) to authenticated, service_role;

-- snapshot_order_line: la riga figlia non ha prezzo proprio, e il contenitore
-- somma il supplemento delle scelte. Corpo di 00018 con le due righe cambiate.
create or replace function snapshot_order_line()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
declare
  menu_row menu_items%rowtype;
  selected jsonb;
  matched_delta int;
  delta_total bigint := 0;
  final_price bigint;
  v_price_list uuid;
begin
  select price_list_id into v_price_list from orders
   where id = new.order_id and status = 'aperto' for share;
  if not found then raise exception 'la comanda non e aperta' using errcode = '23514'; end if;
  select * into menu_row from menu_items where id = new.menu_item_id;
  if not found then raise exception 'piatto inesistente' using errcode = '23503'; end if;
  if is_sold_out(menu_row) then raise exception 'piatto esaurito' using errcode = '23514'; end if;
  if jsonb_typeof(new.variants) <> 'array' then
    raise exception 'variants deve essere un array' using errcode = '23514'; end if;
  if exists (select 1 from jsonb_array_elements(new.variants) value
             group by value having count(*) > 1) then
    raise exception 'variante duplicata' using errcode = '23514'; end if;
  for selected in select value from jsonb_array_elements(new.variants) loop
    if jsonb_typeof(selected) <> 'object' then
      raise exception 'variante malformata' using errcode = '23514'; end if;
    if (select array_agg(key order by key) from jsonb_object_keys(selected) key)
        is distinct from array['name', 'price_delta_cents'] then
      raise exception 'chiavi variante non valide' using errcode = '23514'; end if;
    if jsonb_typeof(selected->'price_delta_cents') <> 'number'
       or coalesce(selected->>'name', '') = '' then
      raise exception 'variante malformata' using errcode = '23514'; end if;
    select (allowed->>'price_delta_cents')::int into matched_delta
      from jsonb_array_elements(menu_row.variants) allowed
      where allowed->>'name' = selected->>'name'
        and (allowed->>'price_delta_cents')::int = (selected->>'price_delta_cents')::int
      limit 1;
    if not found then raise exception 'variante non presente nel menu' using errcode = '23514'; end if;
    delta_total := delta_total + matched_delta;
  end loop;
  final_price := effective_price(menu_row, v_price_list)::bigint + delta_total
                 + new.combo_delta_cents;
  if final_price < 0 or final_price > 2147483647 then
    raise exception 'prezzo finale fuori intervallo' using errcode = '22003'; end if;
  new.item_name := coalesce(new.name_override, menu_row.name);
  -- La riga figlia di un menu' composto non ha prezzo proprio: il prezzo sta
  -- tutto sul contenitore. Senza questa riga il conto conterebbe due volte.
  if new.parent_line_id is not null then
    new.unit_price_cents := 0;
  else
    new.unit_price_cents := coalesce(new.price_override_cents, final_price::int);
  end if;
  new.department := menu_row.department;
  new.vat_rate := menu_row.vat_rate;
  return new;
end;
$$;

-- Il guardiano dell'immutabilita' copre anche la composizione: una riga inviata
-- non cambia ne' padre ne' supplemento. Corpo di 00014 con due confronti in piu'.
create or replace function prevent_order_line_snapshot_change()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
begin
  if old.item_name is distinct from new.item_name
     or old.unit_price_cents is distinct from new.unit_price_cents
     or old.department is distinct from new.department
     or old.vat_rate is distinct from new.vat_rate
     or old.name_override is distinct from new.name_override
     or old.price_override_cents is distinct from new.price_override_cents
     or old.parent_line_id is distinct from new.parent_line_id
     or old.combo_delta_cents is distinct from new.combo_delta_cents then
    raise exception 'i campi snapshot non sono modificabili' using errcode = '23514';
  end if;
  return new;
end;
$$;

-- kitchen_lines: la cucina deve vedere di chi e' figlia una riga, per mostrarla
-- rientrata sotto il suo menu' invece che sciolta in mezzo alle altre.
-- `create or replace view` ammette colonne aggiunte in coda: il resto del corpo
-- e' quello di 00006.
create or replace view kitchen_lines with (security_invoker = true) as
select l.id,
       l.order_id,
       l.item_name,
       l.quantity,
       l.variants,
       l.note,
       l.department,
       l.course,
       l.status,
       l.created_at,
       o.channel,
       o.opened_at as order_opened_at,
       t.name      as table_name,
       l.parent_line_id
from order_lines l
join orders o on o.id = l.order_id
left join tables t on t.id = o.table_id
where o.status = 'aperto'
  and l.status <> 'servita';
grant select on kitchen_lines to authenticated;

-- submit_order: accetta `choices` e genera le righe figlie.
-- Corpo di 00015 con: `choices` nella whitelist e nella validazione di forma, il
-- calcolo del supplemento, e l'inserimento delle figlie dopo il contenitore.
create or replace function submit_order(
  p_submission_id uuid,
  p_table_id uuid,
  p_covers int,
  p_waiter_id uuid,
  p_lines jsonb
)
returns setof order_lines
language plpgsql
security definer
set search_path = public, pg_temp as $$
declare
  result_order_id uuid;
  input_line jsonb;
  v_choice jsonb;
  v_delta int;
  v_parent uuid;
begin
  if station_role() not in ('sala', 'cassa', 'admin') then
    raise exception 'ruolo non autorizzato ad inviare comande' using errcode = '42501';
  end if;
  if p_submission_id is null or p_table_id is null then
    raise exception 'submission e tavolo sono obbligatori' using errcode = '23502';
  end if;
  if p_covers <= 0 then
    raise exception 'coperti non validi' using errcode = '23514';
  end if;
  if p_lines is null
     or jsonb_typeof(p_lines) <> 'array'
     or jsonb_array_length(p_lines) = 0 then
    raise exception 'la submission deve contenere righe' using errcode = '23514';
  end if;

  -- Serializza due retry contemporanei prima di qualsiasi effetto collaterale.
  perform pg_advisory_xact_lock(hashtextextended(p_submission_id::text, 0));

  select order_id into result_order_id
    from order_submissions
    where id = p_submission_id;
  if found then
    -- Stessa submission su un altro tavolo: non è un retry, è un errore del
    -- client. Rispondere "ok" con le righe del primo tavolo farebbe credere
    -- alla sala di aver ordinato dove non ha ordinato.
    if not exists (
      select 1 from orders
      where id = result_order_id and table_id = p_table_id
    ) then
      raise exception 'submission gia usata per un altro tavolo'
        using errcode = '23514';
    end if;
    return query
      select line.*
      from order_lines line
      where line.submission_id = p_submission_id
      order by line.course, line.created_at, line.id;
    return;
  end if;

  for input_line in select value from jsonb_array_elements(p_lines) loop
    if jsonb_typeof(input_line) <> 'object'
       or not (input_line ? 'menu_item_id')
       or not (input_line ? 'quantity') then
      raise exception 'riga submission malformata' using errcode = '23514';
    end if;
    if exists (
      select 1 from jsonb_object_keys(input_line) key
      where key not in ('menu_item_id', 'quantity', 'variants', 'note', 'course',
                        'name_override', 'price_override_cents', 'choices')
    ) then
      raise exception 'campi riga submission non validi' using errcode = '23514';
    end if;
    if jsonb_typeof(input_line->'menu_item_id') <> 'string'
       or jsonb_typeof(input_line->'quantity') <> 'number'
       or (input_line->>'quantity') !~ '^-?[0-9]+$'
       or (input_line ? 'variants'
           and jsonb_typeof(input_line->'variants') <> 'array')
       or (input_line ? 'choices'
           and jsonb_typeof(input_line->'choices') <> 'array')
       or (input_line ? 'course'
           and (jsonb_typeof(input_line->'course') <> 'number'
                or (input_line->>'course') !~ '^-?[0-9]+$'))
       or (input_line ? 'note'
           and jsonb_typeof(input_line->'note') not in ('string', 'null'))
       or (input_line ? 'name_override'
           and jsonb_typeof(input_line->'name_override') not in ('string', 'null'))
       or (input_line ? 'price_override_cents'
           and (jsonb_typeof(input_line->'price_override_cents')
                  not in ('number', 'null')
                or (jsonb_typeof(input_line->'price_override_cents') = 'number'
                    and (input_line->>'price_override_cents') !~ '^-?[0-9]+$'))) then
      raise exception 'riga submission malformata' using errcode = '23514';
    end if;
  end loop;

  -- Il prezzo libero e' un permesso della persona, ed e' qui che si guarda
  -- perche' l'iPad non e' il posto dove tenere una regola sul denaro. Protegge
  -- l'errore onesto: il cameriere che sfiora il campo prezzo si sente dire di
  -- no. NON la manomissione — chi ha inviato lo dichiara il client. Chiudere il
  -- buco vuol dire un'identita' firmata dal server, lavoro a se'.
  -- `and active`: chi non lavora piu' qui non autorizza piu' niente.
  if exists (
       select 1 from jsonb_array_elements(p_lines) l
       where jsonb_typeof(l.value->'price_override_cents') = 'number'
     ) and not exists (
       select 1 from staff
       where id = p_waiter_id and active and 'prezzo_libero' = any(permissions)
     ) then
    raise exception 'permesso mancante per il prezzo libero' using errcode = '42501';
  end if;

  result_order_id := open_order(p_table_id, p_covers, p_waiter_id);
  insert into order_submissions (id, order_id)
    values (p_submission_id, result_order_id);

  for input_line in select value from jsonb_array_elements(p_lines) loop
    -- La validazione delle scelte gira SEMPRE, anche a `choices` assente: e'
    -- cosi' che un menu' composto inviato senza scelte viene rifiutato invece di
    -- entrare in comanda mezzo vuoto.
    v_delta := combo_delta((input_line->>'menu_item_id')::uuid,
                           coalesce(input_line->'choices', '[]'::jsonb));

    insert into order_lines (
      submission_id, order_id, menu_item_id, quantity, variants, note, course,
      name_override, price_override_cents, combo_delta_cents
    ) values (
      p_submission_id,
      result_order_id,
      (input_line->>'menu_item_id')::uuid,
      (input_line->>'quantity')::int,
      coalesce(input_line->'variants', '[]'::jsonb),
      input_line->>'note',
      coalesce((input_line->>'course')::int, 1),
      input_line->>'name_override',
      (input_line->>'price_override_cents')::int,
      v_delta
    ) returning id into v_parent;

    -- Le figlie: stesso invio, stessa portata, stessa quantita' del contenitore
    -- (due menu' di lavoro sono due primi), prezzo zero. Servono alla cucina e
    -- al magazzino, non al conto.
    for v_choice in select value
                      from jsonb_array_elements(coalesce(input_line->'choices', '[]'::jsonb)) loop
      insert into order_lines (
        submission_id, order_id, menu_item_id, quantity, course, parent_line_id
      ) values (
        p_submission_id,
        result_order_id,
        (v_choice->>'menu_item_id')::uuid,
        (input_line->>'quantity')::int,
        coalesce((input_line->>'course')::int, 1),
        v_parent
      );
    end loop;
  end loop;

  return query
    select line.*
    from order_lines line
    where line.submission_id = p_submission_id
    order by line.course, line.created_at, line.id;
end;
$$;
revoke execute on function submit_order(uuid, uuid, int, uuid, jsonb)
  from public, anon;
grant execute on function submit_order(uuid, uuid, int, uuid, jsonb)
  to authenticated;
```

- [ ] **Step 4: Run the harness to verify it passes**

Run: `supabase db reset && ./scripts/check_combo_db.sh`
Expected: `COMBO DB OK`.

Run: `./scripts/check_orders_db.sh && ./scripts/check_kitchen_db.sh && ./scripts/check_menu_editor_db.sh && ./scripts/check_listini_db.sh && ./scripts/check_inventory_db.sh`
Expected: OK. `submit_order` e `snapshot_order_line` sono riscritte: sono gli harness che le esercitano.

- [ ] **Step 5: Hook the harness**

In `scripts/verify.sh`, dopo il blocco dei sospesi:

```bash
  echo "== Combo DB harness =="
  ./scripts/check_combo_db.sh
```

- [ ] **Step 6: Commit**

```bash
git add supabase/migrations/00023_menu_composto.sql scripts/check_combo_db.sh scripts/verify.sh
git commit -m "feat(db): il menu' composto, con la cardinalita' come dato"
```

---

### Task 13: Comporre in sala, vedere le figlie in cucina

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/ComboModels.swift`
- Modify: `Packages/EMCore/Sources/EMCore/MenuRepository.swift` (in coda)
- Modify: `Packages/EMCore/Sources/EMCore/OrderModels.swift` (`NewOrderLine.choices`, `OrderLine.parentLineId`, `KitchenLine.parentLineId`)
- Modify: `Packages/EMOrderTaking/Sources/EMOrderTaking/OrderDraft.swift`
- Modify: `Packages/EMOrderTaking/Sources/EMOrderTaking/OrderTakingView.swift` (`DishConfigurationView`)
- Create: `Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/KitchenNesting.swift`
- Modify: `Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/KitchenViews.swift` (`KitchenLineRow`)
- Test: `Packages/EMKitchenDisplay/Tests/EMKitchenDisplayTests/NestingTests.swift` (create), `Packages/EMOrderTaking/Tests/EMOrderTakingTests/ComboDraftTests.swift` (create)

**Interfaces:**
- Consumes: `combo_groups`, `combo_options`, `submit_order` con `choices` (Task 12).
- Produces:
  - `ComboGroup { id, menuItemId, name, minChoices, maxChoices, sort }`, `ComboOption { id, groupId, menuItemId, priceDeltaCents }`, `ComboChoice { groupId, menuItemId }`
  - `MenuRepository.comboGroups() -> [ComboGroup]`, `.comboOptions() -> [ComboOption]`
  - `NewOrderLine.choices: [ComboChoice]`
  - `OrderLine.parentLineId: UUID?`, `KitchenLine.parentLineId: UUID?`
  - `OrderDraft.add(_:quantity:variants:note:course:choices:)`
  - `nestChildren(_ lines: [KitchenLine]) -> [KitchenLine]`

- [ ] **Step 1: Write the failing tests**

```swift
// Packages/EMKitchenDisplay/Tests/EMKitchenDisplayTests/NestingTests.swift
import Foundation
import Testing
import EMCore
@testable import EMKitchenDisplay

@Suite("Righe composte in cucina")
struct NestingTests {
    private func linea(_ name: String, id: UUID = UUID(), parent: UUID? = nil,
                       age: TimeInterval = 0) -> KitchenLine {
        KitchenLine(id: id, orderId: UUID(), itemName: name, quantity: 1,
                    variants: [], note: nil, department: "cucina", course: 1,
                    status: .inviata, createdAt: Date(timeIntervalSinceNow: -age),
                    channel: .sala, orderOpenedAt: Date(), tableName: "12",
                    parentLineId: parent)
    }

    @Test("Le figlie stanno subito sotto il loro contenitore")
    func childrenFollowTheirParent() {
        let menu = UUID()
        let lines = [
            linea("Coca cola"),                       // riga sciolta, arrivata prima
            linea("Menu di lavoro", id: menu),
            linea("Margherita", parent: menu),
        ]
        // Anche se la Coca è in mezzo nell'ordine di arrivo, la figlia non si
        // stacca dal padre: un cuoco che legge "Margherita" senza sapere che è
        // dentro un menù prepara la cosa sbagliata.
        #expect(nestChildren(lines).map(\.itemName)
                == ["Coca cola", "Menu di lavoro", "Margherita"])
    }

    @Test("Due menù non si mescolano fra loro")
    func twoCombosStaySeparate() {
        let a = UUID(), b = UUID()
        let lines = [
            linea("Menu A", id: a),
            linea("Menu B", id: b),
            linea("Primo di B", parent: b),
            linea("Primo di A", parent: a),
        ]
        #expect(nestChildren(lines).map(\.itemName)
                == ["Menu A", "Primo di A", "Menu B", "Primo di B"])
    }

    @Test("Una figlia orfana non sparisce dalla board")
    func orphansAreStillShown() {
        // Non dovrebbe capitare (la cascata sul database lo impedisce), ma una
        // riga che sparisce dalla cucina è un piatto che non esce: se capita,
        // meglio vederla in fondo che non vederla.
        let orfana = linea("Contorno", parent: UUID())
        #expect(nestChildren([orfana]).count == 1)
    }

    @Test("Senza menù composti l'ordine resta quello di prima")
    func plainListIsUntouched() {
        let lines = [linea("Margherita"), linea("Diavola")]
        #expect(nestChildren(lines).map(\.itemName) == ["Margherita", "Diavola"])
    }
}
```

```swift
// Packages/EMOrderTaking/Tests/EMOrderTakingTests/ComboDraftTests.swift
import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import EMOrderTaking

@Suite("Menù composto in bozza")
@MainActor
struct ComboDraftTests {
    private func menu(_ cents: Int) -> MenuItem {
        MenuItem(id: UUID(), categoryId: UUID(), name: "Menu di lavoro",
                 priceCents: cents, vatRate: 10, department: "cucina",
                 variants: [], allergens: [], soldOut: false, sort: 0)
    }

    @Test("Il prezzo in bozza è contenitore più supplementi")
    func priceIncludesDeltas() {
        let draft = OrderDraft()
        let piatto = menu(1200)
        let gruppo = UUID(), scelta = UUID()
        #expect(draft.add(piatto, quantity: 1,
                          choices: [ComboChoice(groupId: gruppo, menuItemId: scelta)],
                          deltaCents: 200))
        #expect(draft.total == Money(cents: 1400))
    }

    @Test("Due menù composti diversi non si fondono in una riga sola")
    func differentChoicesDoNotMerge() {
        let draft = OrderDraft()
        let piatto = menu(1200)
        let gruppo = UUID()
        _ = draft.add(piatto, choices: [ComboChoice(groupId: gruppo, menuItemId: UUID())])
        _ = draft.add(piatto, choices: [ComboChoice(groupId: gruppo, menuItemId: UUID())])
        // Fonderli darebbe alla cucina un menù con due primi e all'altro nessuno.
        #expect(draft.items.count == 2)
    }

    @Test("Le scelte arrivano al server dentro la riga")
    func choicesTravelToTheServer() {
        let draft = OrderDraft()
        let scelta = ComboChoice(groupId: UUID(), menuItemId: UUID())
        _ = draft.add(menu(1200), choices: [scelta])
        let batch = draft.startSubmission(for: UUID())
        #expect(batch?.newLines.first?.choices == [scelta])
    }
}
```

> `startSubmission(for:)` è il metodo che `OrderDraft` già usa per aprire un invio: se nel codice ha un altro nome, usa quello — la sostanza del test è che `choices` finisca in `NewOrderLine`.

- [ ] **Step 2: Run them to verify they fail**

Run: `cd Packages/EMKitchenDisplay && swift test --filter "Righe composte" ; cd ../EMOrderTaking && swift test --filter "Menù composto"`
Expected: FAIL in compilazione — `cannot find 'nestChildren'`, `extra argument 'choices'`.

- [ ] **Step 3: Add the models**

```swift
// Packages/EMCore/Sources/EMCore/ComboModels.swift
import Foundation

/// Un gruppo di scelta dentro un menù composto ("Base", "Primo", "Salsa").
///
/// La cardinalità è un dato, non una categoria di prodotto: `min = max = 1` fa
/// il menù fisso (un primo, obbligatorio), `min = 1, max = 5` fa il poke. È
/// questo che permette allo stesso meccanismo di coprire ogni tipo di locale.
public struct ComboGroup: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    /// Il piatto "contenitore" a cui il gruppo appartiene.
    public let menuItemId: UUID
    public let name: String
    /// Quante scelte servono come minimo (0 = gruppo facoltativo).
    public let minChoices: Int
    /// Quante se ne possono fare al massimo.
    public let maxChoices: Int
    public let sort: Int

    public init(id: UUID, menuItemId: UUID, name: String,
                minChoices: Int = 1, maxChoices: Int = 1, sort: Int = 0) {
        self.id = id
        self.menuItemId = menuItemId
        self.name = name
        self.minChoices = minChoices
        self.maxChoices = maxChoices
        self.sort = sort
    }

    enum CodingKeys: String, CodingKey {
        case id, name, sort
        case menuItemId = "menu_item_id"
        case minChoices = "min_choices"
        case maxChoices = "max_choices"
    }
}

/// Un'opzione dentro un gruppo: un piatto vero, con l'eventuale supplemento.
///
/// Punta a un `MenuItem` e non a una stringa proprio perché così il reparto di
/// produzione e la ricetta di magazzino continuano a valere senza duplicati.
public struct ComboOption: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    public let groupId: UUID
    /// Il piatto scelto come opzione.
    public let menuItemId: UUID
    /// Il supplemento in centesimi (0 per le opzioni comprese nel prezzo).
    public let priceDeltaCents: Int

    public init(id: UUID, groupId: UUID, menuItemId: UUID, priceDeltaCents: Int = 0) {
        self.id = id
        self.groupId = groupId
        self.menuItemId = menuItemId
        self.priceDeltaCents = priceDeltaCents
    }

    enum CodingKeys: String, CodingKey {
        case id
        case groupId = "group_id"
        case menuItemId = "menu_item_id"
        case priceDeltaCents = "price_delta_cents"
    }
}

/// Una scelta fatta su un menù composto, come viaggia verso il server.
public struct ComboChoice: Codable, Sendable, Equatable, Hashable {
    public let groupId: UUID
    public let menuItemId: UUID

    public init(groupId: UUID, menuItemId: UUID) {
        self.groupId = groupId
        self.menuItemId = menuItemId
    }

    enum CodingKeys: String, CodingKey {
        case groupId = "group_id"
        case menuItemId = "menu_item_id"
    }
}
```

In `MenuRepository`, in coda:

```swift
    /// I gruppi di scelta di tutti i menù composti. Sono una manciata di righe:
    /// si leggono in blocco e si filtrano per piatto a schermo, invece di una
    /// query per ogni tap.
    public func comboGroups() async throws -> [ComboGroup] {
        try await client.from("combo_groups").select().order("sort").execute().value
    }

    /// Le opzioni di tutti i gruppi.
    public func comboOptions() async throws -> [ComboOption] {
        try await client.from("combo_options").select().execute().value
    }
```

In `OrderModels.swift`: `NewOrderLine` guadagna `public let choices: [ComboChoice]` (default `[]` nell'inizializzatore, `case choices` fra le CodingKeys — e attenzione: le `CodingKeys` sintetizzate qui sono scritte a mano, quindi `choices` va aggiunta all'elenco); `OrderLine` e `KitchenLine` guadagnano `public let parentLineId: UUID?` con `case parentLineId = "parent_line_id"`, il parametro in coda all'inizializzatore con default `nil`, e nel decoder di `KitchenLine` (che è sintetizzato) niente da fare — mentre per `OrderLine`, anch'esso sintetizzato, la colonna esiste sempre dopo la migrazione ed è nullable, quindi il decoder sintetizzato basta.

Nella `KitchenLine.preview(...)` aggiungi `parent: UUID? = nil` e passalo.

- [ ] **Step 4: Nesting in the kitchen**

```swift
// Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/KitchenNesting.swift
import Foundation
import EMCore

/// Rimette le righe di un menù composto sotto il loro contenitore.
///
/// La board arriva ordinata per istante di invio: le figlie di un menù possono
/// finire sparse fra altre righe, e un cuoco che legge «Margherita» senza sapere
/// che sta dentro un menù di lavoro prepara la cosa sbagliata.
///
/// Le figlie orfane (contenitore non presente in questo reparto, o già servito)
/// restano in fondo invece di sparire: una riga che sparisce dalla cucina è un
/// piatto che non esce.
/// - Parameter lines: Le righe come arrivano dal read model.
/// - Returns: Le stesse righe, con ogni figlia subito dopo il suo contenitore.
public func nestChildren(_ lines: [KitchenLine]) -> [KitchenLine] {
    let figlie = Dictionary(grouping: lines.filter { $0.parentLineId != nil }) {
        $0.parentLineId!
    }
    guard !figlie.isEmpty else { return lines }

    let presenti = Set(lines.map(\.id))
    var risultato: [KitchenLine] = []
    for riga in lines where riga.parentLineId == nil {
        risultato.append(riga)
        risultato.append(contentsOf: figlie[riga.id] ?? [])
    }
    // Le orfane: figlie il cui contenitore non è in questa lista.
    risultato.append(contentsOf: lines.filter {
        guard let padre = $0.parentLineId else { return false }
        return !presenti.contains(padre)
    })
    return risultato
}
```

In `KitchenViews.swift`, dove `KitchenTicketColumn` fa `ForEach(ticket.lines)`, avvolgi: `ForEach(nestChildren(ticket.lines))`. E in `KitchenLineRow`, il rientro:

```swift
        .padding(.leading, line.parentLineId == nil ? 0 : 20)
```

più, se la riga ha un padre, il nome in `.secondary` e senza il tap di avanzamento (la figlia avanza col contenitore: il cuoco tocca il menù, non i suoi pezzi).

- [ ] **Step 5: Composition in presa comanda**

In `OrderDraft.DraftLine` aggiungi `public let choices: [ComboChoice]`, e in `add(...)`:

```swift
    /// - Parameters:
    ///   - choices: Le scelte fatte su un menù composto; vuoto per un piatto normale.
    ///   - deltaCents: Il supplemento delle scelte, già sommato dal chiamante che
    ///     conosce le opzioni. Il server lo ricalcola e rifiuta se non torna: qui
    ///     serve solo perché il totale a schermo sia quello vero.
    @discardableResult
    public func add(_ item: MenuItem, quantity: Int = 1,
                    variants: [MenuItem.Variant] = [], note: String? = nil,
                    course: Int = 1, choices: [ComboChoice] = [],
                    deltaCents: Int = 0) -> Bool {
```

Nel corpo: dopo il calcolo di `finalPrice` con le varianti, somma `deltaCents` con lo stesso `addingReportingOverflow`; e nella fusione delle righe identiche, due righe si fondono solo se hanno **anche** le stesse `choices` (altrimenti un menù con il primo A e uno con il primo B diventerebbero un menù con due primi e uno senza).

In `SubmissionBatch.newLines`, passa `choices: $0.choices` a `NewOrderLine`.

In `DishConfigurationView`, una sezione nuova prima di «Portata»:

```swift
                if !gruppi.isEmpty {
                    ForEach(gruppi) { gruppo in
                        Section(gruppo.name) {
                            ForEach(opzioni(di: gruppo)) { opzione in
                                Button {
                                    tocca(opzione, in: gruppo)
                                } label: {
                                    HStack {
                                        Text(nome(opzione))
                                        Spacer()
                                        if opzione.priceDeltaCents != 0 {
                                            Text(Self.formattedVariantDelta(opzione.priceDeltaCents))
                                                .foregroundStyle(.secondary)
                                        }
                                        if scelte.contains(ComboChoice(groupId: gruppo.id,
                                                                       menuItemId: opzione.menuItemId)) {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        } footer: {
                            Text(regola(gruppo))
                        }
                    }
                }
```

dove `tocca(_:in:)` aggiunge o toglie la scelta rispettando `maxChoices` (raggiunto il massimo, la scelta nuova sostituisce la più vecchia di quel gruppo — è quello che ci si aspetta da un menù a scelta singola), e `regola(_:)` scrive la cardinalità in italiano («Scegli 1», «Scegli da 2 a 5»). Il bottone di conferma resta disabilitato finché ogni gruppo non ha almeno `minChoices` scelte: il server rifiuterebbe comunque, ma farlo scoprire dopo l'invio è un giro inutile in mezzo al servizio.

- [ ] **Step 6: Run the tests**

Run: `cd Packages/EMCore && swift test && cd ../EMKitchenDisplay && swift test && cd ../EMOrderTaking && swift test`
Expected: PASS.

- [ ] **Step 7: Commit**

```bash
git add Packages/EMCore Packages/EMKitchenDisplay Packages/EMOrderTaking
git commit -m "feat(comande): si compone un menu', e la cucina vede cosa c'e' dentro"
```

---

### Task 14: L'editor dei menù composti in admin

Come per i listini: un menù composto che si configura solo in SQL non esiste.

**Files:**
- Create: `App/Sections/ComboEditorView.swift`
- Modify: `App/Sections/MenuEditorView.swift` (una voce che apre la composizione del piatto)
- Modify: `Packages/EMCore/Sources/EMCore/MenuRepository.swift` (scritture combo)
- Test: `AppTests/ComboEditorViewTests.swift` (create)

**Interfaces:**
- Consumes: `ComboGroup`, `ComboOption`, `MenuRepository.comboGroups()/.comboOptions()`.
- Produces:
  - `MenuRepository.saveComboGroup(_:) -> ComboGroup`, `.deleteComboGroup(id:)`, `.saveComboOption(_:)`, `.deleteComboOption(id:)`
  - `ComboEditorView.validate(_:) -> ComboEditorView.Problema?`

- [ ] **Step 1: Write the failing test**

```swift
// AppTests/ComboEditorViewTests.swift
import Testing
import Foundation
import EMCore
@testable import EasyManager

@Suite("Editor menù composti")
struct ComboEditorViewTests {
    private func gruppo(name: String = "Primo", min: Int = 1, max: Int = 1) -> ComboGroup {
        ComboGroup(id: UUID(), menuItemId: UUID(), name: name,
                   minChoices: min, maxChoices: max)
    }

    @Test("Un gruppo senza nome non si salva")
    func rejectsEmptyName() {
        #expect(ComboEditorView.validate(gruppo(name: " ")) == .nomeMancante)
    }

    @Test("Un massimo sotto il minimo non si salva: non sarebbe scegliibile")
    func rejectsImpossibleCardinality() {
        #expect(ComboEditorView.validate(gruppo(min: 3, max: 1)) == .cardinalitaImpossibile)
    }

    @Test("Un massimo di zero non si salva")
    func rejectsZeroMax() {
        #expect(ComboEditorView.validate(gruppo(min: 0, max: 0)) == .cardinalitaImpossibile)
    }

    @Test("Il menù fisso (una scelta obbligatoria) è valido")
    func acceptsFixedMenu() {
        #expect(ComboEditorView.validate(gruppo(min: 1, max: 1)) == nil)
    }

    @Test("Il poke (da uno a cinque ingredienti) è valido")
    func acceptsPoke() {
        #expect(ComboEditorView.validate(gruppo(name: "Ingredienti", min: 1, max: 5)) == nil)
    }

    @Test("Un gruppo facoltativo (minimo zero) è valido")
    func acceptsOptionalGroup() {
        #expect(ComboEditorView.validate(gruppo(name: "Extra", min: 0, max: 3)) == nil)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodegen generate && xcodebuild test -project EasyManager.xcodeproj -scheme EasyManager -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:EasyManagerTests/ComboEditorViewTests`
Expected: FAIL in compilazione — `cannot find 'ComboEditorView' in scope`.

- [ ] **Step 3: Add the repository writes**

In `MenuRepository`, in coda:

```swift
    /// Crea o aggiorna un gruppo di scelta. `id` lo genera il chiamante: un
    /// `upsert` copre creazione e modifica, come per le categorie.
    @discardableResult
    public func saveComboGroup(_ group: ComboGroup) async throws -> ComboGroup {
        try await client.from("combo_groups").upsert(group).select().single().execute().value
    }

    /// Elimina un gruppo e le sue opzioni (cascata sul database).
    public func deleteComboGroup(id: UUID) async throws {
        _ = try await client.from("combo_groups").delete().eq("id", value: id).execute()
    }

    /// Crea o aggiorna un'opzione dentro un gruppo.
    @discardableResult
    public func saveComboOption(_ option: ComboOption) async throws -> ComboOption {
        try await client.from("combo_options").upsert(option).select().single().execute().value
    }

    /// Toglie un'opzione da un gruppo.
    public func deleteComboOption(id: UUID) async throws {
        _ = try await client.from("combo_options").delete().eq("id", value: id).execute()
    }
```

- [ ] **Step 4: Write the view**

```swift
// App/Sections/ComboEditorView.swift
import SwiftUI
import EMCore
import EMHardwareKit

/// La composizione di un piatto: i gruppi di scelta e le loro opzioni.
///
/// Si apre dalla scheda del piatto (`MenuEditorView`), perché è una proprietà di
/// quel piatto e non un'entità che vive per conto suo. Un piatto senza gruppi è
/// un piatto normale: questa schermata non lo trasforma finché non si aggiunge
/// il primo gruppo.
///
/// La cardinalità è quello che rende lo stesso meccanismo capace di fare sia il
/// menù di lavoro (una scelta obbligatoria per gruppo) sia il poke (da uno a
/// cinque ingredienti da uno stesso gruppo).
struct ComboEditorView: View {
    /// Perché un gruppo non è salvabile.
    enum Problema: Equatable { case nomeMancante, cardinalitaImpossibile }

    /// Controlla un gruppo prima del salvataggio. Stesse regole del vincolo
    /// `combo_groups_cardinalita` sul database: qui per dirlo subito, là perché
    /// è il database a doverle garantire.
    nonisolated static func validate(_ group: ComboGroup) -> Problema? {
        if group.name.trimmingCharacters(in: .whitespaces).isEmpty { return .nomeMancante }
        if group.maxChoices < 1 || group.maxChoices < group.minChoices {
            return .cardinalitaImpossibile
        }
        return nil
    }

    let client: SupabaseClient
    let item: MenuItem
    let piatti: [MenuItem]

    @State private var gruppi: [ComboGroup] = []
    @State private var opzioni: [ComboOption] = []
    @State private var avviso: String?

    var body: some View {
        List {
            ForEach(gruppi) { gruppo in
                Section {
                    ForEach(opzioni.filter { $0.groupId == gruppo.id }) { opzione in
                        HStack {
                            Text(nome(opzione.menuItemId))
                            Spacer()
                            Text(opzione.priceDeltaCents == 0
                                 ? String(localized: "compreso")
                                 : "+ € \(Money(cents: opzione.priceDeltaCents).formatted())")
                                .foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .onDelete { indici in
                        let daTogliere = opzioni.filter { $0.groupId == gruppo.id }
                        Task { await elimina(opzioni: indici.map { daTogliere[$0].id }) }
                    }
                    Menu("Aggiungi opzione") {
                        ForEach(piatti.filter { $0.id != item.id }) { piatto in
                            Button(piatto.name) { Task { await aggiungi(piatto, a: gruppo) } }
                        }
                    }
                } header: {
                    Text(gruppo.name)
                } footer: {
                    Stepper("Minimo \(gruppo.minChoices)", value: binding(gruppo, \.minChoices),
                            in: 0...max(1, gruppo.maxChoices))
                    Stepper("Massimo \(gruppo.maxChoices)", value: binding(gruppo, \.maxChoices),
                            in: max(1, gruppo.minChoices)...10)
                }
            }
            Section {
                Button("Nuovo gruppo", systemImage: "plus") { Task { await nuovoGruppo() } }
            }
            if let avviso {
                Section { Text(avviso).foregroundStyle(.red) }
            }
        }
        .overlay {
            if gruppi.isEmpty {
                ContentUnavailableView("Piatto semplice", systemImage: "square.stack.3d.up.slash",
                    description: Text("Aggiungi un gruppo per farne un menù composto: un menù di lavoro, una piadina, un poke."))
            }
        }
        .navigationTitle(item.name)
        .task { await carica() }
    }

    private func nome(_ id: UUID) -> String {
        piatti.first { $0.id == id }?.name ?? String(localized: "piatto rimosso")
    }

    /// Un binding che salva a ogni scatto dello stepper. Il salvataggio è una
    /// riga sola e la schermata è di configurazione, non di servizio: aspettare
    /// un bottone «Salva» qui vorrebbe dire perdere le modifiche uscendo.
    private func binding(_ gruppo: ComboGroup,
                         _ campo: WritableKeyPath<ComboGroupDraft, Int>) -> Binding<Int> {
        Binding(
            get: { ComboGroupDraft(gruppo)[keyPath: campo] },
            set: { nuovo in
                var draft = ComboGroupDraft(gruppo)
                draft[keyPath: campo] = nuovo
                Task { await salva(draft.group) }
            })
    }

    private func carica() async {
        let menu = MenuRepository(client: client)
        gruppi = ((try? await menu.comboGroups()) ?? []).filter { $0.menuItemId == item.id }
        let idGruppi = Set(gruppi.map(\.id))
        opzioni = ((try? await menu.comboOptions()) ?? []).filter { idGruppi.contains($0.groupId) }
    }

    private func nuovoGruppo() async {
        await salva(ComboGroup(id: UUID(), menuItemId: item.id,
                               name: String(localized: "Nuovo gruppo"),
                               minChoices: 1, maxChoices: 1, sort: gruppi.count))
    }

    private func salva(_ gruppo: ComboGroup) async {
        if let problema = Self.validate(gruppo) {
            avviso = problema == .nomeMancante
                ? String(localized: "Il gruppo ha bisogno di un nome.")
                : String(localized: "Il massimo dev'essere almeno 1 e non meno del minimo.")
            return
        }
        do {
            _ = try await MenuRepository(client: client).saveComboGroup(gruppo)
            avviso = nil
            await carica()
        } catch {
            avviso = String(localized: "Salvataggio rifiutato: solo la postazione admin può comporre i menù.")
        }
    }

    private func aggiungi(_ piatto: MenuItem, a gruppo: ComboGroup) async {
        do {
            try await MenuRepository(client: client).saveComboOption(
                ComboOption(id: UUID(), groupId: gruppo.id, menuItemId: piatto.id))
            await carica()
        } catch { avviso = String(describing: error) }
    }

    private func elimina(opzioni ids: [UUID]) async {
        for id in ids { try? await MenuRepository(client: client).deleteComboOption(id: id) }
        await carica()
    }
}

/// Una copia modificabile di un ``ComboGroup``: i campi del modello sono `let`
/// (è un dato letto dal server), qui si ritoccano prima di rispedirlo.
struct ComboGroupDraft {
    var minChoices: Int
    var maxChoices: Int
    private let base: ComboGroup

    init(_ group: ComboGroup) {
        self.base = group
        self.minChoices = group.minChoices
        self.maxChoices = group.maxChoices
    }

    var group: ComboGroup {
        ComboGroup(id: base.id, menuItemId: base.menuItemId, name: base.name,
                   minChoices: minChoices, maxChoices: maxChoices, sort: base.sort)
    }
}
```

- [ ] **Step 5: Reach it from the dish sheet**

In `MenuEditorView`, per un piatto già salvato (`esistente`), una sezione nuova:

```swift
            if esistente, let id = draft.id {
                Section {
                    NavigationLink {
                        ComboEditorView(client: client,
                                        item: MenuItem(id: id, categoryId: draft.categoryId,
                                                       name: draft.name, priceCents: draft.priceCents,
                                                       vatRate: draft.vatRate, department: draft.department,
                                                       variants: draft.variants, allergens: draft.allergens,
                                                       soldOut: false, sort: draft.sort),
                                        piatti: tuttiIPiatti)
                    } label: {
                        Label("Composizione", systemImage: "square.stack.3d.up")
                    }
                } footer: {
                    Text("Per i menù di lavoro, le formule e i piatti da comporre: gruppi di scelta con un minimo e un massimo.")
                }
            }
```

`tuttiIPiatti` è l'elenco che `MenuListView` ha già caricato: passalo a `MenuEditorView` come parametro nuovo (`let tuttiIPiatti: [MenuItem]`), invece di rileggerlo.

- [ ] **Step 6: Run test to verify it passes**

Run: `xcodegen generate && xcodebuild test -project EasyManager.xcodeproj -scheme EasyManager -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:EasyManagerTests/ComboEditorViewTests`
Expected: PASS, 6 test.

- [ ] **Step 7: Full verify**

Run: `EM_IT=1 ./scripts/verify.sh`
Expected: `VERIFY OK`, con tutti gli harness: `LISTINI DB OK`, `BANCO DB OK`, `FISCAL DB OK`, `SOSPESI DB OK`, `COMBO DB OK`.

Smoke manuale: admin crea "Menù di lavoro" a 12,00 €, ci mette un gruppo "Primo" (min 1, max 1) con due opzioni di cui una a +2,00 € → in sala si batte il menù, il foglio chiede il primo, il conto mostra una riga da 14,00 € → in cucina compare "Menù di lavoro" con sotto, rientrata, la scelta.

- [ ] **Step 8: Commit**

```bash
git add App/Sections/ComboEditorView.swift App/Sections/MenuEditorView.swift AppTests/ComboEditorViewTests.swift Packages/EMCore
git commit -m "feat(admin): i menu' composti si costruiscono dall'app"
```

---

## Completion checklist

- [ ] `EM_IT=1 ./scripts/verify.sh` → `VERIFY OK`, inclusi i cinque harness nuovi
- [x] **Codici pagamento verificati sul progetto del 2023** (2026-08-05). Il `easymanager` del 2023 girava su una FP-81 vera: da lì e dalla tabella Epson per l'Italia è emerso che il **non riscosso è il tipo 5, non il 3** — il 3 è il ticket. Il codice diceva 3 dal Piano 5: un sospeso sarebbe stato registrato come incassato in buoni pasto. Corretto, con test. L'`index` dell'elettronico è passato da 0 a 1, come nel progetto che stampava.
- [x] **Diagnostica RT** in Hardware ▸ Diagnostica RT: esegue la domanda sull'esito di trasmissione (sola lettura) e mostra l'XML degli altri comandi da confrontare col manuale, senza emetterli. Serve a chiudere i punti qui sotto **sul posto**, senza ricompilare.
- [ ] **Sul registratore telematico vero, prima del go-live** — quello che resta dedotto e non provato sull'hardware:
  - [ ] «Verifica invio» in Documenti restituisce un esito vero, non `sconosciuto`; se resta sconosciuto, correggere `FiscalXML.transmissionQuery()` e `EpsonFiscalRegister.transmission(from:)` sui nomi che la RT usa davvero
  - [ ] un reso di prova esce con il riferimento al documento originale stampato sopra; se la RT lo rifiuta, correggere `FiscalXML.refund(_:)`
  - [ ] un incasso di prova in buoni pasto finisce nella riga giusta del rapporto Z; il **tipo** `3` è confermato, resta da confermare l'**indice** `1`, che dipende da come è configurato il dispositivo
  - [ ] un conto sospeso di prova finisce nel rapporto Z alla voce **non riscosso** e non fra i ticket (è il bug corretto il 2026-08-05: vale la pena vederlo con gli occhi)
  - [ ] il **documento di saldo** di un sospeso esce con il richiamo al documento originale stampato sopra; se la RT rifiuta il `printRecMessage`, correggere `FiscalXML.receipt(_:)`
- [ ] **Far confermare al commercialista del locale** il trattamento del conto sospeso: documento con corrispettivo non riscosso all'ultimazione del servizio, secondo documento commerciale che lo richiama all'incasso (circolare AdE 3/E del 21/02/2020). Il piano lo implementa così, ma chi risponde all'Agenzia delle Entrate è il titolare.
- [ ] Un ordine delivery importato è prezzato col listino delivery, e lo stesso piatto in sala col listino di sala
- [ ] Un listino cambiato a metà servizio non muove le righe già inviate di un tavolo seduto
- [ ] Il banco: quattro slot, quattro conti aperti insieme, uno svuotato torna libero, la mappa di sala non li mostra
- [ ] Un conto lasciato in sospeso libera il tavolo, stampa «non riscosso», compare in «Da saldare» e sparisce quando il cliente paga
- [ ] L'incasso di giornata non conta il sospeso il giorno del pasto e lo conta il giorno del saldo
- [ ] Un buono da 8,00 € su un conto da 6,00 € registra 6,00 €
- [ ] Un menù di lavoro con supplemento fa una riga sola sul conto e due righe in cucina
- [ ] Un ingrediente segnato esaurito impedisce di battere il menù che lo contiene

## Out of scope (dichiarato, non è debito nascosto)

- **Fattura e scissione dei pagamenti (split payment PA).** Il titolare ha detto che il locale non le emette (2026-08-03). `fiscal_documents.kind` non ha `'fattura'`: il giorno che servisse sono una `check` da allargare, un'anagrafica di fatturazione e un task da scrivere.
- **Il reso non rimette la merce a magazzino.** Un reso è un documento fiscale; il riallineamento delle giacenze resta la `rettifica` manuale che il Piano 6 ha già (`record_movement`). Farlo scattare da solo vuol dire decidere se un piatto reso è tornato indietro *intero* — che dipende dal piatto, non dal software.
- ~~**Il saldo di un sospeso non stampa niente.**~~ **SBAGLIATO — corretto in esecuzione (2026-08-05).** Questa riga dava per buono che riscuotere un corrispettivo già registrato non emettesse niente. Vale per una **cessione di beni**; non per una **prestazione di servizi**, e la somministrazione di alimenti e bevande lo è (art. 3 c. 2 n. 4 DPR 633/72): il momento impositivo IVA è il pagamento. La circolare AdE 3/E del 21/02/2020 impone, al momento dell'incasso, un **secondo documento commerciale che richiama gli estremi del primo**. Implementato così: `FiscalReceipt.reference`, tipo `saldo_sospeso` nel registro con `parent_document_id`, migrazione `00022_saldo_sospeso.sql`. L'incasso di giornata non ne risente perché dalla `00020` conta i pagamenti, non i documenti.
- **Statistiche consumi per cliente** (§1.9 della ricerca): una vista di aggregazione e una sezione nella scheda cliente. Non è cassa commerciale, non entra qui.
- **Vista calendario del KDS** (§1.8): dipende dall'avere delivery programmato o banchetti. Domanda ancora aperta al titolare, non pianificata.
- **Più di N conti parcheggiati al banco.** N è il numero di slot che il titolare crea. Oltre, servono ordini senza tavolo e un canale `'banco'`: è dichiarato nel commento della `00019` insieme al perché non lo abbiamo fatto.
- **Lo sconto punti dentro l'incasso di giornata.** `revenue_today` conta i pagamenti di metodo `altro`, fra cui il riscatto punti, esattamente come li contava prima. Escluderli cambia il significato del numero che il titolare guarda ogni sera: si decide con lui, non qui.
- **Identità firmata dal server per i permessi.** `prezzo_libero` — che adesso governa anche il cambio listino a mano — resta dichiarato dal client, come dal Piano 9. Chiuderlo davvero è un piano a sé.
