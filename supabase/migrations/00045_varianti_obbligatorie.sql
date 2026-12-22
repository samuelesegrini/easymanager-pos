-- 00045: le varianti obbligatorie.
--
-- Fin qui le varianti erano una lista libera: una tagliata poteva partire senza
-- cottura, e la cucina se ne accorgeva davanti alla griglia. Adesso un piatto
-- puo' raccogliere le sue varianti in gruppi con un minimo e un massimo, come
-- fanno gia' i menu' composti: `min = max = 1` e' «scegli una».
--
-- Il gruppo sta sulla variante (`"group": "Cottura"`) e la regola sul piatto.
-- La riga d'ordine non cambia forma: porta nome e scarto, come prima.
alter table menu_items add column variant_groups jsonb not null default '[]'::jsonb;
comment on column menu_items.variant_groups is
  'Gruppi di varianti: [{"name","min_choices","max_choices"}]. Le varianti vi appartengono con la chiave "group".';

-- Un gruppo che non si puo' soddisfare rende il piatto invendibile, e lo si
-- scoprirebbe in sala: si ferma quando il titolare salva.
create function check_variant_groups()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
declare
  v_gruppo jsonb;
  v_quante int;
begin
  if jsonb_typeof(new.variant_groups) <> 'array' then
    raise exception 'variant_groups deve essere un array' using errcode = '23514';
  end if;
  for v_gruppo in select value from jsonb_array_elements(new.variant_groups) loop
    if jsonb_typeof(v_gruppo) <> 'object'
       or (select array_agg(key order by key) from jsonb_object_keys(v_gruppo) key)
          is distinct from array['max_choices', 'min_choices', 'name']
       or btrim(coalesce(v_gruppo->>'name', '')) = ''
       or coalesce(v_gruppo->>'min_choices', '') !~ '^[0-9]{1,3}$'
       or coalesce(v_gruppo->>'max_choices', '') !~ '^[0-9]{1,3}$' then
      raise exception 'gruppo di varianti malformato' using errcode = '23514';
    end if;
    select count(*) into v_quante from jsonb_array_elements(new.variants) v
     where v.value->>'group' = v_gruppo->>'name';
    if (v_gruppo->>'max_choices')::int < greatest((v_gruppo->>'min_choices')::int, 1)
       or v_quante < (v_gruppo->>'min_choices')::int then
      raise exception 'il gruppo % non si puo soddisfare', v_gruppo->>'name'
        using errcode = '23514';
    end if;
  end loop;
  if exists (select 1 from jsonb_array_elements(new.variant_groups) g
              group by g.value->>'name' having count(*) > 1) then
    raise exception 'gruppo di varianti ripetuto' using errcode = '23514';
  end if;
  if exists (select 1 from jsonb_array_elements(new.variants) v
              where v.value->>'group' is not null
                and not exists (select 1 from jsonb_array_elements(new.variant_groups) g
                                 where g.value->>'name' = v.value->>'group')) then
    raise exception 'variante in un gruppo che non esiste' using errcode = '23514';
  end if;
  -- La riga d'ordine porta il nome, non il gruppo: con due varianti omonime non
  -- si saprebbe quale delle due e' stata scelta.
  if jsonb_array_length(new.variant_groups) > 0
     and exists (select 1 from jsonb_array_elements(new.variants) v
                  group by v.value->>'name' having count(*) > 1) then
    raise exception 'due varianti con lo stesso nome' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke execute on function check_variant_groups() from public, anon, authenticated;
create trigger menu_items_check_variant_groups
  before insert or update of variants, variant_groups on menu_items
  for each row execute function check_variant_groups();

-- Pretende le scelte obbligatorie di un piatto e restituisce lo scarto delle
-- varianti scelte. Che ogni variante esista lo controlla gia'
-- `snapshot_order_line`, su ogni riga.
--
-- La chiama `submit_order` (00046) e non il trigger delle righe: un ordine di
-- un portale e' gia' pagato e puo' non portare la cottura, e rifiutarlo
-- vorrebbe dire perderlo.
create function interno.scarto_varianti(p_menu_item_id uuid, p_variants jsonb)
returns bigint language plpgsql stable security definer
set search_path = public, pg_temp as $$
declare
  v_piatto menu_items;
  v_gruppo jsonb;
  v_quante int;
  v_scarto bigint;
