-- Le rifiniture che sbloccano il venduto (Piano 17).
--
-- Quattro punti dell'audit del 6 agosto, ognuno piccolo e ognuno con un costo
-- vero per il titolare:
--   1. §D1 — l'asporto preso al banco paga i prezzi della sala;
--   2. §D2 — le prenotazioni non hanno capienza, e non si legano al cliente;
--   3. §A6 — il menu' dei portali non si mappa, e un ordine fallito resta perso;
--   4. §D5 — il vincolo su `price_list_items` c'e' gia' (chiave primaria dalla
--      00018): qui non serve niente, lo dice la roadmap.
-- Il quinto (§E1, il topic realtime univoco) e' gia' nel codice di EMCore.

-- 1. L'ASPORTO AL BANCO -----------------------------------------------------
--
-- `open_order` nasce `sala` e resta cosi' (la sua firma la chiamano la coda
-- delle comande e l'app). Il canale si cambia dopo, su un conto appena aperto
-- e ancora vuoto: le righe congelano il prezzo quando entrano (00018), quindi
-- cambiare canale a conto battuto lascerebbe righe a un prezzo e il resto a un
-- altro. Il listino si risolve per il canale nuovo, e l'asporto non ha coperto.
create or replace function set_order_channel(p_order_id uuid, p_channel text)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_status text; v_listino uuid;
begin
  if station_role() not in ('sala', 'cassa', 'admin') then
    raise exception 'ruolo non autorizzato a cambiare canale' using errcode = '42501';
  end if;
  if p_channel not in ('sala', 'asporto') then
    -- `delivery` lo apre solo l'import dei portali.
    raise exception 'canale non valido' using errcode = '23514';
  end if;

  select status into v_status from orders where id = p_order_id for update;
  if not found or v_status <> 'aperto' then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;
  if exists (select 1 from order_lines where order_id = p_order_id) then
    raise exception 'il canale si sceglie prima di battere' using errcode = '23514';
  end if;

  v_listino := resolve_price_list(p_channel, now());
  update orders o
     set channel = p_channel,
         price_list_id = v_listino,
         cover_charge_cents = case when p_channel = 'sala'
           then coalesce((select r.cover_charge_cents from tables t
                            join rooms r on r.id = t.room_id
                           where t.id = o.table_id), 0)
           else 0 end
   where o.id = p_order_id;
  return v_listino;
end;
$$;
revoke execute on function set_order_channel(uuid, text) from public, anon;
grant execute on function set_order_channel(uuid, text) to authenticated;

-- 2. LE PRENOTAZIONI --------------------------------------------------------

-- 2a. La capienza. Una riga sola; `null` vuol dire «nessun limite», che e' il
-- comportamento di prima: un locale che non la imposta non si accorge di
-- niente.
create table reservation_settings (
  id boolean primary key default true check (id),
  max_covers int check (max_covers is null or max_covers > 0)
);
insert into reservation_settings default values;

alter table reservation_settings enable row level security;
revoke all on table reservation_settings from anon, authenticated;
grant select on reservation_settings to authenticated;
grant update (max_covers) on reservation_settings to authenticated;
create policy read_reservation_settings on reservation_settings for select
  to authenticated using (true);
create policy admin_reservation_settings on reservation_settings for update
  to authenticated using (station_role() = 'admin') with check (station_role() = 'admin');

-- Il massimo di coperti presenti insieme in un intervallo, contando le
-- prenotazioni ancora vive. Il picco si trova su un inizio: o quello
-- dell'intervallo, o quello di una prenotazione che ci cade dentro.
create or replace function reservation_peak_covers(
  p_starts_at timestamptz, p_ends_at timestamptz, p_exclude uuid default null)
returns int language sql stable security definer
set search_path = public, pg_temp as $$
  select coalesce(max(presenti), 0)::int from (
    select (select coalesce(sum(r.covers), 0)
              from reservations r
             where r.status in ('attesa', 'confermata', 'arrivata')
               and r.id is distinct from p_exclude
               and r.starts_at <= t.istante and r.ends_at > t.istante) as presenti
      from (select p_starts_at as istante
            union
            select starts_at from reservations
             where starts_at > p_starts_at and starts_at < p_ends_at
               and status in ('attesa', 'confermata', 'arrivata')) t
  ) picchi
