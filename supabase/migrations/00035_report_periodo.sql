-- I numeri del titolare, seconda parte: la serata a confronto e il periodo.
--
-- La 00030 ha dato a `report_day` la giornata. Mancavano tre cose che l'audit
-- del 6 agosto (§B3, §D4) chiedeva e che l'app del Piano 15 mostra:
--
--   * la resa per cameriere;
--   * il confronto con lo stesso giorno della settimana prima (il sabato si
--     confronta col sabato, non col venerdi');
--   * il periodo: il registro che il commercialista chiede una volta al mese,
--     una riga per giornata, da esportare in CSV.
--
-- Sconti, mance e resi entrano nel riepilogo perche' sono le tre voci che
-- spiegano la distanza fra venduto e incassato quando non e' un sospeso.

-- 1. IL VENDUTO DI OGNI CONTO -----------------------------------------------
--
-- La stessa regola della `daily_sales` (00033): righe + coperto - sconto, per
-- ordine. Scritta una volta qui perche' la resa per cameriere la somma per
-- persona, e una seconda copia della regola divergerebbe alla prima modifica.
create view order_sales with (security_invoker = true) as
select o.id as order_id,
       (o.closed_at at time zone 'Europe/Rome')::date as giornata,
       o.waiter_id,
       o.channel,
       o.covers,
       coalesce((select sum(ol.unit_price_cents::bigint * ol.quantity)
                 from order_lines ol where ol.order_id = o.id), 0)
         + coalesce(o.covers::bigint * o.cover_charge_cents, 0)
         - coalesce(o.discount_cents, 0)::bigint as venduto_cents,
       coalesce(o.discount_cents, 0)::bigint as sconto_cents,
       coalesce(o.tip_cents, 0)::bigint      as mancia_cents
from orders o
where o.status = 'chiuso' and o.closed_at is not null;

grant select on order_sales to authenticated;
revoke all on table order_sales from anon;

-- 2. LA GIORNATA, CON QUELLO CHE LE MANCAVA ---------------------------------
--
-- Stesso confine della 00030: `security definer`, solo cassa e admin, solo
-- aggregati. Le chiavi della 00030 restano identiche, cosi' un client che le
-- legge gia' non si accorge di niente; quelle nuove si aggiungono.
create or replace function report_day(p_giorno date default null)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp as $$
declare
  v_giorno date := coalesce(p_giorno, giornata_fiscale());
  v_totali record;
  v_prima record;
begin
  if station_role() not in ('cassa', 'admin') then
    raise exception 'ruolo non autorizzato a leggere i corrispettivi'
      using errcode = '42501';
  end if;

  select * into v_totali from daily_sales where giornata = v_giorno;
  select * into v_prima from daily_sales where giornata = v_giorno - 7;

  return jsonb_build_object(
    'giornata', v_giorno,
    'venduto_cents', coalesce(v_totali.venduto_cents, 0),
    'incassato_cents', coalesce(v_totali.incassato_cents, 0),
    'conti', coalesce(v_totali.conti, 0),
    'coperti', coalesce(v_totali.coperti, 0),
    'scontrino_medio_cents',
      case when coalesce(v_totali.conti, 0) > 0
           then round(v_totali.venduto_cents::numeric / v_totali.conti)::bigint end,
    'sconti_cents', coalesce((select sum(sconto_cents) from order_sales
                              where giornata = v_giorno), 0),
    'mance_cents', coalesce((select sum(mancia_cents) from order_sales
                             where giornata = v_giorno), 0),
    'resi_cents', coalesce((select sum(d.total_cents::bigint) from fiscal_documents d
                            where d.kind = 'reso'
                              and (d.created_at at time zone 'Europe/Rome')::date = v_giorno), 0),
    -- Nullo quando la settimana prima non c'e' stata attivita': uno zero
    -- direbbe «quel sabato non hai venduto niente», che e' un'altra cosa.
    'settimana_prima', case when v_prima.giornata is null then null else
      jsonb_build_object('giornata', v_prima.giornata,
                         'venduto_cents', v_prima.venduto_cents,
                         'incassato_cents', v_prima.incassato_cents,
                         'conti', v_prima.conti,
                         'coperti', v_prima.coperti) end,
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
    -- Il nome e non l'id: il report lo legge una persona. Un conto senza
    -- cameriere (banco, portali) finisce sotto un nome nullo, che l'app mostra
    -- come «Banco e portali» invece di farlo sparire.
    'camerieri', coalesce((
      select jsonb_agg(jsonb_build_object('nome', nome,
                                          'conti', conti,
                                          'coperti', coperti,
                                          'venduto_cents', venduto_cents)
                       order by venduto_cents desc)
      from (select s.name as nome,
                   count(*)::int as conti,
                   coalesce(sum(v.covers), 0)::int as coperti,
                   sum(v.venduto_cents)::bigint as venduto_cents
            from order_sales v left join staff s on s.id = v.waiter_id
            where v.giornata = v_giorno
            group by s.name) per_persona), '[]'::jsonb),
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

-- 3. IL PERIODO, UNA RIGA PER GIORNATA --------------------------------------
--
-- E' il registro dei corrispettivi che il commercialista chiede (§D4): per ogni
-- giornata con attivita', venduto, incassato, conti, coperti, resi e l'incasso
-- diviso per metodo. Le giornate senza movimenti non compaiono: l'app le salta
-- anche nel CSV, perche' una riga di zeri per ogni lunedi' di chiusura non
-- aiuta nessuno.
--
-- Al massimo un anno per chiamata: e' un aggregato, ma un intervallo senza
-- limite e' il modo piu' semplice per far lavorare il database per niente.
create or replace function report_range(p_dal date, p_al date)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('cassa', 'admin') then
    raise exception 'ruolo non autorizzato a leggere i corrispettivi'
      using errcode = '42501';
  end if;
  if p_dal is null or p_al is null or p_al < p_dal then
    raise exception 'periodo non valido' using errcode = '22023';
  end if;
  if p_al - p_dal > 366 then
    raise exception 'periodo oltre un anno' using errcode = '22023';
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'giornata', d.giornata,
             'venduto_cents', d.venduto_cents,
             'incassato_cents', d.incassato_cents,
             'conti', d.conti,
             'coperti', d.coperti,
             'resi_cents', coalesce((select sum(f.total_cents::bigint) from fiscal_documents f
                                     where f.kind = 'reso'
                                       and (f.created_at at time zone 'Europe/Rome')::date = d.giornata), 0),
             -- Un array come in `report_day`, non un oggetto per metodo: le
             -- chiavi di un oggetto passerebbero dalla conversione snake_case
             -- del decoder (`buono_pasto` diventerebbe `buonoPasto`).
             'per_metodo', coalesce((
               select jsonb_agg(jsonb_build_object('metodo', p.method,
                                                   'totale_cents', p.totale_cents,
                                                   'movimenti', p.movimenti)
                                order by p.totale_cents desc)
               from daily_payments p where p.giornata = d.giornata), '[]'::jsonb))
           order by d.giornata)
    from daily_sales d
    where d.giornata between p_dal and p_al), '[]'::jsonb);
end;
$$;
revoke execute on function report_range(date, date) from public, anon;
grant execute on function report_range(date, date) to authenticated;