begin
  if p_variants is null or jsonb_typeof(p_variants) <> 'array' then
    raise exception 'variants deve essere un array' using errcode = '23514';
  end if;
  select * into v_piatto from menu_items where id = p_menu_item_id;
  for v_gruppo in select value from jsonb_array_elements(v_piatto.variant_groups) loop
    select count(*) into v_quante
      from jsonb_array_elements(p_variants) s
      join jsonb_array_elements(v_piatto.variants) v on v.value->>'name' = s.value->>'name'
     where v.value->>'group' = v_gruppo->>'name';
    if v_quante < (v_gruppo->>'min_choices')::int
       or v_quante > (v_gruppo->>'max_choices')::int then
      raise exception '%: % vuole da % a % scelte, ne ha %', v_piatto.name,
        v_gruppo->>'name', v_gruppo->>'min_choices', v_gruppo->>'max_choices', v_quante
        using errcode = '23514';
    end if;
  end loop;
  select coalesce(sum((v.value->>'price_delta_cents')::bigint), 0) into v_scarto
    from jsonb_array_elements(p_variants) s
    join jsonb_array_elements(v_piatto.variants) v
      on v.value->>'name' = s.value->>'name'
     and v.value->'price_delta_cents' = s.value->'price_delta_cents';
  return v_scarto;
end;
$$;
revoke execute on function interno.scarto_varianti(uuid, jsonb) from public, anon, authenticated;

-- combo_delta: una scelta puo' portare le sue varianti, altrimenti la tagliata
-- dentro un menu' partirebbe senza cottura. Il loro scarto si somma al
-- supplemento, perche' la riga figlia vale zero. Corpo di 00024 con la chiave
-- `variants`, facoltativa; `security definer` perche' la regola sta in `interno`.
create or replace function combo_delta(p_menu_item_id uuid, p_choices jsonb)
returns int language plpgsql stable security definer
set search_path = public, pg_temp as $$
declare
  v_group record;
  v_choice jsonb;
  v_count int;
  v_delta_riga int;
  v_delta bigint := 0;
begin
  if p_choices is null or jsonb_typeof(p_choices) <> 'array' then
    raise exception 'choices deve essere un array' using errcode = '23514';
  end if;

  for v_choice in select value from jsonb_array_elements(p_choices) loop
    if jsonb_typeof(v_choice) <> 'object'
       or (select array_agg(key order by key) from jsonb_object_keys(v_choice - 'variants') key)
          is distinct from array['group_id', 'menu_item_id'] then
      raise exception 'scelta malformata' using errcode = '23514';
    end if;
    select o.price_delta_cents into v_delta_riga
      from combo_options o
      join combo_groups g on g.id = o.group_id
     where g.menu_item_id = p_menu_item_id
       and g.id = (v_choice->>'group_id')::uuid
       and o.menu_item_id = (v_choice->>'menu_item_id')::uuid;
    if not found then
      raise exception 'opzione non prevista per questo piatto' using errcode = '23514';
    end if;
    v_delta := v_delta + v_delta_riga
      + interno.scarto_varianti((v_choice->>'menu_item_id')::uuid,
                                coalesce(v_choice->'variants', '[]'::jsonb));
  end loop;

  for v_group in select * from combo_groups where menu_item_id = p_menu_item_id loop
    select count(*) into v_count
      from jsonb_array_elements(p_choices) c
     where (c.value->>'group_id')::uuid = v_group.id;
    if v_count < v_group.min_choices or v_count > v_group.max_choices then
      raise exception 'il gruppo % vuole da % a % scelte, ne ha %',
        v_group.name, v_group.min_choices, v_group.max_choices, v_count
        using errcode = '23514';
    end if;
  end loop;

  if v_delta < -2147483648 or v_delta > 2147483647 then
    raise exception 'supplemento fuori intervallo' using errcode = '22003';
  end if;
  return v_delta::int;
end;
$$;
