-- Postazioni di sviluppo: un utente auth per ruolo, password 'dev-password'.
-- confirmation_token/recovery_token/email_change_token_new/email_change e
-- created_at/updated_at non hanno un default a livello di colonna (restano
-- NULL): GoTrue li legge come campi Go non nullable (string/time.Time) e il
-- login fallisce con "converting NULL to string/time is unsupported" se non
-- sono impostati esplicitamente.
insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
  confirmation_token, recovery_token, email_change_token_new, email_change,
  created_at, updated_at)
select gen_random_uuid(), '00000000-0000-0000-0000-000000000000', 'authenticated',
  'authenticated', r.email, crypt('dev-password', gen_salt('bf')), now(),
  jsonb_build_object('provider','email','providers',jsonb_build_array('email'),
                     'station_role', r.role),
  '{}'::jsonb, '', '', '', '', now(), now()
from (values ('cassa@dev.local','cassa'), ('sala1@dev.local','sala'),
             ('cucina@dev.local','cucina'), ('admin@dev.local','admin')) as r(email, role);

insert into stations (name, role, department, auth_user_id)
select initcap(u.raw_app_meta_data->>'station_role') || ' dev',
       u.raw_app_meta_data->>'station_role',
       case when u.raw_app_meta_data->>'station_role' = 'cucina' then 'cucina' end,
       u.id
from auth.users u where u.email like '%@dev.local';

insert into staff (name, pin_hash, permissions) values
  -- `prezzo_libero` sta solo sul Titolare: e' il permesso che autorizza la
  -- deroga al listino, e senza qualcuno che ce l'abbia la feature non si prova.
  ('Titolare', crypt('9999', gen_salt('bf')), '{titolare,cassiere,cameriere,prezzo_libero}'),
  ('Mario',    crypt('1111', gen_salt('bf')), '{cameriere}'),
  -- `sconto`, `annulla_conto` e `reso` dalla 00036, che li da' a chi era gia'
  -- cassiere: il seed gira dopo le migrazioni, quindi li scrive da se'.
  ('Anna',     crypt('2222', gen_salt('bf')), '{annulla_conto,cameriere,cassiere,reso,sconto}');

insert into menu_categories (name, sort) values ('Antipasti', 0), ('Pizze', 1), ('Bar', 2);

insert into menu_items
  (category_id, name, price_cents, vat_rate, department, variants, sort)
select c.id, i.name, i.price, 10.00, i.dept, i.variants::jsonb, i.sort
from menu_categories c
join (values
  ('Antipasti','Bruschetta', 650, 'cucina',   '[]', 0),
  ('Antipasti','Tagliere',  1400, 'cucina',   '[]', 1),
  ('Pizze','Margherita',     800, 'pizzeria',
    '[{"name":"Bufala","price_delta_cents":250},{"name":"Senza basilico","price_delta_cents":0}]', 0),
  ('Pizze','Diavola',       1000, 'pizzeria',
    '[{"name":"Poco piccante","price_delta_cents":0}]', 1),
  ('Bar','Caffè',            120, 'bar',       '[]', 0),
  ('Bar','Spritz',           700, 'bar',       '[]', 1)
) as i(cat, name, price, dept, variants, sort) on i.cat = c.name;

insert into rooms (name, sort) values ('Sala', 0), ('Dehors', 1);

insert into tables (room_id, name, seats, pos_x, pos_y, shape)
select r.id, t.name, t.seats, t.x, t.y, t.shape
from rooms r
join (values
  ('Sala','1',  4,  50.0,  50.0, 'square'),
  ('Sala','2',  2, 160.0,  50.0, 'round'),
  ('Sala','3',  6,  50.0, 170.0, 'rect'),
  ('Sala','4',  4, 160.0, 170.0, 'square'),
  ('Dehors','D1', 2,  50.0,  50.0, 'round'),
  ('Dehors','D2', 4, 160.0,  50.0, 'square')
) as t(room, name, seats, x, y, shape) on t.room = r.name;

insert into devices (name, kind, driver, host, department) values
  ('Stampante cucina',   'receipt_printer', 'epson_epos',   '192.168.1.51', 'cucina'),
  ('Stampante pizzeria', 'receipt_printer', 'epson_epos',   '192.168.1.52', 'pizzeria'),
  ('Stampante bar',      'receipt_printer', 'epson_epos',   '192.168.1.53', 'bar'),
  ('Cassa fiscale',      'fiscal_register', 'epson_fiscal', '192.168.1.50', null);

insert into products (barcode, name, unit, min_stock) values
  ('8001234567890', 'Farina',   'kg', 5),
  ('8009876543210', 'Pomodoro', 'kg', 3);

-- Una ricetta sola: la Margherita scarica farina. Gli altri piatti restano senza
-- distinta base, cosi' si prova anche il caso "nessuna ricetta = nessuno scarico".
insert into recipe_items (menu_item_id, product_id, quantity)
select mi.id, p.id, 0.2 from menu_items mi, products p
  where mi.name = 'Margherita' and p.name = 'Farina';

-- Carico iniziale: la farina parte sopra soglia (il pomodoro no, cosi' finisce
-- in lista della spesa).
insert into stock_movements (product_id, quantity, kind, expiry)
select id, 10, 'carico', current_date + 20 from products where name = 'Farina';

insert into customers (name, contact, card_code) values
  ('Cliente Dev', 'cliente@dev.local', 'TESSERA-DEV-1');
