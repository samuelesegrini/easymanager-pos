-- 00047: un tocco sbagliato al passe si annulla.
--
-- Lo stato di una riga poteva gia' tornare indietro (la grant e' sulla colonna,
-- non sul verso), ma i tempi della 00025 si timbrano una volta sola: il tocco
-- sbagliato lasciava un «pronta alle 20:14» mai successo, e quello vero non lo
-- sostituiva piu'. Tornando indietro si cancellano i tempi degli stati lasciati.
--
-- E una portata che la sala non ha ancora chiamato (00046) non si lavora.
create or replace function stamp_line_status()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
begin
  if new.status is not distinct from old.status then
    return new;
  end if;
  if old.fired_at is null then
    raise exception 'portata non ancora chiamata' using errcode = '23514';
  end if;
  if new.status = 'inviata' then
    new.started_at := null;
  end if;
  if new.status in ('inviata', 'in_preparazione') then
    new.ready_at := null;
  end if;
  if new.status <> 'servita' then
    new.served_at := null;
  end if;
  if new.status = 'in_preparazione' and new.started_at is null then
    new.started_at := now();
  end if;
  if new.status = 'pronta' and new.ready_at is null then
    new.ready_at := now();
  end if;
  if new.status = 'servita' and new.served_at is null then
    new.served_at := now();
  end if;
  return new;
end;
$$;
