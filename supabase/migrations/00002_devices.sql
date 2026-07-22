-- Anagrafica dei dispositivi fisici del locale. Aggiungere una marca significa
-- aggiungere un package driver, il relativo case in HardwareComposer e una riga qui.
create table devices (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  kind text not null check (kind in ('receipt_printer','fiscal_register','payment_terminal')),
  driver text not null,
  host text not null,
  department text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- Un solo registratore fiscale attivo per volta: due RT accese insieme
-- spaccherebbero i corrispettivi su due dispositivi.
create unique index devices_single_active_fiscal
  on devices ((true)) where kind = 'fiscal_register' and active;

alter table devices enable row level security;

grant select, insert, update, delete on devices to authenticated;
revoke truncate, trigger, references on devices from anon, authenticated;

create policy read_devices on devices for select to authenticated using (true);
create policy admin_write_devices on devices for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- printer_map su stations non serve piu': il routing sta in devices.department.
alter table stations drop column printer_map;
