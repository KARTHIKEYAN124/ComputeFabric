CREATE TABLE IF NOT EXISTS tasks (
  id            UUID PRIMARY KEY,
  type          TEXT NOT NULL CHECK (type IN ('image_resize','csv_aggregate','monte_carlo_pi')),
  params        JSONB NOT NULL DEFAULT '{}',
  status        TEXT NOT NULL CHECK (status IN ('queued','running','done','failed')),
  lane          TEXT NOT NULL CHECK (lane IN ('standard','fast')),
  retry_count   INT  NOT NULL DEFAULT 0,
  worker_id     TEXT,
  result_key    TEXT,
  result_summary JSONB,
  error         TEXT,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  started_at    TIMESTAMPTZ,
  heartbeat_at  TIMESTAMPTZ,
  finished_at   TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_tasks_status ON tasks(status);
CREATE INDEX IF NOT EXISTS idx_tasks_created ON tasks(created_at);

CREATE TABLE IF NOT EXISTS approvals (
  id          SERIAL PRIMARY KEY,
  action      TEXT NOT NULL,
  old_value   INT,
  new_value   INT,
  approved_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  source_ip   TEXT
);
ALTER TABLE tasks ADD COLUMN IF NOT EXISTS alerted_at TIMESTAMPTZ;
ALTER TABLE tasks ADD COLUMN IF NOT EXISTS claim UUID;
ALTER TABLE tasks ADD COLUMN IF NOT EXISTS leased_until TIMESTAMPTZ;
