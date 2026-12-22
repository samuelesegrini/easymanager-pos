-- La prima nota di cassa e la quadratura della sera (0.5).
--
-- Un cassetto solo, una sessione alla volta: si apre contando il fondo, si
-- chiude contando quello che c'e'. In mezzo, ogni euro che entra o esce dal
-- cassetto senza essere un incasso e' un movimento con un motivo e un nome.
create table cash_sessions (
  id uuid primary key default gen_random_uuid(),
  opened_at timestamptz not null default now(),
  opened_by uuid references staff (id),
  float_cents int not null check (float_cents >= 0),
  closed_at timestamptz,
  closed_by uuid references staff (id),
  -- Congelati alla chiusura: una quadratura firmata non cambia se domani si
  -- corregge un conto di ieri.
  expected_cash_cents bigint,
  counted_cash_cents bigint check (counted_cash_cents >= 0),
  expected_pos_cents bigint,
  counted_pos_cents bigint check (counted_pos_cents >= 0),
  expected_fiscal_cents bigint,
  counted_fiscal_cents bigint check (counted_fiscal_cents >= 0),
  z_number text,
  note text,
  check (closed_at is null or (counted_cash_cents is not null and expected_cash_cents is not null))
);
create unique index cash_sessions_one_open on cash_sessions ((true)) where closed_at is null;
create index cash_sessions_by_time on cash_sessions (opened_at desc);

create table cash_movements (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references cash_sessions (id),
  kind text not null check (kind in ('versamento', 'prelievo')),
  amount_cents int not null check (amount_cents > 0),
  reason text not null check (btrim(reason) <> ''),
  staff_id uuid references staff (id),
  created_at timestamptz not null default now()
);
create index cash_movements_by_session on cash_movements (session_id, created_at);

-- Quanto dovrebbe esserci nel cassetto lo sa chi sta alla cassa, non la sala.
alter table cash_sessions enable row level security;
alter table cash_movements enable row level security;
revoke all on table cash_sessions, cash_movements from anon, authenticated;
grant select on cash_sessions, cash_movements to authenticated;
create policy cashier_reads_cash_sessions on cash_sessions for select to authenticated
  using (station_role() in ('cassa', 'admin'));
create policy cashier_reads_cash_movements on cash_movements for select to authenticated
  using (station_role() in ('cassa', 'admin'));

-- I conti di una sessione, fra l'apertura e la chiusura (o adesso).
--
--   contante  = fondo + incassi in contanti - rimborsi in contanti
--               + versamenti - prelievi;
--   POS       = incassi con carta - rimborsi su carta;
--   fiscale   = scontrini - resi: quello che deve dire la chiusura Z. Le vendite
--               in emergenza non sono passate dalla RT e stanno a parte.
create or replace function interno.conti_di_cassa(p_id uuid)
returns jsonb language sql stable security definer
set search_path = public, pg_temp as $$
  with s as (
    select id, float_cents, opened_at, coalesce(closed_at, 'infinity'::timestamptz) as fine
      from cash_sessions where id = p_id
  ), v as (
    select s.float_cents::bigint as fondo,
      (select coalesce(sum(p.amount_cents::bigint), 0) from payments p
        where p.method = 'contanti' and p.created_at >= s.opened_at and p.created_at < s.fine) as contanti,
      (select coalesce(sum(p.amount_cents::bigint), 0) from payments p
        where p.method = 'pos' and p.created_at >= s.opened_at and p.created_at < s.fine) as pos,
      (select coalesce(sum(d.total_cents::bigint), 0) from fiscal_documents d
        where d.kind = 'reso' and coalesce(d.refund_method, 'contanti') = 'contanti'
          and d.created_at >= s.opened_at and d.created_at < s.fine) as resi_contanti,
      (select coalesce(sum(d.total_cents::bigint), 0) from fiscal_documents d
        where d.kind = 'reso' and d.refund_method = 'pos'
          and d.created_at >= s.opened_at and d.created_at < s.fine) as resi_pos,
      (select coalesce(sum(m.amount_cents::bigint), 0) from cash_movements m
        where m.session_id = s.id and m.kind = 'versamento') as versamenti,
      (select coalesce(sum(m.amount_cents::bigint), 0) from cash_movements m
        where m.session_id = s.id and m.kind = 'prelievo') as prelievi,
      (select coalesce(sum(d.total_cents::bigint), 0) from fiscal_documents d
        where d.kind = 'scontrino'
          and d.created_at >= s.opened_at and d.created_at < s.fine) as scontrini,
      (select coalesce(sum(d.total_cents::bigint), 0) from fiscal_documents d
        where d.kind = 'emergenza'
          and d.created_at >= s.opened_at and d.created_at < s.fine) as emergenza,
      (select count(*) from pos_attempts a where a.status in ('in_corso', 'incerto')) as pos_da_verificare
      from s
  )
  select jsonb_build_object(
    'fondo_cents', fondo, 'contanti_cents', contanti, 'resi_contanti_cents', resi_contanti,
    'versamenti_cents', versamenti, 'prelievi_cents', prelievi,
    'contante_atteso_cents', fondo + contanti - resi_contanti + versamenti - prelievi,
    'pos_atteso_cents', pos - resi_pos,
    'fiscale_atteso_cents', scontrini - resi_contanti - resi_pos,
    'emergenza_cents', emergenza, 'pos_da_verificare', pos_da_verificare)
  from v