$$;
revoke execute on function reservation_peak_covers(timestamptz, timestamptz, uuid) from public, anon;
grant execute on function reservation_peak_covers(timestamptz, timestamptz, uuid) to authenticated;

-- Il corpo collaudato della 00009 va in `interno`; al suo posto, con la stessa
-- firma, il controllo di capienza. Rifiuta con `EMCAP`, un codice suo: l'app
-- lo riconosce e lo dice in italiano, mentre un `23514` generico si confonde
-- con un nome vuoto.
--
-- Le prenotazioni dei portali NON passano di qui: il portale le ha gia'
-- confermate al cliente, e rifiutarle significherebbe perderle. Entrano, e
-- l'agenda le mostra.
alter function public.save_reservation(uuid, text, text, timestamptz, timestamptz, int, uuid, text, uuid)
  set schema interno;

create or replace function save_reservation(
  p_id uuid, p_customer_name text, p_phone text,
  p_starts_at timestamptz, p_ends_at timestamptz, p_covers int,
  p_table_id uuid, p_note text, p_customer_id uuid
) returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_max int; v_picco int;
begin
  select max_covers into v_max from reservation_settings;
  if v_max is not null and p_starts_at is not null and p_ends_at > p_starts_at
     and coalesce(p_covers, 0) > 0 then
    -- Serializza due prenotazioni concorrenti: senza, due casse potrebbero
    -- riempire insieme gli ultimi posti.
    perform pg_advisory_xact_lock(hashtext('reservation_capacity'));
    v_picco := reservation_peak_covers(p_starts_at, p_ends_at, p_id);
    if v_picco + p_covers > v_max then
      raise exception 'capienza superata: % coperti su %', v_picco + p_covers, v_max
        using errcode = 'EMCAP';
    end if;
  end if;
  return interno.save_reservation(p_id, p_customer_name, p_phone, p_starts_at,
    p_ends_at, p_covers, p_table_id, p_note, p_customer_id);
end;
$$;
revoke execute on function save_reservation(uuid, text, text, timestamptz, timestamptz, int, uuid, text, uuid)
  from public, anon;
grant execute on function save_reservation(uuid, text, text, timestamptz, timestamptz, int, uuid, text, uuid)
  to authenticated;

-- 2b. Il legame col cliente. L'editor non ha mai passato `customer_id`
-- (ReservationEditor, audit §D2), e i portali non lo conoscono. Il telefono
-- si': se coincide con il contatto di un solo cliente, la prenotazione si lega
-- a lui. Un trigger e non le due RPC, cosi' vale per l'agenda e per i portali.
-- Si confrontano le sole cifre, con le ultime nove: «+39 333 123 4567» e
-- «3331234567» sono lo stesso numero.
create or replace function interno.cifre_telefono(p text)
returns text language sql immutable as $$
  select right(regexp_replace(coalesce(p, ''), '\D', '', 'g'), 9)
$$;

create or replace function interno.lega_cliente_prenotazione()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_cifre text := interno.cifre_telefono(new.phone); v_cliente uuid;
begin
  if new.customer_id is null and length(v_cifre) = 9 then
    select id into v_cliente from customers
     where interno.cifre_telefono(contact) = v_cifre;
    -- Due clienti con lo stesso numero: meglio nessun legame che quello
    -- sbagliato.
    if found and (select count(*) from customers
                   where interno.cifre_telefono(contact) = v_cifre) = 1 then
      new.customer_id := v_cliente;
    end if;
  end if;
  return new;
end;
$$;
create trigger reservations_link_customer before insert or update of phone, customer_id
  on reservations for each row execute function interno.lega_cliente_prenotazione();

-- 3. I PORTALI --------------------------------------------------------------

