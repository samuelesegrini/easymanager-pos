-- I numeri del titolare.
--
-- Finora l'unico numero esisteva era `revenue_today`: l'incasso di oggi, giusto
-- ma solo. Mancava tutto il resto — scontrino medio, coperti, venduto per fascia
-- oraria, piatti piu' venduti, resa per cameriere — e mancava la separazione fra
-- VENDUTO e INCASSATO, che a fine serata e' la differenza fra il conto che torna
-- e quello che non torna.

-- 1. VENDUTO E INCASSATO NON SONO LO STESSO NUMERO --------------------------
--
-- Il venduto e' quel che e' uscito dalla cucina: righe piu' coperto degli ordini
-- chiusi. L'incassato e' quel che e' entrato in cassa: pagamenti meno resi.
--
-- Divergono per costruzione, e le due ragioni sono entrambe normali:
--   * un SOSPESO e' venduto oggi e incassato quando il cliente salda;
--   * un saldo di sospeso e' incassato oggi e venduto il giorno del pasto.
--
-- Mostrarne uno solo significa far cercare al titolare un ammanco che non c'e'.
create view daily_sales with (security_invoker = true) as
with giornate as (
  select distinct (closed_at at time zone 'Europe/Rome')::date as giornata
  from orders where status = 'chiuso' and closed_at is not null
  union
  select distinct (created_at at time zone 'Europe/Rome')::date from payments
)
select g.giornata,
       coalesce((select sum(ol.unit_price_cents::bigint * ol.quantity)
                        + coalesce(max(o.covers * o.cover_charge_cents), 0)
                 from orders o join order_lines ol on ol.order_id = o.id
                 where o.status = 'chiuso'
                   and (o.closed_at at time zone 'Europe/Rome')::date = g.giornata), 0)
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

-- 2. L'INCASSO PER METODO ---------------------------------------------------
--
-- Il numero senza cui la cassa non si riconcilia: quanto in contanti (che si
-- conta nel cassetto), quanto elettronico (che si confronta col POS), quanto in
-- buoni pasto.
--
-- I buoni pasto hanno un metodo tutto loro dal 2026-08-05, e la migrazione che
-- li introdusse diceva perche': «e' proprio CONTARLI che serve quando si manda
-- la distinta all'emittente per farseli pagare». Da allora erano registrati
-- correttamente e irraggiungibili: nessuna vista li sommava.
create view daily_payments with (security_invoker = true) as
select (p.created_at at time zone 'Europe/Rome')::date as giornata,
       p.method,
       sum(p.amount_cents)::bigint                     as totale_cents,
       count(*)::int                                   as movimenti
from payments p
group by 1, 2;

grant select on daily_payments to authenticated;
revoke all on table daily_payments from anon;

-- 3. IL VENDUTO PER FASCIA ORARIA -------------------------------------------
--
-- Serve a decidere i turni: sapere che il picco e' alle 21 e non alle 20 cambia
-- a che ora entra il secondo cameriere.
create view hourly_sales with (security_invoker = true) as
select (o.closed_at at time zone 'Europe/Rome')::date            as giornata,
       extract(hour from o.closed_at at time zone 'Europe/Rome')::int as ora,
       sum(ol.unit_price_cents::bigint * ol.quantity)            as venduto_cents,
       count(distinct o.id)::int                                 as conti
from orders o join order_lines ol on ol.order_id = o.id
where o.status = 'chiuso' and o.closed_at is not null
group by 1, 2;

grant select on hourly_sales to authenticated;
revoke all on table hourly_sales from anon;

-- 4. I PIATTI, PER QUANTO RENDONO -------------------------------------------
--
-- Ordinati per venduto e non per quantita': dieci caffe' non sono dieci
-- fiorentine, e la domanda del titolare e' quale piatto porta i soldi.
create view item_sales with (security_invoker = true) as
select (o.closed_at at time zone 'Europe/Rome')::date as giornata,
       ol.menu_item_id,
       ol.item_name,
       sum(ol.quantity)::int                          as pezzi,
       sum(ol.unit_price_cents::bigint * ol.quantity) as venduto_cents
from orders o join order_lines ol on ol.order_id = o.id
where o.status = 'chiuso' and o.closed_at is not null
group by 1, 2, 3;

