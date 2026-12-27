-- Lane 3 (D1): anonymous telemetry and learned defaults. No emails, uids, names, marks or grades are stored here.
-- Reserved future slots: 0002_grade_curves.sql, 0003_polls_push_logs.sql.

-- Daily counters per (IST day, campus, event, name); kept forever, tiny.
CREATE TABLE IF NOT EXISTS telemetry_daily (
  day TEXT NOT NULL,
  campus TEXT NOT NULL,
  event TEXT NOT NULL,
  name TEXT NOT NULL,
  count INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (day, campus, event, name)
);

-- Raw events, pruned after 90 days. anon_id is HMAC(uid:day): it rotates daily and cannot be reversed.
CREATE TABLE IF NOT EXISTS telemetry_events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ts INTEGER NOT NULL,
  day TEXT NOT NULL,
  anon_id TEXT NOT NULL,
  campus TEXT NOT NULL,
  batch TEXT,
  prog TEXT,
  app_channel TEXT,
  platform TEXT,
  event TEXT NOT NULL,
  name TEXT NOT NULL,
  props TEXT
);
CREATE INDEX IF NOT EXISTS idx_te_day ON telemetry_events (day);
CREATE INDEX IF NOT EXISTS idx_te_name ON telemetry_events (name, day);

-- One vote per (person, campus, course): voter_hash is HMAC(uid:campus:course_id), so a re-vote overwrites.
CREATE TABLE IF NOT EXISTS learned_course_tags (
  voter_hash TEXT NOT NULL PRIMARY KEY,
  campus TEXT NOT NULL,
  course_id TEXT NOT NULL,
  tag TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_lct_course ON learned_course_tags (campus, course_id);

CREATE TABLE IF NOT EXISTS cold_start_defaults (
  campus TEXT PRIMARY KEY,
  payload TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
