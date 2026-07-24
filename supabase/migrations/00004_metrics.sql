-- Report di MetricKit dai dispositivi in campo: hang, CPU, I/O disco, avvii,
-- crash. Il payload arriva già serializzato dall'app (`StateMetrics.upload`) come
-- oggetto JSON, quindi lo si tiene in `jsonb` per poterci interrogare sopra
-- (durata degli hang, stato attivo al momento, ecc.) senza uno schema rigido che
-- dovrebbe inseguire ogni nuova metrica di MetricKit.
create table metric_reports (
  id uuid primary key default gen_random_uuid(),
  device_id text,
  kind text not null check (kind in ('metric', 'diagnostic')),
  payload jsonb not null,
  created_at timestamptz not null default now()
);

-- Il triage guarda gli ultimi report e filtra per tipo: due indici bastano.
create index metric_reports_created_at_idx on metric_reports (created_at desc);
create index metric_reports_kind_idx on metric_reports (kind);

alter table metric_reports enable row level security;

-- Ogni postazione autenticata carica i propri report (solo insert); la lettura
-- resta all'admin per il triage e alla service_role per il backend. Nessun
-- update/delete: i report sono un log append-only, non si ritoccano.
grant insert on metric_reports to authenticated, service_role;
grant select on metric_reports to authenticated;

create policy metrics_insert on metric_reports for insert to authenticated
  with check (true);
create policy admin_read_metrics on metric_reports for select to authenticated
  using (station_role() = 'admin');
