import json
import sqlite3
import tempfile
import unittest
from pathlib import Path

from build_city_pack import DATA, ROOT, build, sql


class DataTests(unittest.TestCase):
    def test_migration(self):
        db = sqlite3.connect(':memory:')
        db.executescript(sql('profile_v1'))
        self.assertEqual(db.execute('PRAGMA user_version').fetchone(), (1,))
        with self.assertRaises(sqlite3.IntegrityError):
            db.execute("INSERT INTO hotel(name_local,address,check_in,check_out) VALUES('A','B','2026-01-02','2026-01-01')")
        db.execute("INSERT INTO city_grant VALUES('a','reward','today','event')")
        with self.assertRaises(sqlite3.IntegrityError):
            db.execute("INSERT INTO city_grant VALUES('b','reward','today','event')")
        db.close()

    def test_search(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)/'tokyo.sqlite'
            build(ROOT/'tool/fixtures/tokyo.json', path)
            db = sqlite3.connect(path.as_uri()+'?mode=ro', uri=True)
            try:
                for term, expected in [('新宿',2),('拉面',2),('羽田机场',1),('退税',3)]:
                    self.assertEqual(db.execute('SELECT term FROM city_terms WHERE term=?', (term,)).fetchone(), (term,))
                    rows = db.execute(sql('search'), (f'"{term}"','jp-tokyo',5)).fetchall()
                    self.assertEqual(rows[0][0], expected)
                for term, city in [('"机场"','other'),('"不存在"','jp-tokyo'),('"OR"','jp-tokyo')]:
                    self.assertFalse(db.execute(sql('search'), (term, city, 5)).fetchall())
            finally:
                db.close()

    def test_dictionary(self):
        presets = json.loads((DATA/'presets.json').read_text(encoding='utf8'))['en']
        self.assertEqual(len(presets), 12)
        for entry in presets.values():
            if entry['mode'] == 'number':
                self.assertIn(entry['default'], range(entry['min'],entry['max']+1,entry['step']))
                self.assertEqual(entry['template_plural'].count('{value}'),1)
            else:
                self.assertGreaterEqual(len(entry['options']),2)
                self.assertTrue(entry['options'][entry['default_index']]['target'])


if __name__ == '__main__':
    unittest.main()
