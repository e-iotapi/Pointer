-- One row per distinct error of one build and channel. No person, address, campus or IP is stored.
-- WITHOUT ROWID and no second index: a repeat costs one written row of the account's 100,000 a day.
CREATE TABLE IF NOT EXISTS error_groups (
  fingerprint   TEXT PRIMARY KEY,
  code          TEXT NOT NULL,
  message_shape TEXT NOT NULL,
  stack_sample  TEXT,
  route         TEXT,
  channel       TEXT NOT NULL,
  build         TEXT NOT NULL,
  count         INTEGER NOT NULL DEFAULT 1,
  first_seen    INTEGER NOT NULL,
  last_seen     INTEGER NOT NULL,
  status        TEXT NOT NULL DEFAULT 'open'
) WITHOUT ROWID;