$$;
revoke all on function interno.conti_di_cassa(uuid) from public, anon, authenticated;

create or replace function interno.cassiere_alla_cassa()
returns uuid language plpgsql stable security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('cassa', 'admin') then
    raise exception 'la prima nota si tiene dalla cassa' using errcode = '42501';
  end if;
  return interno.chi_agisce('cassiere', null);
end;
$$;
revoke all on function interno.cassiere_alla_cassa() from public, anon, authenticated;

create or replace function open_cash_session(p_float_cents int)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid; v_id uuid;
begin
  v_staff := interno.cassiere_alla_cassa();
  insert into cash_sessions (opened_by, float_cents) values (v_staff, p_float_cents)
    returning id into v_id;
  perform interno.registra('cassa_aperta', v_staff, null, p_float_cents,
                           jsonb_build_object('sessione', v_id));
  return v_id;
end;
$$;

create or replace function record_cash_movement(p_kind text, p_amount_cents int, p_reason text)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid; v_sessione uuid; v_id uuid;
begin
  v_staff := interno.cassiere_alla_cassa();
  select id into v_sessione from cash_sessions where closed_at is null for share;
  if not found then
    raise exception 'la cassa non e aperta' using errcode = '23514';
  end if;
  insert into cash_movements (session_id, kind, amount_cents, reason, staff_id)
    values (v_sessione, p_kind, p_amount_cents, coalesce(p_reason, ''), v_staff)
    returning id into v_id;
  perform interno.registra('movimento_cassa', v_staff, null, p_amount_cents,
    jsonb_build_object('tipo', p_kind, 'motivo', btrim(p_reason)));
  return v_id;
end;
$$;

-- I numeri della sessione aperta; `null` se la cassa e' chiusa.
create or replace function cash_session_totals()
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp as $$
declare v_id uuid;
begin
  if station_role() not in ('cassa', 'admin') then
    raise exception 'la prima nota si legge dalla cassa' using errcode = '42501';
  end if;
  select id into v_id from cash_sessions where closed_at is null;
  if not found then return null; end if;
  return interno.conti_di_cassa(v_id);
end;
$$;

-- La quadratura: congela quanto ci si aspettava accanto a quanto si e' contato.
-- Con un pagamento con carta ancora da verificare non si chiude: il totale del
-- POS sarebbe sbagliato di quella cifra, e nessuno saprebbe perche'.
create or replace function close_cash_session(
  p_id uuid, p_counted_cash_cents bigint, p_counted_pos_cents bigint,
  p_counted_fiscal_cents bigint, p_z_number text, p_note text)
returns jsonb language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_staff uuid; v_ora timestamptz; v_conti jsonb; v_s cash_sessions;
begin
  v_staff := interno.cassiere_alla_cassa();
  if p_counted_cash_cents is null then
    raise exception 'serve il contante contato' using errcode = '23514';
  end if;
  select * into v_s from cash_sessions where id = p_id for update;
  if not found or v_s.closed_at is not null then
    raise exception 'la cassa e gia chiusa' using errcode = '23514';
  end if;
  v_conti := interno.conti_di_cassa(p_id);
  if (v_conti->>'pos_da_verificare')::int > 0 then
    raise exception 'c''e un pagamento con carta da verificare' using errcode = '55006';
  end if;
  v_ora := now();
  update cash_sessions
     set closed_at = v_ora, closed_by = v_staff,
         expected_cash_cents = (v_conti->>'contante_atteso_cents')::bigint,
         counted_cash_cents = p_counted_cash_cents,
         expected_pos_cents = (v_conti->>'pos_atteso_cents')::bigint,
         counted_pos_cents = p_counted_pos_cents,
         expected_fiscal_cents = (v_conti->>'fiscale_atteso_cents')::bigint,
         counted_fiscal_cents = p_counted_fiscal_cents,
         z_number = nullif(btrim(coalesce(p_z_number, '')), ''),
         note = nullif(btrim(coalesce(p_note, '')), '')
   where id = p_id;
  perform interno.registra('cassa_chiusa', v_staff, null, p_counted_cash_cents,
    jsonb_build_object('sessione', p_id,
      'differenza_contante_cents', p_counted_cash_cents - (v_conti->>'contante_atteso_cents')::bigint));
  return v_conti;
end;
$$;

-- Il cassetto aperto dall'app senza un incasso: chi e quando. L'apertura la fa
-- la stampante; qui resta la traccia.
create or replace function log_drawer_opening(p_reason text)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  perform interno.registra('cassetto', interno.cassiere_alla_cassa(), null, null,
    jsonb_build_object('motivo', nullif(btrim(coalesce(p_reason, '')), '')));
end;
$$;

revoke execute on function open_cash_session(int) from public, anon;
revoke execute on function record_cash_movement(text, int, text) from public, anon;
revoke execute on function cash_session_totals() from public, anon;
revoke execute on function close_cash_session(uuid, bigint, bigint, bigint, text, text) from public, anon;
revoke execute on function log_drawer_opening(text) from public, anon;
grant execute on function open_cash_session(int) to authenticated;
grant execute on function record_cash_movement(text, int, text) to authenticated;
grant execute on function cash_session_totals() to authenticated;
grant execute on function close_cash_session(uuid, bigint, bigint, bigint, text, text) to authenticated;
grant execute on function log_drawer_opening(text) to authenticated;
