CREATE TABLE city_pack_meta(city_code TEXT PRIMARY KEY, city_name_zh TEXT NOT NULL,
 country_zh TEXT NOT NULL, version TEXT NOT NULL, updated_at TEXT NOT NULL,
 item_count INTEGER NOT NULL, schema_version INTEGER NOT NULL, tokenizer_version TEXT NOT NULL);
CREATE TABLE city_pack_items(id INTEGER PRIMARY KEY, city_code TEXT NOT NULL,
 category TEXT NOT NULL, area TEXT, title TEXT NOT NULL, content_zh TEXT NOT NULL,
 price_hint TEXT, tags TEXT, source_url TEXT NOT NULL, license TEXT NOT NULL, checked_at TEXT NOT NULL);
CREATE VIRTUAL TABLE city_pack_fts USING fts5(title,area,category,content_zh,tags,
 content='city_pack_items',content_rowid='id',tokenize='unicode61');
CREATE TABLE city_terms(term TEXT PRIMARY KEY) WITHOUT ROWID;
