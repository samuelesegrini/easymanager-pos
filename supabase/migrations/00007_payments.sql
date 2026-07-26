-- L'aliquota IVA va congelata sulla riga al momento dell'ordine, come già
-- prezzo/reparto/nome: lo scontrino fiscale la usa e non deve cambiare se il
-- listino cambia dopo. Le righe già esistenti restano a 0 (default): nessun
-- ordine storico è in gioco in questo piano.
alter table order_lines add column vat_rate numeric not null default 0;

-- Rigenera il trigger di snapshot per copiare anche vat_rate dal menu.
create or replace function snapshot_order_line()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
declare
  menu_row menu_items%rowtype;
  selected jsonb;
  matched_delta int;
  delta_total bigint := 0;
  final_price bigint;
begin
  perform 1 from orders where id = new.order_id and status = 'aperto' for share;
  if not found then raise exception 'la comanda non e aperta' using errcode = '23514'; end if;
  select * into menu_row from menu_items where id = new.menu_item_id;
  if not found then raise exception 'piatto inesistente' using errcode = '23503'; end if;
  if menu_row.sold_out then raise exception 'piatto esaurito' using errcode = '23514'; end if;
  if jsonb_typeof(new.variants) <> 'array' then
    raise exception 'variants deve essere un array' using errcode = '23514'; end if;
  if exists (select 1 from jsonb_array_elements(new.variants) value
             group by value having count(*) > 1) then
    raise exception 'variante duplicata' using errcode = '23514'; end if;
  for selected in select value from jsonb_array_elements(new.variants) loop
    if jsonb_typeof(selected) <> 'object' then
      raise exception 'variante malformata' using errcode = '23514'; end if;
    if (select array_agg(key order by key) from jsonb_object_keys(selected) key)
        is distinct from array['name', 'price_delta_cents'] then
      raise exception 'chiavi variante non valide' using errcode = '23514'; end if;
    if jsonb_typeof(selected->'price_delta_cents') <> 'number'
       or coalesce(selected->>'name', '') = '' then
      raise exception 'variante malformata' using errcode = '23514'; end if;
    select (allowed->>'price_delta_cents')::int into matched_delta
      from jsonb_array_elements(menu_row.variants) allowed
      where allowed->>'name' = selected->>'name'
        and (allowed->>'price_delta_cents')::int = (selected->>'price_delta_cents')::int
      limit 1;
    if not found then raise exception 'variante non presente nel menu' using errcode = '23514'; end if;
    delta_total := delta_total + matched_delta;
  end loop;
  final_price := menu_row.price_cents::bigint + delta_total;
  if final_price < 0 or final_price > 2147483647 then
    raise exception 'prezzo finale fuori intervallo' using errcode = '22003'; end if;
  new.item_name := menu_row.name;
  new.unit_price_cents := final_price::int;
  new.department := menu_row.department;
  new.vat_rate := menu_row.vat_rate;
  return new;
end;
$$;

-- Estende il guardiano di immutabilità dello snapshot al nuovo campo.
create or replace function prevent_order_line_snapshot_change()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
begin
  if old.item_name is distinct from new.item_name
     or old.unit_price_cents is distinct from new.unit_price_cents
     or old.department is distinct from new.department
     or old.vat_rate is distinct from new.vat_rate then
    raise exception 'i campi snapshot non sono modificabili' using errcode = '23514';
  end if;
  return new;
end;
$$;

-- N pagamenti per ordine (split e misti). Metodo secondo lo schema §5.
create table payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references orders (id) on delete cascade,
  method text not null check (method in ('contanti','pos','altro')),
  amount_cents int not null check (amount_cents > 0),
  pos_reference text,
  fiscal_document text,
  customer_id uuid,               -- loyalty (Piano 7); nullo per ora
  staff_id uuid references staff (id),
  created_at timestamptz not null default now()
);
create index payments_by_order on payments (order_id);

alter table payments enable row level security;
grant select on payments to authenticated;
revoke insert, update, delete on payments from anon, authenticated;
revoke truncate, trigger, references on payments from anon, authenticated;
create policy read_payments on payments for select to authenticated using (true);

-- Registra un pagamento e chiude l'ordine quando è saldato. Security definer:
-- la scrittura passa solo di qui, mai un insert diretto (come orders/order_lines).
create or replace function record_payment(
  p_order_id uuid, p_method text, p_amount_cents int,
  p_pos_reference text, p_fiscal_document text, p_staff_id uuid, p_customer_id uuid
) returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_payment uuid;
  v_total bigint;
  v_paid bigint;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato a incassare' using errcode = '42501';
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 then
    raise exception 'importo non valido' using errcode = '23514';
  end if;
  -- Blocca l'ordine: serializza incassi concorrenti sullo stesso conto.
  perform 1 from orders where id = p_order_id and status = 'aperto' for update;
  if not found then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;

  insert into payments (order_id, method, amount_cents, pos_reference,
                        fiscal_document, staff_id, customer_id)
    values (p_order_id, p_method, p_amount_cents, p_pos_reference,
            p_fiscal_document, p_staff_id, p_customer_id)
    returning id into v_payment;

  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_total
    from order_lines where order_id = p_order_id;
  select coalesce(sum(amount_cents::bigint), 0) into v_paid
    from payments where order_id = p_order_id;

  if v_paid >= v_total then
    update orders set status = 'chiuso', closed_at = now() where id = p_order_id;
  end if;
  return v_payment;
end;
$$;
revoke execute on function record_payment(uuid,text,int,text,text,uuid,uuid) from public, anon;
grant execute on function record_payment(uuid,text,int,text,text,uuid,uuid) to authenticated;

-- Timbra il numero di documento fiscale sull'ultimo pagamento dell'ordine,
-- dopo che la RT lo ha assegnato (l'ordine può già essere chiuso).
create or replace function stamp_fiscal_document(p_order_id uuid, p_document text)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  update payments set fiscal_document = p_document
   where id = (select id from payments where order_id = p_order_id
               order by created_at desc limit 1);
end;
$$;
revoke execute on function stamp_fiscal_document(uuid,text) from public, anon;
grant execute on function stamp_fiscal_document(uuid,text) to authenticated;
