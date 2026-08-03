-- Rifiniture emerse dalla review finale del Piano 9. Nessun comportamento nuovo:
-- si stringe ciò che era più largo del necessario e si mette un limite dove
-- mancava.

-- 1. `name_override` senza limite di lunghezza -------------------------------
-- Il nome concordato non resta a schermo: `snapshot_order_line` lo copia in
-- `order_lines.item_name`, che finisce sulla comanda di cucina e nella
-- descrizione di riga del documento fiscale. I registratori telematici hanno un
-- limite di caratteri per riga: un nome lunghissimo non «va a capo», fa fallire
-- la battitura dello scontrino a conto già chiuso.
-- 60 caratteri stanno comodi su una RT e su una comanda da 80mm.
alter table order_lines add constraint order_lines_name_override_lunghezza
  check (name_override is null or char_length(name_override) <= 60);

-- 2. La policy sul coperto era più larga di chi la usa ----------------------
-- `staff_update_room_cover` dava l'update di `rooms` a sala, cassa e admin, ma
-- l'unica schermata che scrive il coperto è admin-only (`CopertoSaleView`, che
-- vive nella sezione Menù). Il trigger fail-closed limitava già il danno alla
-- sola colonna; qui si allinea il permesso a chi effettivamente lo esercita.
-- Se un domani il coperto si dovesse cambiare dalla cassa, si riallarga qui.
drop policy if exists staff_update_room_cover on rooms;
create policy admin_update_room_cover on rooms for update to authenticated
  using (station_role() = 'admin')
  with check (station_role() = 'admin');
