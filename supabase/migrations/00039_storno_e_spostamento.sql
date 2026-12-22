-- 00039: stornare una riga, spostare un tavolo, unire due conti.
--
-- Fin qui un piatto battuto per sbaglio si toglieva solo annullando il conto
-- intero, e chi cambiava tavolo costringeva a ribattere tutto. Le tre RPC
-- seguono la regola della 00036: decide la persona del turno, non il client, e
-- ogni gesto resta nel registro.
alter table action_log drop constraint action_log_action_check;
alter table action_log add constraint action_log_action_check check (action in (
  'turno_aperto', 'turno_chiuso', 'pin_errato', 'annullamento', 'sconto',
  'reso', 'prezzo_libero', 'cambio_listino', 'riscatto_punti', 'sospeso',
  'storno', 'spostamento', 'unione'));

-- 1. LO STORNO ---------------------------------------------------------------
--
-- La riga si riduce, o sparisce se si storna tutta. Non nasce uno stato
-- «stornata» perche' il totale di un conto e' una somma di righe scritta in una
-- decina di posti (incasso, sospeso, sconto, report...): basterebbe
-- dimenticarne uno per far pagare un piatto tolto. Cosa c'era, quanto valeva,
-- a che punto era e perche' e' stato tolto resta in `action_log`, immutabile.
--
-- Il magazzino: un piatto ancora `inviata` non e' stato cucinato, e gli
-- ingredienti tornano con un movimento di rettifica. Uno gia' in lavorazione
-- e' merce consumata: lo scarico resta, perche' e' quello che e' successo.
create function void_order_line(p_line_id uuid, p_quantity int, p_reason text)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_staff uuid;
  v_order orders;
  v_line order_lines;
  v_restano int;
  v_totale bigint;
  v_pagato bigint;
  v_motivo text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if station_role() not in ('sala', 'cassa', 'admin') then
    raise exception 'ruolo non autorizzato a stornare' using errcode = '42501';
  end if;
  v_staff := interno.chi_agisce('annulla_conto', null);
  if v_motivo is null then
    raise exception 'lo storno vuole un motivo' using errcode = '23514';
  end if;

  -- Prima l'ordine e poi la riga, come fanno incasso e invio: stesso ordine di
  -- lock, nessun abbraccio mortale. L'ordine si rilegge dopo il lock, perche'
  -- un'unione concorrente puo' avere spostato la riga.
  select o.* into v_order from orders o
    join order_lines l on l.order_id = o.id
   where l.id = p_line_id for update of o;
  if not found or v_order.status <> 'aperto' then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;
  select * into v_line from order_lines
   where id = p_line_id and order_id = v_order.id for update;
  if not found then
    raise exception 'riga non piu su questo conto' using errcode = '23514';
  end if;
  if v_line.parent_line_id is not null then
    raise exception 'si storna il menu intero, non una sua scelta' using errcode = '23514';
  end if;
  if p_quantity is null or p_quantity < 1 or p_quantity > v_line.quantity then
    raise exception 'quantita da stornare non valida' using errcode = '23514';
  end if;

  -- Il conto che resta deve reggere lo sconto e superare quanto gia' preso:
  -- sotto, sarebbe denaro da restituire, cioe' un reso.
  select coalesce(sum(unit_price_cents::bigint * quantity), 0)
         - v_line.unit_price_cents::bigint * p_quantity
         + v_order.covers::bigint * v_order.cover_charge_cents
         - v_order.discount_cents
    into v_totale from order_lines where order_id = v_order.id;
  if v_totale < 0 then
    raise exception 'lo sconto supera il conto che resta: togli prima lo sconto'
      using errcode = '23514';
  end if;
  select coalesce(sum(amount_cents::bigint), 0) into v_pagato
    from payments where order_id = v_order.id;
  if v_pagato > 0 and v_totale <= v_pagato then
    raise exception 'il conto e gia incassato: si fa un reso' using errcode = '23514';
  end if;

  v_restano := v_line.quantity - p_quantity;

  -- Quello che la riga (e le scelte di un menu') ha ancora scaricato, in
  -- proporzione a quanto se ne toglie.
  insert into stock_movements (product_id, quantity, kind, order_line_id, staff_id)
  select m.product_id, -sum(m.quantity) * p_quantity / v_line.quantity,
         'rettifica', m.order_line_id, v_staff
    from stock_movements m join order_lines l on l.id = m.order_line_id
   where (l.id = p_line_id or l.parent_line_id = p_line_id) and l.status = 'inviata'
   group by m.product_id, m.order_line_id
  having sum(m.quantity) <> 0;

  if v_restano = 0 then
    delete from order_lines where id = p_line_id;   -- le scelte vanno in cascata
  else
    update order_lines set quantity = quantity * v_restano / v_line.quantity
     where id = p_line_id or parent_line_id = p_line_id;
  end if;

  perform interno.registra('storno', v_staff, v_order.id,
    v_line.unit_price_cents::bigint * p_quantity,
    jsonb_build_object('piatto', v_line.item_name, 'quantita', p_quantity,
                       'motivo', v_motivo, 'stato', v_line.status,
                       'riga', p_line_id));
end;
$$;
revoke execute on function void_order_line(uuid, int, text) from public, anon;
grant execute on function void_order_line(uuid, int, text) to authenticated;

-- 2. SPOSTARE E UNIRE --------------------------------------------------------
--
-- Una RPC sola: se il tavolo d'arrivo e' libero il conto si sposta, se e'
-- occupato i due conti diventano uno. Restituisce il conto che resta aperto.
-- Che cosa sta per succedere lo dice `p_merge`: il client dichiara quello che
-- ha mostrato alla persona, e se nel frattempo il tavolo si e' riempito la
-- richiesta fallisce invece di unire due conti per sorpresa.
create function move_order(p_order_id uuid, p_table_id uuid, p_merge boolean)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_staff uuid;
  v_da orders;
  v_a orders;
  v_nome_da text;
  v_nome_a text;
  v_banco boolean;
begin
  if station_role() not in ('sala', 'cassa', 'admin') then
    raise exception 'ruolo non autorizzato a spostare un conto' using errcode = '42501';
  end if;
  -- Spostare un tavolo e' lavoro di sala: serve un turno, non un permesso.
  v_staff := interno.chi_agisce(null, null);

  select t.name, r.is_counter into v_nome_a, v_banco
    from tables t join rooms r on r.id = t.room_id where t.id = p_table_id;
  if not found then
    raise exception 'tavolo inesistente' using errcode = '23503';
  end if;

  -- I due conti si bloccano sempre nello stesso ordine: due unioni incrociate
  -- si mettono in fila invece di bloccarsi a vicenda.
  perform 1 from orders
   where id = p_order_id or (table_id = p_table_id and status = 'aperto')
   order by id for update;
  select * into v_da from orders where id = p_order_id;
  if not found or v_da.status <> 'aperto' then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;
  if v_da.table_id = p_table_id then
    raise exception 'il conto e gia su questo tavolo' using errcode = '23514';
  end if;
  -- Il banco e' una sala di slot, con coperto e canale suoi: non si mescola.
  select t.name, v_banco or r.is_counter into v_nome_da, v_banco
    from tables t join rooms r on r.id = t.room_id where t.id = v_da.table_id;
  if v_da.channel <> 'sala' or coalesce(v_banco, true) then
    raise exception 'si spostano solo i conti dei tavoli di sala' using errcode = '23514';
  end if;

  select * into v_a from orders where table_id = p_table_id and status = 'aperto';
  if found <> coalesce(p_merge, false) then
    raise exception 'il tavolo e cambiato nel frattempo: aggiorna e riprova'
      using errcode = '23514';
  end if;

  if not p_merge then
    -- Coperto e listino restano quelli congelati all'apertura.
    update orders set table_id = p_table_id where id = p_order_id;
    perform interno.registra('spostamento', v_staff, p_order_id, null,
      jsonb_build_object('da', v_nome_da, 'a', v_nome_a));
    return p_order_id;
  end if;

  -- Incassi e sconto appartengono al loro conto: uniti a un altro cambierebbero
  -- significato. Si chiude o si toglie lo sconto prima.
  if exists (select 1 from payments where order_id = p_order_id) then
    raise exception 'il conto ha gia degli incassi: non si unisce' using errcode = '23514';
  end if;
  if v_da.discount_cents > 0 then
    raise exception 'togli lo sconto prima di unire i conti' using errcode = '23514';
  end if;

  update order_submissions set order_id = v_a.id where order_id = p_order_id;
  update order_lines set order_id = v_a.id where order_id = p_order_id;
  update reservations set order_id = v_a.id where order_id = p_order_id;
  -- Le persone si sommano; il coperto a testa e' quello del tavolo d'arrivo.
  update orders set covers = covers + v_da.covers where id = v_a.id;
  update orders set status = 'annullato', closed_at = now() where id = p_order_id;
  perform interno.registra('unione', v_staff, v_a.id, null,
    jsonb_build_object('da', v_nome_da, 'a', v_nome_a, 'conto', p_order_id,
                       'coperti', v_da.covers));
  return v_a.id;
end;
$$;
revoke execute on function move_order(uuid, uuid, boolean) from public, anon;
grant execute on function move_order(uuid, uuid, boolean) to authenticated;
