import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';

typedef Hotel = ({
  int? id, String note, String name, String address, String phone,
  String arrival, String departure,
});
typedef ReturnFlight = ({int? id, String date, String number, String city});
typedef DietRule = ({String item, bool allergy});
typedef GuideHit = ({int id, String title, String content, String checkedAt});

String dayKey(DateTime now) => now.toLocal().toIso8601String().substring(0, 10);

void checkDay(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null || dayKey(parsed) != value) {
    throw const FormatException('日期应为 YYYY-MM-DD');
  }
}

class Profiles {
  final Database _db;
  Profiles._(this._db);

  static Future<Profiles> open(String path) async {
    final migration = await rootBundle.loadString('assets/data/profile_v1.sql');
    final db = sqlite3.open(path);
    try {
      final version = db.select('PRAGMA user_version').single['user_version'];
      if (version == 0) {
        db.execute(migration);
      } else if (version != 1) {
        throw StateError('资料库版本不兼容');
      }
      return Profiles._(db);
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  void saveHotel(Hotel h) {
    checkDay(h.arrival);
    checkDay(h.departure);
    _db.execute('INSERT OR REPLACE INTO hotel'
        '(id,note_zh,name_local,address,phone,check_in,check_out) VALUES(?,?,?,?,?,?,?)',
        [h.id,h.note,h.name,h.address,h.phone,h.arrival,h.departure]);
  }

  List<Hotel> hotels(DateTime now) {
    final today = dayKey(now);
    return _db.select('''
      SELECT * FROM hotel ORDER BY
      CASE WHEN check_in<=?1 AND check_out>?1 THEN 0
           WHEN check_in>?1 THEN 1 ELSE 2 END,
      CASE WHEN check_out>?1 THEN check_in END,
      check_out DESC,id
    ''', [today]).map<Hotel>((r) => (
      id:r['id'], note:r['note_zh'] ?? '', name:r['name_local'],
      address:r['address'], phone:r['phone'] ?? '',
      arrival:r['check_in'], departure:r['check_out'],
    )).toList();
  }

  void saveFlight(ReturnFlight f) {
    checkDay(f.date);
    if (f.number.trim().isEmpty || f.city.trim().isEmpty) {
      throw const FormatException('请填写航班号和城市');
    }
    _db.execute('INSERT OR REPLACE INTO return_flight(id,flight_date,flight_no,city) VALUES(?,?,?,?)',
        [f.id,f.date,f.number,f.city]);
  }

  List<ReturnFlight> flights(DateTime now) => _db.select('''
    SELECT * FROM return_flight ORDER BY flight_date<?1,
    CASE WHEN flight_date>=?1 THEN flight_date END, flight_date DESC,id
  ''', [dayKey(now)]).map<ReturnFlight>((r) => (
    id:r['id'], date:r['flight_date'], number:r['flight_no'], city:r['city'],
  )).toList();

  List<DietRule> get diet => _db.select('SELECT * FROM diet_rule ORDER BY item_key')
      .map<DietRule>((r) => (item:r['item_key'], allergy:r['kind']=='allergy')).toList();

  void saveDiet(DietRule rule) => _db.execute(
    'INSERT OR REPLACE INTO diet_rule(item_key,kind) VALUES(?,?)',
    [rule.item,rule.allergy ? 'allergy' : 'avoid'],
  );

  void removeDiet(String key) => _db.execute('DELETE FROM diet_rule WHERE item_key=?',[key]);
  void removeHotel(int id) => _db.execute('DELETE FROM hotel WHERE id=?',[id]);
  void removeFlight(int id) => _db.execute('DELETE FROM return_flight WHERE id=?',[id]);
  void close() => _db.close();
}

class CityPackSearch {
  static Future<List<GuideHit>> search(String path, String city, String question) async {
    final sql = await rootBundle.loadString('assets/data/search.sql');
    return Isolate.run(() => _query(path, city, question, sql));
  }

  static List<GuideHit> _query(String path, String city, String question, String sql) {
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      final meta = db.select('SELECT * FROM city_pack_meta').single;
      if (meta['schema_version'] != 1 || meta['tokenizer_version'] != 'terms-v1' ||
          meta['city_code'] != city) {
        throw const FormatException('城市包不匹配');
      }
      final text = question.trim().toLowerCase();
      if (text.isEmpty || text.length > 400) return [];
      // Use each pack's curated vocabulary, without accepting raw MATCH syntax.
      final terms = <String>{};
      final chars = text.runes.toList();
      final candidates = <String>[];
      void lookup() {
        if (candidates.isEmpty) return;
        final params = List.filled(candidates.length, '?').join(',');
        for (final row in db.select(
          'SELECT term FROM city_terms WHERE term IN ($params)', candidates,
        )) {
          terms.add(row['term'] as String);
        }
        candidates.clear();
      }
      for (var start = 0; start < chars.length; start++) {
        for (var n = 2; n <= 16 && start + n <= chars.length; n++) {
          candidates.add(String.fromCharCodes(chars, start, start + n));
          if (candidates.length == 256) lookup();
        }
      }
      lookup();
      if (terms.isEmpty) return [];
      final ranked = terms.toList()..sort((a,b) => b.length.compareTo(a.length));
      final match = ranked.take(10).map((w) => '"${w.replaceAll('"','""')}"').join(' OR ');
      return db.select(sql,[match,city,5]).map<GuideHit>((r) => (
        id:r['id'], title:r['title'], content:r['content_zh'], checkedAt:r['checked_at'],
      )).toList();
    } finally {
      db.close();
    }
  }
}
