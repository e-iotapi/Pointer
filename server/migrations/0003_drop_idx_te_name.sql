-- No query filters telemetry_events by name (the daily counts are in telemetry_daily), and each index costs a row
-- written per event. idx_te_day stays: the 90-day prune and the cohort count use it.
DROP INDEX IF EXISTS idx_te_name;
