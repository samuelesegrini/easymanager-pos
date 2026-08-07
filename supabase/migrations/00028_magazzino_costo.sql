-- Il magazzino prende un valore, e le scadenze smettono di mentire.
--
-- Tre difetti che si risolvono con lo stesso calcolo, ed e' la ragione per cui
-- stanno in una migrazione sola invece che in tre.

-- 1. IL COSTO STA SUL MOVIMENTO, NON SULL'ANAGRAFICA ------------------------
--
-- Il costo di un prodotto cambia a ogni acquisto. Metterlo su `products`
-- significa che l'ultimo prezzo riscrive la storia, e un piatto costato il mese
-- scorso viene ricostato con il prezzo di oggi. Sul movimento e' un fatto
-- accaduto: quel carico e' costato quello, e resta vero per sempre.
--
-- Nullable, e resta nullable: i movimenti gia' scritti non hanno un costo, e
-- inventarglielo sarebbe peggio che ammettere che non c'e'.
alter table stock_movements
  add column unit_cost_cents int check (unit_cost_cents is null or unit_cost_cents >= 0);

comment on column stock_movements.unit_cost_cents is
  'Il costo unitario di questo carico, in centesimi. Nullo per gli scarichi e per i carichi registrati prima che il costo esistesse.';

-- 2. IL RESIDUO PER LOTTO (FIFO) --------------------------------------------
--
-- Il pezzo su cui poggiano sia le scadenze sia il valore.
--
-- Il magazzino non traccia i lotti nominalmente: uno scarico dice «meno due
-- chili di farina», non «meno due chili DEL lotto X». Quindi il residuo si
-- ricostruisce con la regola che ogni cucina usa davvero, il primo entrato e'
-- il primo uscito: si consumano i carichi dal piu' vecchio.
--
-- La giacenza residua si alloca ai carichi PIU' RECENTI: se il vecchio e' stato
-- consumato per primo, quel che resta viene per forza dai nuovi. Quindi si
-- guarda quanto e' stato caricato DOPO questo lotto, non prima.
--
-- `least(quantity, greatest(0, giacenza - caricati_dopo))`: di ogni carico
-- resta quel che la giacenza copre una volta serviti i carichi successivi.
--
-- Scritto con `preceding` invece che `following` la formula da' LIFO: il lotto
-- vecchio si tiene il residuo e il nuovo va a zero. Sembra uguale e non lo e',
-- e si vede solo su un consumo parziale — l'harness lo pretende.
create view lot_residuals with (security_invoker = true) as
with giacenze as (
  select product_id, sum(quantity) as giacenza
  from stock_movements group by product_id
),
carichi as (
  select m.id, m.product_id, m.quantity, m.lot, m.expiry, m.unit_cost_cents,
         m.created_at,
         coalesce(sum(m.quantity) over (
           partition by m.product_id order by m.created_at, m.id
           rows between 1 following and unbounded following), 0) as caricati_dopo
  from stock_movements m
  where m.kind = 'carico'
)
select c.id, c.product_id, p.name, c.lot, c.expiry, c.unit_cost_cents,
       c.quantity as quantita_caricata,
       least(c.quantity, greatest(0, g.giacenza - c.caricati_dopo)) as residuo
from carichi c
join products p on p.id = c.product_id
join giacenze g on g.product_id = c.product_id;

grant select on lot_residuals to authenticated;
revoke all on table lot_residuals from anon;

-- 3. LE SCADENZE DICONO IL RESIDUO, NON IL CARICATO -------------------------
--
-- Prima: `expiring_lots` mostrava ogni carico con data, con la quantita'
-- CARICATA, per sempre. Dieci chili presi tre mesi fa e finiti da tempo
-- risultavano ancora dieci chili in scadenza. Una schermata di alert di cui non
-- ci si fida e' peggio che non averla: si impara a ignorarla, e il giorno che
-- dice il vero la si ignora uguale.
--
-- Stessa forma di prima (`id, product_id, name, quantity, lot, expiry`), cosi'
-- il client non cambia: e' `quantity` che adesso dice la verita'.
create or replace view expiring_lots with (security_invoker = true) as
select id, product_id, name, residuo as quantity, lot, expiry
from lot_residuals
where expiry is not null and residuo > 0
order by expiry;

grant select on expiring_lots to authenticated;
revoke all on table expiring_lots from anon;

