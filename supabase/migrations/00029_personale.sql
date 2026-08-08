-- Il personale si gestisce dall'app, e il PIN non arriva piu' dal client.
--
-- Oggi assumere un cameriere richiede una query SQL: PersonaleView e' in sola
-- lettura e `StaffRepository` espone il solo `activeStaff()`. Anche licenziarlo
-- — cioe' togliergli il PIN con cui entra in cassa — richiede una query SQL.
--
-- E c'e' un buco che si vede solo guardando le grant per colonna: `authenticated`
-- puo' fare update su **pin_hash**. La policy admin_write_staff limita a chi ha
-- lo station_role admin, quindi non e' una falla aperta a chiunque, ma un hash
-- di password non deve poter arrivare da un client: significherebbe che il PIN
-- viene deciso dove non si puo' controllare com'e' fatto, e che un domani un
-- client scritto male lo scrive in chiaro senza che il database se ne accorga.

-- 1. IL CONFINE: L'HASH NON SI SCRIVE DA FUORI ------------------------------
--
-- L'insert intero sparisce (pin_hash e' not null: senza, un client non
-- potrebbe comunque creare una persona) e l'update resta su tutto tranne
-- l'hash. Chi crea o cambia un PIN passa dalle due funzioni qui sotto.
revoke insert on staff from authenticated;
revoke update on staff from authenticated;
grant update (name, permissions, active) on staff to authenticated;

-- 2. IL PIN SI IMPOSTA, E NON LO VEDE NESSUNO -------------------------------
--
-- security definer con `extensions` nel search_path per risolvere crypt() e
-- gen_salt(), come verify_pin. E `pg_temp` per ultimo: senza, Postgres
-- cercherebbe prima nello schema temporaneo, che e' scrivibile da chiunque.
--
-- La guardia su GET e' la stessa di verify_pin e per la stessa ragione: su
-- PostgREST anche le funzioni volatile rispondono su GET, e un PIN vivo in
-- querystring finirebbe nei log di ogni proxy che sta in mezzo.
create or replace function set_pin(p_staff_id uuid, p_pin text)
returns void language plpgsql security definer volatile
set search_path = public, extensions, pg_temp as $$
begin
  if current_setting('request.method', true) = 'GET' then
    raise exception 'set_pin richiede POST: il PIN non va in querystring'
      using errcode = 'PT405';
  end if;
  if station_role() <> 'admin' then
    raise exception 'solo l''amministrazione cambia i PIN' using errcode = '42501';
  end if;
  -- Quattro cifre e' quello che il tastierino accetta (PinPadModel): un PIN
  -- piu' corto non si potrebbe nemmeno digitare, e uno con lettere non si
  -- potrebbe inserire affatto.
  if p_pin is null or p_pin !~ '^[0-9]{4,}$' then
    raise exception 'il PIN e almeno quattro cifre' using errcode = '23514';
  end if;
  update staff set pin_hash = crypt(p_pin, gen_salt('bf')) where id = p_staff_id;
  if not found then
    raise exception 'persona inesistente' using errcode = '23503';
  end if;
end;
$$;
revoke execute on function set_pin from public, anon;
grant execute on function set_pin to authenticated;

-- 3. ASSUMERE ---------------------------------------------------------------
--
-- Una persona nasce con un PIN: `pin_hash` e' not null, e una persona senza
-- PIN non potrebbe entrare in turno — sarebbe una riga che non serve a niente.
create or replace function create_staff(
  p_name text, p_pin text, p_permissions text[] default '{}'
) returns uuid language plpgsql security definer volatile
set search_path = public, extensions, pg_temp as $$
declare v_id uuid;
begin
  if current_setting('request.method', true) = 'GET' then
    raise exception 'create_staff richiede POST: il PIN non va in querystring'
      using errcode = 'PT405';
  end if;
  if station_role() <> 'admin' then
    raise exception 'solo l''amministrazione assume' using errcode = '42501';
  end if;
  if coalesce(btrim(p_name), '') = '' then
    raise exception 'il nome e obbligatorio' using errcode = '23502';
  end if;
  if p_pin is null or p_pin !~ '^[0-9]{4,}$' then
    raise exception 'il PIN e almeno quattro cifre' using errcode = '23514';
  end if;
  insert into staff (name, pin_hash, permissions)
  values (btrim(p_name), crypt(p_pin, gen_salt('bf')), coalesce(p_permissions, '{}'))
  returning id into v_id;
  return v_id;
end;
$$;
revoke execute on function create_staff from public, anon;
grant execute on function create_staff to authenticated;

-- 4. CHI NON E' PIU' IN FORZA -----------------------------------------------
--
-- Non si cancella: le comande, i pagamenti e i movimenti di magazzino lo
-- citano, e lo storico non si riscrive. `active` a falso lo toglie dalle
-- scelte, e il controllo del permesso `prezzo_libero` lo esclude gia' (la
-- 00015 aggiunse `and active` proprio per questo).
--
-- Sta nell'update per colonna concesso sopra: non serve una funzione.

comment on column staff.active is
  'false per chi non e'' piu'' in forza: resta a database perche'' lo storico lo cita, ma non compare nelle scelte e non autorizza piu'' niente.';
