-- Mancia e sconto di conto: due importi che vivono sull'ordine e si comportano
-- in modo opposto davanti al fisco.
--
-- Lo **sconto** e' un minor corrispettivo: abbatte l'imponibile, quindi abbatte
-- l'IVA, quindi deve comparire sul documento commerciale e deve essere noto al
-- server. Se il server non lo sapesse, `record_payment` continuerebbe a
-- pretendere il totale pieno e il conto non si chiuderebbe mai: il tavolo
-- resterebbe occupato per sempre, esattamente come sarebbe successo col coperto
-- prima della 00016.
--
-- La **mancia** non e' un corrispettivo: non e' il prezzo di niente, e' una
-- liberalita' del cliente verso il personale. Non entra nell'imponibile, non
-- genera IVA, non compare sul documento commerciale, e soprattutto non entra fra
-- i `payments` dell'ordine — quelli devono pareggiare il totale fiscale, e una
-- mancia li' dentro farebbe rifiutare l'emissione dalla RT.
--
-- La mancia e' pero' **reddito di chi la riceve**, e da questo discende tutto il
-- resto di questa migrazione: dev'essere tracciabile e attribuibile a una
-- persona, perche' il datore di lavoro la deve poter riportare in busta paga.
-- Per questo non basta un totale sull'ordine: servono le assegnazioni.

-- ---------------------------------------------------------------------------
-- Sconto di conto
-- ---------------------------------------------------------------------------

alter table orders add column discount_cents int not null default 0
  check (discount_cents >= 0);
-- Chi l'ha applicato e perche'. Non e' un'autorizzazione — il PIN oggi non
-- autorizza niente — ma e' la traccia che permette di chiedere conto a posteriori
-- di un conto azzerato.
alter table orders add column discount_staff_id uuid references staff (id);
alter table orders add column discount_reason text;

-- ---------------------------------------------------------------------------
-- Mancia
-- ---------------------------------------------------------------------------

alter table orders add column tip_cents int not null default 0
  check (tip_cents >= 0);

-- Come si distribuisce la mancia, deciso dal titolare una volta per tutte.
-- Riga unica garantita dalla primary key booleana, come `loyalty_settings`.
create table tip_settings (
  id boolean primary key default true check (id),
  -- 'cameriere': tutta a chi ha aperto il conto (`orders.waiter_id`).
  -- 'equa': divisa in parti uguali fra il personale attivo.
  distribution text not null default 'cameriere'
    check (distribution in ('cameriere','equa'))
);
insert into tip_settings default values;

-- A chi va la mancia, e quanto. Si scrive **al momento dell'incasso**, non si
-- calcola al momento del report: la regola di distribuzione puo' cambiare, e una
-- busta paga gia' emessa non deve cambiare con lei. Stesso principio con cui il
-- coperto e il listino si congelano sull'ordine.
create table tip_allocations (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references orders (id) on delete cascade,
  staff_id uuid not null references staff (id),
  amount_cents int not null check (amount_cents > 0),
  created_at timestamptz not null default now()
);
create index tip_allocations_by_staff on tip_allocations (staff_id, created_at);
create index tip_allocations_by_order on tip_allocations (order_id);

alter table tip_settings enable row level security;
alter table tip_allocations enable row level security;

grant select on tip_settings, tip_allocations to authenticated;
grant update on tip_settings to authenticated;          -- solo admin via policy
revoke insert, update, delete on tip_allocations from anon, authenticated;
revoke truncate, trigger, references
  on tip_settings, tip_allocations from anon, authenticated;

create policy read_tip_settings on tip_settings for select to authenticated using (true);
create policy admin_tip_settings on tip_settings for update to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy read_tip_allocations on tip_allocations for select to authenticated using (true);

-- ---------------------------------------------------------------------------
-- Applicare uno sconto
-- ---------------------------------------------------------------------------