-- 3a. Ogni evento tiene la richiesta d'import gia' tradotta dal payload: e' cio'
-- che permette di riprovarlo dall'app, senza che il portale lo rimandi e senza
-- riscrivere in SQL il parsing che sta nella Edge Function.
alter table webhook_events add column import_request jsonb;
alter table webhook_events add column attempts int not null default 0;

-- 3b. I corpi degli import, senza il controllo sul servizio: li chiamano sia
-- le RPC pubbliche (che il controllo lo fanno) sia il riprova dell'admin.
-- Sono quelli della 00018 e della 00011, identici.
create or replace function interno.importa_ordine(
  p_source text, p_external_ref text, p_channel text, p_covers int,
  p_customer_name text, p_lines jsonb
) returns uuid language plpgsql security definer
set search_path = public, extensions, pg_temp as $$
declare
  v_order uuid;
  v_submission uuid;
  v_line jsonb;
  v_item uuid;
begin
  if p_channel not in ('asporto','delivery') then
    raise exception 'canale esterno non valido' using errcode = '23514';
  end if;
  if coalesce(p_external_ref, '') = '' then
    raise exception 'riferimento esterno mancante' using errcode = '23502';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_source || ':' || p_external_ref, 0));

  select id into v_order from orders
   where external_source = p_source and external_ref = p_external_ref;
  if found then
    return v_order;
  end if;

  insert into orders (table_id, channel, covers, status, external_source, external_ref,
                      price_list_id)
    values (null, p_channel, greatest(coalesce(p_covers, 1), 1), 'aperto',
            p_source, p_external_ref, resolve_price_list(p_channel, now()))
    returning id into v_order;

  v_submission := gen_random_uuid();
  insert into order_submissions (id, order_id) values (v_submission, v_order);

  for v_line in select value from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) loop
    select menu_item_id into v_item from external_menu_map
     where source = p_source and external_ref = v_line->>'external_item_ref';
    if not found then
      raise exception 'piatto esterno non mappato: %', v_line->>'external_item_ref'
        using errcode = '23503';
    end if;
    insert into order_lines (submission_id, order_id, menu_item_id, quantity, variants, note, course)
      values (v_submission, v_order, v_item,
              greatest(coalesce((v_line->>'quantity')::int, 1), 1),
              coalesce(v_line->'variants', '[]'::jsonb),
              v_line->>'note',
              coalesce((v_line->>'course')::int, 1));
  end loop;

  return v_order;
end;
$$;

create or replace function interno.importa_prenotazione(
  p_source text, p_external_ref text, p_name text, p_phone text,
  p_starts_at timestamptz, p_ends_at timestamptz, p_covers int, p_note text
) returns uuid language plpgsql security definer
set search_path = public, extensions, pg_temp as $$
declare v_id uuid;
begin
  if coalesce(p_external_ref, '') = '' then
    raise exception 'riferimento esterno mancante' using errcode = '23502';
  end if;
  if p_ends_at <= p_starts_at then
    raise exception 'orario di fine non valido' using errcode = '23514';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_source || ':' || p_external_ref, 0));

  select id into v_id from reservations
   where external_source = p_source and external_ref = p_external_ref;
  if found then
    return v_id;
  end if;

  insert into reservations (customer_name, phone, starts_at, ends_at, covers,
                            table_id, status, note, external_source, external_ref)
    values (coalesce(nullif(trim(p_name), ''), 'Prenotazione ' || p_source),
            p_phone, p_starts_at, p_ends_at, greatest(coalesce(p_covers, 1), 1),
            null, 'confermata', p_note, p_source, p_external_ref)
    returning id into v_id;
  return v_id;
end;
$$;

create or replace function import_external_order(
  p_source text, p_external_ref text, p_channel text, p_covers int,
  p_customer_name text, p_lines jsonb
) returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'import consentito solo al servizio' using errcode = '42501';
  end if;
  return interno.importa_ordine(p_source, p_external_ref, p_channel, p_covers,
                                p_customer_name, p_lines);
