-- Correzioni alla 00014_menu_editor, che e' gia' applicata: quello che tocca
-- schema o funzioni non si riscrive in luogo, vive qui.
-- Quattro cose: il registro degli allergeni scartati diventa raggiungibile dal
-- titolare, la normalizzazione degli allergeni diventa provabile, il guardiano
-- della sala diventa fail-closed, il permesso `prezzo_libero` smette di valere
-- per chi non lavora piu' qui.

-- 1. IL REGISTRO DEGLI ALLERGENI SCARTATI --------------------------------------
-- La 00014 prometteva che servisse «perche' il titolare possa ricontrollare i
-- piatti toccati», poi lo chiudeva a chiave: RLS attiva senza policy e
-- `revoke all from anon, authenticated`. Nemmeno service_role aveva la select
-- (le default privileges di Supabase gli lasciano solo TRUNCATE/REFERENCES/
-- TRIGGER). Il dato serve davvero: lo si apre alla sola postazione admin.
-- Mancavano anche una chiave primaria (senza, due scarti identici sullo stesso
-- piatto sono righe indistinguibili: non si possono spuntare una per una) e la
-- data, che e' l'unico modo per sapere a quale migrazione appartiene un record.
alter table menu_allergen_migration_log
  add column id uuid not null default gen_random_uuid();
alter table menu_allergen_migration_log
  add column created_at timestamptz not null default now();
alter table menu_allergen_migration_log
  add constraint menu_allergen_migration_log_pkey primary key (id);

grant select on menu_allergen_migration_log to authenticated, service_role;
create policy admin_read_allergen_log on menu_allergen_migration_log
  for select to authenticated using (station_role() = 'admin');

-- 2. LA NORMALIZZAZIONE DEGLI ALLERGENI, ESTRATTA PER POTERLA PROVARE ----------
-- Stessa identica logica del `case` una-tantum di 00014 (righe 11-51), estratta
-- in funzione per un motivo solo: quel blocco e' l'unico pezzo distruttivo e
-- irripetibile della migrazione, il seed non ha allergeni su nessun piatto e
-- quindi non e' mai stato eseguito su dati veri. Non si puo' rieseguire il
-- blocco, si puo' pero' provare la regola che applicava, ed e' questa.
-- La 00014 non la chiama (ha gia' girato) e nessuno la chiama in produzione:
-- e' documentazione eseguibile, tenuta viva dall'harness.
-- Ritorna null per la stringa vuota: nel blocco originale l'equivalente e' il
-- `where lower(btrim(raw)) <> ''`, che quelle voci le buttava via.
-- Quello che esce di qui e non e' uno dei 14 dell'Allegato II (per esempio
-- 'pinolo') non e' un allergene di legge: nel blocco originale finiva nel
-- registro degli scarti e spariva dal piatto.
create or replace function normalizza_allergene(p_raw text)
returns text language sql immutable
set search_path = public, pg_temp as $$
  select case lower(btrim(p_raw))
    when '' then null
    when 'frutta secca' then 'frutta_a_guscio'
    when 'frutta a guscio' then 'frutta_a_guscio'
    when 'anidride solforosa' then 'solfiti'
    when 'solfiti e anidride solforosa' then 'solfiti'
    when 'noci' then 'frutta_a_guscio'
    when 'arachidi e prodotti a base di arachidi' then 'arachidi'
    else regexp_replace(lower(btrim(p_raw)), '\s+', '_', 'g')
  end;
$$;
-- Una grant in Postgres non restringe: senza questa revoke la funzione
-- resterebbe eseguibile da PUBLIC, quindi anche da anon.
revoke execute on function normalizza_allergene(text) from public, anon, authenticated;

-- 3. SOLO IL COPERTO, PER DAVVERO ----------------------------------------------
-- La versione in 00014 elencava le colonne vietate (id, name, sort): una
-- blacklist e' fail-open, la prima colonna aggiunta a `rooms` da una migrazione
-- futura sarebbe stata scrivibile da sala e cassa senza che niente lo segnalasse.
-- Si rovescia: passa solo se nient'altro che il coperto e' cambiato. Cosi' una
-- colonna nuova nasce protetta, e chi vorra' renderla modificabile dalla sala
-- dovra' dirlo qui esplicitamente.
create or replace function prevent_room_config_change()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
begin
  if station_role() = '' or station_role() = 'admin' then
    return new;
  end if;
  if to_jsonb(new) - 'cover_charge_cents'
       is distinct from to_jsonb(old) - 'cover_charge_cents' then
    raise exception 'solo il coperto e modificabile senza ruolo admin'
      using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke execute on function prevent_room_config_change() from public, anon, authenticated;

-- 4. IL PREZZO LIBERO NON LO AUTORIZZA CHI NON LAVORA PIU' QUI -----------------
-- Corpo integrale della submit_order di 00014 (create or replace non ammette
-- patch parziali) con due sole differenze: `and active` nel controllo del
-- permesso, e il commento che sopra quel controllo diceva il falso.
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
                        'name_override', 'price_override_cents')
    ) then
      raise exception 'campi riga submission non validi' using errcode = '23514';
    end if;
    if jsonb_typeof(input_line->'menu_item_id') <> 'string'
       or jsonb_typeof(input_line->'quantity') <> 'number'
       or (input_line->>'quantity') !~ '^-?[0-9]+$'
       or (input_line ? 'variants'
           and jsonb_typeof(input_line->'variants') <> 'array')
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
  -- perche' l'iPad non e' il posto dove tenere una regola sul denaro. Ma sia
  -- chiaro cosa protegge: l'errore onesto: il cameriere che sfiora il campo
  -- prezzo si sente dire di no. NON la manomissione. Chi ha inviato la comanda
  -- lo dichiara il client (`p_waiter_id`), esattamente come `waiter_id` dal
  -- Piano 3, e ogni postazione puo' leggere da `staff` (id, name, permissions,
  -- active) chi il permesso ce l'ha: un dispositivo manomesso ne manda l'UUID e
  -- passa. Chiudere il buco vuol dire un'identita' firmata dal server
  -- (verify_pin che restituisce un token), lavoro a se' rimandato per scelta al
  -- piano sull'identita' firmata: qui si sarebbe finto di averlo fatto.
  -- `and active`: chi non lavora piu' qui non autorizza piu' niente, e il suo
  -- UUID resta valido per sempre.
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
    insert into order_lines (
      submission_id, order_id, menu_item_id, quantity, variants, note, course,
      name_override, price_override_cents
    ) values (
      p_submission_id,
      result_order_id,
      (input_line->>'menu_item_id')::uuid,
      (input_line->>'quantity')::int,
      coalesce(input_line->'variants', '[]'::jsonb),
      input_line->>'note',
      coalesce((input_line->>'course')::int, 1),
      input_line->>'name_override',
      (input_line->>'price_override_cents')::int
    );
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