-- Lo sconto si applica solo a conto **aperto**: su un conto gia' battuto
-- cambierebbe l'imponibile di un documento fiscale gia' uscito dalla RT, e
-- quello non si corregge con un update ma con un reso.
create or replace function apply_order_discount(
  p_order_id uuid, p_discount_cents int, p_staff_id uuid, p_reason text
) returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_total bigint;
  v_paid bigint;
  v_status text;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato ad applicare sconti' using errcode = '42501';
  end if;
  if p_discount_cents is null or p_discount_cents < 0 then
    raise exception 'sconto non valido' using errcode = '23514';
  end if;

  select status into v_status from orders where id = p_order_id for update;
  if not found then
    raise exception 'ordine inesistente' using errcode = '23514';
  end if;
  if v_status <> 'aperto' then
    raise exception 'lo sconto si applica solo a conto aperto' using errcode = '23514';
  end if;

  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_total
    from order_lines where order_id = p_order_id;
  select v_total + coalesce(covers::bigint * cover_charge_cents, 0) into v_total
    from orders where id = p_order_id;

  if p_discount_cents::bigint > v_total then
    raise exception 'sconto superiore al totale del conto' using errcode = '23514';
  end if;

  -- Non si sconta sotto quanto e' gia' stato incassato: il conto andrebbe a
  -- credito e nessuna schermata sa mostrare un resto dovuto al cliente.
  select coalesce(sum(amount_cents::bigint), 0) into v_paid
    from payments where order_id = p_order_id;
  if v_total - p_discount_cents::bigint < v_paid then
    raise exception 'sconto superiore a quanto resta da incassare' using errcode = '23514';
  end if;

  update orders
     set discount_cents = p_discount_cents,
         discount_staff_id = p_staff_id,
         discount_reason = nullif(btrim(coalesce(p_reason, '')), '')
   where id = p_order_id;
end;
$$;
revoke execute on function apply_order_discount(uuid,int,uuid,text) from public, anon;
grant execute on function apply_order_discount(uuid,int,uuid,text) to authenticated;

-- ---------------------------------------------------------------------------
-- Incassare una mancia
-- ---------------------------------------------------------------------------

-- Registra la mancia e ne materializza subito la distribuzione.
--
-- La mancia non tocca `payments`: non e' un incasso dell'ordine, e sommarla li'
-- sfonderebbe il pareggio del documento fiscale.
create or replace function record_tip(
  p_order_id uuid, p_amount_cents int, p_staff_id uuid
) returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_distribution text;
  v_waiter uuid;
  v_beneficiari uuid[];
  v_quota bigint;
  v_resto bigint;
  v_n int;
  v_i int;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato a registrare mance' using errcode = '42501';
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 then
    raise exception 'mancia non valida' using errcode = '23514';
  end if;

  select waiter_id into v_waiter from orders where id = p_order_id for update;
  if not found then
    raise exception 'ordine inesistente' using errcode = '23514';
  end if;

  select distribution into v_distribution from tip_settings limit 1;

  if v_distribution = 'equa' then
    -- Il personale attivo al momento dell'incasso. Senza una tabella di turni
    -- questo e' il piu' vicino che si possa arrivare a "chi stava lavorando":
    -- chi e' attivo ma non in turno riceve comunque una quota.
    select coalesce(array_agg(id order by id), '{}') into v_beneficiari
      from staff where active;
  else
    -- Al cameriere del conto; se l'ordine non ne ha uno, a chi sta incassando.
    v_beneficiari := array_remove(array[coalesce(v_waiter, p_staff_id)], null);
  end if;

  v_n := coalesce(array_length(v_beneficiari, 1), 0);
  if v_n = 0 then
    raise exception 'nessun destinatario per la mancia' using errcode = '23514';
  end if;

  update orders set tip_cents = tip_cents + p_amount_cents where id = p_order_id;

  -- Divisione alla romana: il resto sulle prime quote, cosi' la somma delle
  -- assegnazioni fa **esattamente** la mancia e non si perde un centesimo.
  v_quota := p_amount_cents::bigint / v_n;
  v_resto := p_amount_cents::bigint % v_n;

  for v_i in 1..v_n loop
    if v_quota + (case when v_i <= v_resto then 1 else 0 end) > 0 then
      insert into tip_allocations (order_id, staff_id, amount_cents)
        values (p_order_id, v_beneficiari[v_i],
                (v_quota + (case when v_i <= v_resto then 1 else 0 end))::int);
    end if;
  end loop;
end;
$$;
revoke execute on function record_tip(uuid,int,uuid) from public, anon;
grant execute on function record_tip(uuid,int,uuid) to authenticated;

-- Quanto ha preso di mance ciascuno, per periodo. E' la vista da cui nasce la
-- riga in busta paga, ed e' il motivo per cui le assegnazioni sono materializzate.
create view tip_totals_by_staff with (security_invoker = true) as
select s.id as staff_id, s.name,
       (a.created_at at time zone 'Europe/Rome')::date as giorno,
       sum(a.amount_cents)::bigint as mance_cents