end;
$$;

create or replace function import_external_reservation(
  p_source text, p_external_ref text, p_name text, p_phone text,
  p_starts_at timestamptz, p_ends_at timestamptz, p_covers int, p_note text
) returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'import consentito solo al servizio' using errcode = '42501';
  end if;
  return interno.importa_prenotazione(p_source, p_external_ref, p_name, p_phone,
                                      p_starts_at, p_ends_at, p_covers, p_note);
end;
$$;

-- 3c. Riprovare un evento fallito, dall'app. Non solleva: l'esito torna come
-- dato e resta scritto sull'evento, cosi' un secondo fallimento non cancella
-- il primo tentativo dal diario.
create or replace function retry_webhook_event(p_event_id uuid)
returns jsonb language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_evento webhook_events%rowtype;
  v_args jsonb;
  v_id uuid;
  v_errore text;
begin
  if station_role() <> 'admin' then
    raise exception 'solo il titolare riprova un evento' using errcode = '42501';
  end if;
  select * into v_evento from webhook_events where id = p_event_id for update;
  if not found then
    raise exception 'evento inesistente' using errcode = '23503';
  end if;
  if v_evento.import_request is null then
    raise exception 'evento senza richiesta registrata: va reinviato dal portale'
      using errcode = '23514';
  end if;

  v_args := v_evento.import_request;
  begin
    if v_evento.kind = 'order.created' then
      v_id := interno.importa_ordine(v_args->>'p_source', v_args->>'p_external_ref',
        v_args->>'p_channel', (v_args->>'p_covers')::int, v_args->>'p_customer_name',
        v_args->'p_lines');
    elsif v_evento.kind = 'reservation.created' then
      v_id := interno.importa_prenotazione(v_args->>'p_source', v_args->>'p_external_ref',
        v_args->>'p_name', v_args->>'p_phone', (v_args->>'p_starts_at')::timestamptz,
        (v_args->>'p_ends_at')::timestamptz, (v_args->>'p_covers')::int, v_args->>'p_note');
    else
      raise exception 'tipo di evento non riprovabile: %', v_evento.kind using errcode = '23514';
    end if;
  exception when others then
    v_errore := sqlerrm;
  end;

  update webhook_events
     set attempts = attempts + 1,
         processed_at = now(),
         error = v_errore
   where id = p_event_id;
  return jsonb_build_object('ok', v_errore is null, 'id', v_id, 'error', v_errore);
end;
$$;
revoke execute on function retry_webhook_event(uuid) from public, anon;
grant execute on function retry_webhook_event(uuid) to authenticated;

-- 3d. Cosa resta da mappare: i codici dei portali che hanno fatto fallire un
-- ordine e che la mappa ancora non conosce, con il nome che il portale usa
-- (se lo manda) e quanti ordini stanno aspettando.
create view external_items_to_map with (security_invoker = true) as
select e.source,
       riga->>'external_item_ref'   as external_ref,
       max(riga->>'external_item_name') as external_name,
       count(distinct e.id)::int     as eventi,
       max(e.received_at)            as ultimo
  from webhook_events e
  cross join lateral jsonb_array_elements(coalesce(e.import_request->'p_lines', '[]'::jsonb)) riga
 where e.kind = 'order.created' and e.error is not null
   and not exists (select 1 from external_menu_map m
                    where m.source = e.source
                      and m.external_ref = riga->>'external_item_ref')
 group by 1, 2;
grant select on external_items_to_map to authenticated;
revoke all on table external_items_to_map from anon;

revoke execute on function import_external_order(text,text,text,int,text,jsonb)
  from public, anon, authenticated;
grant execute on function import_external_order(text,text,text,int,text,jsonb) to service_role;
revoke execute on function import_external_reservation(text,text,text,text,timestamptz,timestamptz,int,text)
  from public, anon, authenticated;
grant execute on function import_external_reservation(text,text,text,text,timestamptz,timestamptz,int,text)
  to service_role;
revoke all on all functions in schema interno from public, anon, authenticated;