-- 4. IL COSTO CORRENTE, E IL VALORE DEL MAGAZZINO ---------------------------
--
-- La media ponderata dei lotti CHE CI SONO ANCORA, non di quelli comprati in
-- una finestra arbitraria di giorni. E' anche la risposta a «quanto vale il mio
-- magazzino», che il titolare non ha mai avuto.
--
-- `costo_unitario` e' nullo quando nessun lotto residuo ha un prezzo: nullo
-- vuol dire «non lo so», ed e' un'informazione, mentre uno zero sarebbe una
-- bugia che si propaga fino al food cost.
create view product_cost with (security_invoker = true) as
select r.product_id,
       r.name,
       sum(r.residuo)                                        as giacenza,
       sum(r.residuo * r.unit_cost_cents)
         filter (where r.unit_cost_cents is not null)        as valore_cents,
       case when sum(r.residuo) filter (where r.unit_cost_cents is not null) > 0
            then round(sum(r.residuo * r.unit_cost_cents)
                         filter (where r.unit_cost_cents is not null)
                       / sum(r.residuo) filter (where r.unit_cost_cents is not null))
       end                                                   as costo_unitario_cents
from lot_residuals r
where r.residuo > 0
group by r.product_id, r.name;

grant select on product_cost to authenticated;
revoke all on table product_cost from anon;

-- 5. IL FOOD COST, CHE NON FINGE --------------------------------------------
--
-- Torna anche quanti ingredienti hanno un prezzo e quanti no. La UI dira' «3
-- ingredienti su 7 senza prezzo» invece di una percentuale inventata su dati
-- parziali: un food cost finto e' peggio di nessun food cost, perche' sulle
-- percentuali si prendono decisioni.
create view dish_cost with (security_invoker = true) as
select m.id                                                   as menu_item_id,
       m.name,
       m.price_cents,
       count(r.*)::int                                        as ingredienti,
       count(c.costo_unitario_cents)::int                     as ingredienti_con_prezzo,
       sum(r.quantity * c.costo_unitario_cents)::int          as costo_cents
from menu_items m
join recipe_items r on r.menu_item_id = m.id
left join product_cost c on c.product_id = r.product_id
group by m.id, m.name, m.price_cents;

grant select on dish_cost to authenticated;
revoke all on table dish_cost from anon;

-- 6. LA CUCINA REGISTRA LO SPRECO -------------------------------------------
--
-- `record_movement` richiedeva admin: la cucina, DOVE LO SPRECO ACCADE, non
-- poteva registrarlo. O il titolare passava a segnare le rotture, o non si
-- segnavano — e infatti non si segnavano.
--
-- Si apre il solo `scarico`. Carico e rettifica restano admin perche' quelli
-- toccano il valore del magazzino, e il valore e' un numero su cui il titolare
-- prende decisioni.
--
-- Corpo integrale della 00008 (create or replace non ammette patch parziali)
-- con il controllo di ruolo cambiato e il costo unitario in piu'.
create or replace function record_movement(
  p_product_id uuid, p_quantity numeric, p_lot text, p_expiry date,
  p_kind text, p_staff_id uuid, p_unit_cost_cents int default null
) returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_id uuid;
begin
  if p_kind = 'scarico' then
    if station_role() not in ('cucina', 'admin') then
      raise exception 'ruolo non autorizzato a registrare uno scarico'
        using errcode = '42501';
    end if;
  elsif station_role() <> 'admin' then
    raise exception 'ruolo non autorizzato a movimentare il magazzino'
      using errcode = '42501';
  end if;
  if p_quantity is null or p_quantity = 0 then
    raise exception 'quantità nulla' using errcode = '23514';
  end if;
  -- Un costo su uno scarico non vuol dire niente: il costo lo porta il carico,
  -- e lo scarico consuma quel che c'e' gia'.
  if p_kind <> 'carico' and p_unit_cost_cents is not null then
    raise exception 'il costo unitario si registra solo su un carico'
      using errcode = '23514';
  end if;
  insert into stock_movements (product_id, quantity, lot, expiry, kind, staff_id,
                               unit_cost_cents)
  values (p_product_id, p_quantity, p_lot, p_expiry, p_kind, p_staff_id,
          p_unit_cost_cents)
  returning id into v_id;
  return v_id;
end;
$$;
revoke execute on function record_movement(uuid, numeric, text, date, text, uuid, int)
  from public, anon;
grant execute on function record_movement(uuid, numeric, text, date, text, uuid, int)
  to authenticated;

-- La vecchia arita' sparisce: PostgREST risolve per arita', e lasciarla in giro
-- vorrebbe dire che un client vecchio continua a scrivere carichi senza costo
-- senza che nessuno se ne accorga.
drop function if exists record_movement(uuid, numeric, text, date, text, uuid);

-- Sulle ricette non serve niente qui: la 00008 concede gia' insert/update/delete
-- ad `authenticated` e la policy `admin_write_recipes` gia' limita all'admin.
-- Mancava solo chi le scrivesse — cioe' una schermata, non un permesso. E' una
-- correzione all'audit del 6 agosto, che dava per aperta anche questa parte.
