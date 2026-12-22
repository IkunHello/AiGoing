BEGIN IMMEDIATE;
CREATE TABLE hotel(
 id INTEGER PRIMARY KEY, note_zh TEXT, name_local TEXT NOT NULL,
 address TEXT NOT NULL, phone TEXT, check_in TEXT NOT NULL, check_out TEXT NOT NULL,
 CHECK(length(trim(name_local))>0 AND length(trim(address))>0 AND check_in<check_out)
);
CREATE TABLE diet_rule(
 item_key TEXT PRIMARY KEY, kind TEXT NOT NULL CHECK(kind IN ('allergy','avoid'))
);
CREATE TABLE return_flight(
 id INTEGER PRIMARY KEY, flight_date TEXT NOT NULL, flight_no TEXT NOT NULL, city TEXT NOT NULL
);
CREATE TABLE city_install(
 city_code TEXT PRIMARY KEY, version TEXT NOT NULL, path TEXT NOT NULL,
 sha256 TEXT NOT NULL, installed_at TEXT NOT NULL
);
CREATE TABLE city_grant(
 city_code TEXT PRIMARY KEY, origin TEXT NOT NULL CHECK(origin IN ('free','reward')),
 granted_at TEXT NOT NULL, reward_id TEXT UNIQUE
);
PRAGMA user_version=1;
COMMIT;
