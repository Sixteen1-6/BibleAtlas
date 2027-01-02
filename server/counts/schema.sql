-- The counts server's whole database (worker.mjs). There is no table of people,
-- visits or devices: only how many times each thing happened in a month, and
-- four sums for each day.

-- period: 'M2026-12' for a month, 'D2026-12-29' for a day (UTC).
-- key:    what was counted, as worker.mjs lists it: 'v.John.3.16', 'f.search', 's.visits'.
CREATE TABLE IF NOT EXISTS counts (
  period TEXT NOT NULL,
  key TEXT NOT NULL,
  n INTEGER NOT NULL,
  PRIMARY KEY (period, key)
) WITHOUT ROWID;

-- The public page's numbers as last added up, so that a busy page reads one row.
CREATE TABLE IF NOT EXISTS page (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  at INTEGER NOT NULL,
  body TEXT NOT NULL
);
INSERT OR IGNORE INTO page (id, at, body) VALUES (1, 0, '');
