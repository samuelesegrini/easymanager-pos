-- Suono e vibrazione, regolabili per postazione.
--
-- Sono preferenze di presentazione, non dati di dominio: nessun importo, nessun
-- dato personale. Stanno su `stations` perche' l'unita' che le possiede e' la
-- postazione fisica -- il KDS della cucina deve poter suonare mentre l'iPhone
-- di sala tace, e viceversa.
alter table stations
  add column sound_enabled   boolean  not null default true,
  add column haptics_enabled boolean  not null default true,
  -- 80 e non 100: e' il valore da cui si alza se serve, invece di quello da cui
  -- tutti scappano al primo turno.
  add column sound_volume    smallint not null default 80
    check (sound_volume between 0 and 100);

-- La RLS su `stations` e' admin-only (00001_core.sql:93). Senza questa funzione
-- una postazione non potrebbe regolare nemmeno il proprio suono, e il locale lo
-- zittirebbe dal volume di sistema dell'iPad -- che spegne anche gli allarmi.
-- La funzione tocca **solo la riga di chi chiama**: e' cio' che la rende sicura
-- da concedere a ogni ruolo.
create or replace function set_my_station_feedback(
  p_sound_enabled   boolean,
  p_haptics_enabled boolean,
  p_sound_volume    smallint
) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if p_sound_volume is null or p_sound_volume < 0 or p_sound_volume > 100 then
    raise exception 'volume fuori scala: %', p_sound_volume;
  end if;

  update stations
     set sound_enabled   = p_sound_enabled,
         haptics_enabled = p_haptics_enabled,
         sound_volume    = p_sound_volume
   where auth_user_id = auth.uid();

  if not found then
    raise exception 'nessuna postazione per questo utente';
  end if;
end $$;

revoke all on function set_my_station_feedback(boolean, boolean, smallint) from public;
grant execute on function set_my_station_feedback(boolean, boolean, smallint) to authenticated;
