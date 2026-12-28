-- Additive migration: per-degree learned course tags (7C) with 180-day recency window.
ALTER TABLE learned_course_tags ADD COLUMN prog TEXT NOT NULL DEFAULT '';
CREATE INDEX IF NOT EXISTS idx_lct_campus_prog ON learned_course_tags(campus, prog, course_id);
CREATE INDEX IF NOT EXISTS idx_lct_updated ON learned_course_tags(campus, prog, updated_at);
