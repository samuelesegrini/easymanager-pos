-- Incasso di giornata: somma delle righe degli ordini chiusi oggi (fuso locale).
--
-- "Chiuso" = conto battuto e incassato; i tavoli ancora aperti non contano finché
-- non si chiudono. Il fuso è esplicito così "oggi" non slitta a mezzanotte UTC.
--
-- SECURITY DEFINER di proposito: il ruolo `authenticated` non ha SELECT diretta su
-- orders/order_lines (le legge solo via viste e update mirati). La funzione gira coi
-- privilegi del proprietario ma restituisce SOLO un aggregato — un numero, mai le
-- righe — quindi non allarga la superficie di lettura. `search_path` vuoto e nomi
-- schema-qualificati per non farsi dirottare la risoluzione dei nomi.
create or replace function revenue_today(p_tz text default 'Europe/Rome')
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(ol.unit_price_cents::bigint * ol.quantity), 0)::bigint
  from public.orders o
  join public.order_lines ol on ol.order_id = o.id
  where o.status = 'chiuso'
    and (o.closed_at at time zone p_tz)::date = (now() at time zone p_tz)::date;
$$;

grant execute on function revenue_today(text) to authenticated;
