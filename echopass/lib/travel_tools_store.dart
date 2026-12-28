import 'dart:io';
import 'package:echo_ui/language_settings.dart';

import 'package:echo_ui/travel_tools.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'hotel_card_store.dart';

class LocalTravelTools implements TravelToolsStore {
  LocalTravelTools(this.db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS language_settings (name TEXT PRIMARY KEY, value TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS travel_cards (
        id INTEGER PRIMARY KEY,
        kind TEXT NOT NULL, title TEXT NOT NULL, content TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS reply_preferences (
        scene TEXT NOT NULL, style TEXT NOT NULL, selections INTEGER NOT NULL,
        PRIMARY KEY(scene, style)
      );
      CREATE TABLE IF NOT EXISTS travel_migrations (name TEXT PRIMARY KEY);
    ''');
  }

  final Database db;

  static Future<LocalTravelTools> create() async {
    final directory = await getApplicationSupportDirectory();
    final db = sqlite3.open('${directory.path}/travel_tools.sqlite');
    try {
      final store = LocalTravelTools(db);
      final legacyFile = File('${directory.path}/hotel_card.json');
      if (await legacyFile.exists()) {
        final legacy = await LocalHotelCards().read();
        if (legacy != null) {
          store.importHotel(legacy.name, legacy.address);
        }
      }
      return store;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  void importHotel(String title, String content) {
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute(
        "INSERT OR IGNORE INTO travel_migrations VALUES('hotel_card')",
      );
      if (db.updatedRows != 0) {
        saveCard((
          id: null,
          kind: CardKind.hotel,
          title: title,
          content: content,
        ));
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  @override
  List<TravelCard> cards({CardKind? kind}) => [
    for (final row in db.select(
      'SELECT id, kind, title, content FROM travel_cards '
      'WHERE (?1 IS NULL OR kind = ?1) ORDER BY id DESC',
      [kind?.name],
    ))
      (
        id: row['id'] as int,
        kind: CardKind.values.byName(row['kind'] as String),
        title: row['title'] as String,
        content: row['content'] as String,
      ),
  ];

  @override
  void saveCard(TravelCard card) {
    final title = card.title.trim();
    final content = card.content.trim();
    if (title.isEmpty ||
        content.isEmpty ||
        title.length > 120 ||
        content.length > 400) {
      throw const FormatException('随身卡内容无效');
    }
    if (card.id == null) {
      db.execute(
        'INSERT INTO travel_cards (kind, title, content) VALUES (?, ?, ?)',
        [card.kind.name, title, content],
      );
    } else {
      db.execute(
        'UPDATE travel_cards SET kind = ?, title = ?, content = ? WHERE id = ?',
        [card.kind.name, title, content, card.id],
      );
    }
  }

  @override
  void deleteCard(int id) =>
      db.execute('DELETE FROM travel_cards WHERE id = ?', [id]);

  @override
  void recordSelection(String scene, ReplyStyle style) => db.execute(
    '''
    INSERT INTO reply_preferences (scene, style, selections) VALUES (?, ?, 1)
    ON CONFLICT(scene, style) DO UPDATE SET selections = MIN(selections + 1, 9999)
  ''',
    [scene, style.name],
  );

  @override
  ReplyStyle? preferredStyle(String scene) {
    final rows = db.select(
      'SELECT style, selections FROM reply_preferences WHERE scene = ? '
      'ORDER BY selections DESC, style LIMIT 2',
      [scene],
    );
    if (rows.isEmpty ||
        (rows.length == 2 && rows[0]['selections'] == rows[1]['selections'])) {
      return null;
    }
    return ReplyStyle.values.byName(rows.first['style'] as String);
  }

  @override
  void clearPreferences() => db.execute('DELETE FROM reply_preferences');
}

class SqlLanguageSettings implements LanguageSettings {
  SqlLanguageSettings(this.db);
  @override
  String? setting(String key) =>
      db.select('SELECT value FROM language_settings WHERE name=?', [
            key,
          ]).firstOrNull?['value']
          as String?;
  @override
  void storeSetting(String key, String value) => db.execute(
    'INSERT OR REPLACE INTO language_settings VALUES(?,?)',
    [key, value],
  );

  final Database db;
}
