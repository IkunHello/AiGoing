"""Build a standalone FTS5 test database using only Python's standard library."""
import argparse
import json
import sqlite3
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / 'assets/data'


def sql(name):
    return (DATA / (name + '.sql')).read_text(encoding='utf8')


def build(source, output):
    data = json.loads(source.read_text(encoding='utf8'))
    items = data['items']
    if not items:
        raise ValueError('empty city pack')
    output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=output.parent) as folder:
        temp = Path(folder) / 'pack.sqlite'
        db = sqlite3.connect(temp)
        try:
            db.executescript(sql('city_v1'))
            db.execute('INSERT INTO city_pack_meta VALUES(?,?,?,?,?,?,?,?)',
                       (data['code'], data['city'], data['country'], data['version'],
                        data['date'], len(items), 1, 'terms-v1'))
            for i, item in enumerate(items, 1):
                terms = list(dict.fromkeys(t.strip().lower() for t in item['terms']))
                if not terms or any(not 2 <= len(t) <= 16 or not t.isalnum() for t in terms):
                    raise ValueError('expected 2-16 character keywords')
                db.executemany('INSERT OR IGNORE INTO city_terms VALUES(?)', [(t,) for t in terms])
                tags = ' '.join(terms)
                db.execute('INSERT INTO city_pack_items VALUES(?,?,?,?,?,?,?,?,?,?,?)',
                           (i, data['code'], item['category'], item['area'],
                            item['title'], item['content'], item.get('price'), tags,
                            item['source'], item['license'], data['date']))
            db.execute("INSERT INTO city_pack_fts(city_pack_fts) VALUES('rebuild')")
            db.execute("INSERT INTO city_pack_fts(city_pack_fts,rank) VALUES('integrity-check',1)")
            db.commit()
            if db.execute('PRAGMA integrity_check').fetchone() != ('ok',):
                raise ValueError('invalid database')
        finally:
            db.close()
        temp.replace(output)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--input', type=Path, default=ROOT/'tool/fixtures/tokyo.json')
    parser.add_argument('--out', type=Path, default=ROOT/'build/samples/tokyo.sqlite')
    args = parser.parse_args()
    build(args.input, args.out)
    print(args.out)