grant select on item_sales to authenticated;
revoke all on table item_sales from anon;

-- 5. I TEMPI DI PREPARAZIONE ------------------------------------------------
--
-- Poggiano sui tre timestamp della migrazione `00025`, aggiunta da sola e prima
-- di tutto proprio per questo: un tempo non registrato non si recupera.
--
-- `attesa_secondi` va da quando la riga e' partita a quando e' stata dichiarata
-- pronta, ed e' il numero che il cliente sente. `preparazione_secondi` parte da
-- quando la cucina l'ha presa in carico, e c'e' solo dove il primo tap e' stato
-- usato: le righe che saltano `in_preparazione` restano fuori invece di
-- inventarsi un inizio.
create view prep_times with (security_invoker = true) as
select (ol.created_at at time zone 'Europe/Rome')::date as giornata,
       ol.department,
       count(*)::int                                    as righe,
       avg(extract(epoch from (ol.ready_at - ol.created_at)))::int as attesa_secondi,
       avg(extract(epoch from (ol.ready_at - ol.started_at)))
         filter (where ol.started_at is not null)::int  as preparazione_secondi,
       max(extract(epoch from (ol.ready_at - ol.created_at)))::int as attesa_massima_secondi
from order_lines ol
where ol.ready_at is not null
group by 1, 2;

grant select on prep_times to authenticated;
revoke all on table prep_times from anon;

-- 6. LA GIORNATA, IN UNA CHIAMATA -------------------------------------------
--
-- `security definer` e ristretta a cassa e admin: restituisce SOLO AGGREGATI,
-- mai righe grezze. Una postazione di sala non deve poter leggere quanto ha
-- incassato il locale, e con una sola funzione il confine si controlla in un
-- punto invece che su cinque viste.
create or replace function report_day(p_giorno date default null)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp as $$
declare
  v_giorno date := coalesce(p_giorno, giornata_fiscale());
  v_totali record;
begin
  if station_role() not in ('cassa', 'admin') then
    raise exception 'ruolo non autorizzato a leggere i corrispettivi'
      using errcode = '42501';
  end if;

  select * into v_totali from daily_sales where giornata = v_giorno;

  return jsonb_build_object(
    'giornata', v_giorno,
    'venduto_cents', coalesce(v_totali.venduto_cents, 0),
    'incassato_cents', coalesce(v_totali.incassato_cents, 0),
    'conti', coalesce(v_totali.conti, 0),
    'coperti', coalesce(v_totali.coperti, 0),
    -- Lo scontrino medio si calcola qui e non a schermo: e' una divisione con
    -- uno zero possibile al denominatore, e farla in un punto solo evita che
    -- ogni chiamante si inventi come comportarsi.
    'scontrino_medio_cents',
      case when coalesce(v_totali.conti, 0) > 0
           then round(v_totali.venduto_cents::numeric / v_totali.conti)::bigint end,
    'per_metodo', coalesce((
      select jsonb_agg(jsonb_build_object('metodo', method,
                                          'totale_cents', totale_cents,
                                          'movimenti', movimenti)
                       order by totale_cents desc)
      from daily_payments where giornata = v_giorno), '[]'::jsonb),
    'per_ora', coalesce((
      select jsonb_agg(jsonb_build_object('ora', ora,
                                          'venduto_cents', venduto_cents,
                                          'conti', conti) order by ora)
      from hourly_sales where giornata = v_giorno), '[]'::jsonb),
    'piatti', coalesce((
      select jsonb_agg(jsonb_build_object('nome', item_name,
                                          'pezzi', pezzi,
                                          'venduto_cents', venduto_cents)
                       order by venduto_cents desc)
      from (select * from item_sales where giornata = v_giorno
            order by venduto_cents desc limit 20) top), '[]'::jsonb),
    'tempi', coalesce((
      select jsonb_agg(jsonb_build_object('reparto', department,
                                          'righe', righe,
                                          'attesa_secondi', attesa_secondi,
                                          'preparazione_secondi', preparazione_secondi,
                                          'attesa_massima_secondi', attesa_massima_secondi)
                       order by department)
      from prep_times where giornata = v_giorno), '[]'::jsonb)
  );
end;
$$;
revoke execute on function report_day(date) from public, anon;
grant execute on function report_day(date) to authenticated;
