-- 00048: la disdetta di una prenotazione.
--
-- Chi telefonava per disdire si poteva segnare solo come `no_show`, cioe' come
-- chi non si e' presentato. `disdetta` libera il tavolo e la capienza allo
-- stesso modo (vincolo, picco e mappa contano solo gli stati vivi) senza dare
-- al cliente un'assenza che non ha fatto.
alter table reservations drop constraint reservations_status_check;
alter table reservations add constraint reservations_status_check
  check (status in ('attesa', 'confermata', 'arrivata', 'no_show', 'disdetta'));

-- Corpo di 00009 con la disdetta e due regole che prima mancavano: chi e' gia'
-- a tavola non disdice, e una prenotazione che torna viva ripassa dalla
-- capienza (il tavolo lo ricontrolla gia' il vincolo).
create or replace function set_reservation_status(p_id uuid, p_status text)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_riga reservations;
  v_max int;
  v_picco int;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  if p_status is null
     or p_status not in ('attesa','confermata','arrivata','no_show','disdetta') then
    raise exception 'stato non valido' using errcode = '23514';
  end if;
  -- Lo stesso lock di save_reservation, e preso prima della riga come fa lei.
  perform pg_advisory_xact_lock(hashtext('reservation_capacity'));
  select * into v_riga from reservations where id = p_id for update;
  if not found then
    raise exception 'prenotazione inesistente' using errcode = '23503';
  end if;
  if p_status = 'disdetta' and v_riga.status = 'arrivata' then
    raise exception 'il cliente e gia arrivato' using errcode = '23514';
  end if;
  if v_riga.status in ('no_show', 'disdetta') and p_status not in ('no_show', 'disdetta') then
    select max_covers into v_max from reservation_settings;
    v_picco := reservation_peak_covers(v_riga.starts_at, v_riga.ends_at, p_id);
    if v_max is not null and v_picco + v_riga.covers > v_max then
      raise exception 'capienza superata: % coperti su %', v_picco + v_riga.covers, v_max
        using errcode = 'EMCAP';
    end if;
  end if;
  update reservations set status = p_status where id = p_id;
end;
$$;
