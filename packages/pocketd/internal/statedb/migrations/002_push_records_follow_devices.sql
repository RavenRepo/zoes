CREATE TABLE push_records_new (
	device     TEXT PRIMARY KEY REFERENCES devices (id) ON DELETE CASCADE,
	key        BLOB,
	env        TEXT NOT NULL DEFAULT '',
	alert      TEXT,
	start      TEXT,
	activity   TEXT,
	prefs      TEXT NOT NULL DEFAULT '{}',
	frequent   INTEGER NOT NULL DEFAULT 0,
	updated_at INTEGER NOT NULL DEFAULT 0
);

INSERT INTO push_records_new
	SELECT device, key, env, alert, start, activity, prefs, frequent, updated_at
	FROM push_records WHERE device IN (SELECT id FROM devices);

DROP TABLE push_records;
ALTER TABLE push_records_new RENAME TO push_records;
