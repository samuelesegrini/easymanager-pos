-- Il conto si chiude anche dall'iPhone di sala (0.5, «Conto al tavolo»).
--
-- Finora incassare era un gesto della POSTAZIONE: `station_role()` cassa o
-- admin. Dalla 00036 pero' il server sa anche CHI sta usando la postazione, e
-- la persona conta piu' dell'iPad che tiene in mano: un cameriere con il
-- permesso `cassiere` incassa al tavolo, uno senza no.
--
-- La sala entra solo con un turno aperto e il permesso. Il contesto di servizio
-- (nessun `sub`) che si dichiara `sala` resta fuori: li' non c'e' una persona di
-- cui controllare il permesso.
create or replace function interno.puo_incassare()
returns boolean language sql stable security definer
set search_path = public, pg_temp as $$
  select case station_role()
           when 'cassa' then true
           when 'admin' then true
           when 'sala' then auth.uid() is not null and has_permission('cassiere')
           else false
         end
$$;
revoke all on function interno.puo_incassare() from public, anon, authenticated;

-- I corpi delle RPC di cassa restano quelli collaudati: cambia solo il cancello
-- in testa. Lo si sostituisce nella definizione installata invece di ricopiare
-- trecento righe, e se una non ha il cancello atteso la migrazione si ferma:
-- meglio che lasciarne una indietro senza dirlo.
do $$
declare
  v_cancello constant text := 'station_role() not in (''cassa'',''admin'')';
  v_funzione regprocedure;
  v_testo text;
begin
  foreach v_funzione in array array[
    'interno.record_payment(uuid,text,int,text,text,uuid,uuid)',
    'interno.record_tip(uuid,int,uuid)',
    'interno.apply_order_discount(uuid,int,uuid,text)',
    'interno.suspend_order(uuid,uuid)',
    'interno.redeem_points_as_payment(uuid,uuid,int,uuid)',
    'public.stamp_fiscal_document(uuid,text)'
  ]::regprocedure[] loop
    v_testo := pg_get_functiondef(v_funzione);
    if position(v_cancello in v_testo) = 0 then
      raise exception 'cancello di ruolo non trovato in %', v_funzione;
    end if;
    execute replace(v_testo, v_cancello, 'not interno.puo_incassare()');
  end loop;
end;
$$;

-- `record_fiscal_document` si riscrive nella 00043, dove prende altri campi.