from tip_allocations a join staff s on s.id = a.staff_id
group by s.id, s.name, (a.created_at at time zone 'Europe/Rome')::date;
grant select on tip_totals_by_staff to authenticated;
-- E si toglie ad `anon`, che qui la default privilege di Supabase la concede da
-- sola. Non e' una vista qualunque: dice quanto ha guadagnato di mance ogni
-- persona, giorno per giorno. E' reddito, e non lo legge chi non ha fatto
-- accesso. Stessa cura che la 00030 ha per `daily_sales`.
revoke all on table tip_totals_by_staff from anon;

-- ---------------------------------------------------------------------------
-- Il dovuto, ora, e' al netto dello sconto
-- ---------------------------------------------------------------------------
--
-- `create or replace function` non ammette patch parziali: i corpi sotto sono
-- quelli della 00021 con una riga in piu' ciascuno — la sottrazione dello sconto
-- dal totale dovuto. Tutto il resto e' identico.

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

  -- Blocca l'ordine: serializza un sospeso e un incasso sullo stesso conto.
  perform 1 from orders where id = p_order_id and status = 'aperto' for update;
  if not found then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;

  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_total
    from order_lines where order_id = p_order_id;
  select v_total + coalesce(covers::bigint * cover_charge_cents, 0)
                 - coalesce(discount_cents, 0) into v_total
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
  -- Lo sconto di conto, al contrario, e' dovuto in meno.
  select v_total + coalesce(covers::bigint * cover_charge_cents, 0)
                 - coalesce(discount_cents, 0) into v_total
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
revoke execute on function record_payment(uuid,text,int,text,text,uuid,uuid) from public, anon;
grant execute on function record_payment(uuid,text,int,text,text,uuid,uuid) to authenticated;

-- Il venduto del giorno e' al netto degli sconti. Le mance non ci entrano: non
-- sono ricavo del locale, e sommarle gonfierebbe l'incasso di denaro che
-- appartiene al personale.
--
-- ATTENZIONE — questa non e' solo l'aggiunta dello sconto. Il corpo della 00030
-- sommava le righe di TUTTI gli ordini del giorno e ci aggiungeva
-- `max(covers * cover_charge_cents)`: il coperto **piu' alto** di un ordine solo,
-- non la somma dei coperti della giornata. Con dieci tavoli da 2 coperti a 2,50 €
-- il venduto conteggiava 5,00 € invece di 50,00 €.
--
-- Non era un dettaglio da lasciare in piedi mentre ci si appoggia sopra: lo
-- sconto ha lo stesso problema al contrario (l'ordine compare una volta per
-- riga, quindi `sum(discount_cents)` lo conterebbe tante volte quante sono le
-- righe). L'unico modo di aggiungere lo sconto senza sbagliarlo e' aggregare
-- **per ordine** e poi sommare fra ordini, che e' quello che fa il CTE qui sotto
-- — e che corregge il coperto come effetto collaterale. Il venduto storico
-- cambia: prima era sotto del coperto non contato.
create or replace view daily_sales with (security_invoker = true) as
with giornate as (
  select distinct (closed_at at time zone 'Europe/Rome')::date as giornata
  from orders where status = 'chiuso' and closed_at is not null
  union
  select distinct (created_at at time zone 'Europe/Rome')::date from payments
),
venduto_per_ordine as (
  select o.id,
         (o.closed_at at time zone 'Europe/Rome')::date as giornata,
         coalesce((select sum(ol.unit_price_cents::bigint * ol.quantity)
                   from order_lines ol where ol.order_id = o.id), 0)
           + coalesce(o.covers::bigint * o.cover_charge_cents, 0)
           - coalesce(o.discount_cents, 0)::bigint as venduto_cents
  from orders o
  where o.status = 'chiuso' and o.closed_at is not null
)
select g.giornata,
       coalesce((select sum(v.venduto_cents) from venduto_per_ordine v
                 where v.giornata = g.giornata), 0)
         as venduto_cents,
       coalesce((select sum(p.amount_cents::bigint) from payments p
                 where (p.created_at at time zone 'Europe/Rome')::date = g.giornata), 0)
         - coalesce((select sum(d.total_cents::bigint) from fiscal_documents d
                     where d.kind = 'reso'
                       and (d.created_at at time zone 'Europe/Rome')::date = g.giornata), 0)
         as incassato_cents,
       (select count(*) from orders o
        where o.status = 'chiuso'
          and (o.closed_at at time zone 'Europe/Rome')::date = g.giornata)::int
         as conti,
       (select coalesce(sum(o.covers), 0) from orders o
        where o.status = 'chiuso'
          and (o.closed_at at time zone 'Europe/Rome')::date = g.giornata)::int
         as coperti
from giornate g;

grant select on daily_sales to authenticated;
revoke all on table daily_sales from anon;
