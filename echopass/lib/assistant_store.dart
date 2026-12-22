import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:echo_ui/assistant_data.dart';
import 'package:echo_ui/dialogue.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'local_data.dart';

class LocalAssistant implements AssistantStore {
  final Database db;
  final Directory folder;
  final List<dynamic> catalog;
  LocalAssistant(this.db, this.folder, this.catalog) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS chats (
        id INTEGER PRIMARY KEY, title TEXT NOT NULL, city TEXT NOT NULL,
        updated INTEGER NOT NULL, turns TEXT NOT NULL, starred INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS shortcuts (
        zh TEXT NOT NULL, en TEXT NOT NULL UNIQUE
      );
    ''');
  }

  static Future<LocalAssistant> create() async {
    final dir = await getApplicationSupportDirectory();
    final catalog = jsonDecode(
      await rootBundle.loadString('assets/data/catalog.json'),
    );
    final store = LocalAssistant(
      sqlite3.open('${dir.path}/assistant.sqlite'),
      dir,
      catalog,
    );
    try {
      if (!store.file('general').existsSync()) await store.install('general');
      return store;
    } catch (_) {
      store.db.close();
      rethrow;
    }
  }

  @override
  void save(Conversation chat) {
    if (chat.temporary || chat.items.isEmpty) return;
    if (chat.title.isEmpty)
      chat.title = String.fromCharCodes(
        chat.items.first.question.runes.take(24),
      );
    final data = [
      chat.title,
      chat.city,
      DateTime.now().millisecondsSinceEpoch,
      jsonEncode(chat.items.map((e) => e.serialize()).toList()),
      chat.items.any((e) => e.star) ? 1 : 0,
    ];
    if (chat.id == null) {
      db.execute(
        'INSERT INTO chats(title,city,updated,turns,starred) VALUES(?,?,?,?,?)',
        data,
      );
      chat.id = db.lastInsertRowId;
    } else {
      db.execute(
        'UPDATE chats SET title=?,city=?,updated=?,turns=?,starred=? WHERE id=?',
        [...data, chat.id],
      );
    }
  }

  @override
  List<Summary> history(String term, bool starred) => db
      .select(
        '''SELECT id,title,city,updated FROM chats WHERE starred>=?
       AND (instr(lower(title),lower(?))>0 OR instr(lower(turns),lower(?))>0)
       ORDER BY updated DESC,id DESC''',
        [starred ? 1 : 0, term, term],
      )
      .map<Summary>(
        (r) => (
          id: r['id'],
          title: r['title'],
          city: r['city'],
          updated: r['updated'],
        ),
      )
      .toList();

  @override
  Conversation open(int id) {
    final row = db.select('SELECT * FROM chats WHERE id=?', [id]).single;
    return Conversation(
      row['city'],
      id: id,
      title: row['title'],
      items: [for (final e in jsonDecode(row['turns'])) Exchange.read(e)],
    );
  }

  @override
  void rename(int id, String title) =>
      db.execute('UPDATE chats SET title=? WHERE id=?', [title, id]);
  @override
  void delete(int? id) {
    if (id == null) {
      db.execute('DELETE FROM chats');
    } else {
      db.execute('DELETE FROM chats WHERE id=?', [id]);
    }
  }

  @override
  List<Phrase> phrases() => db
      .select('SELECT * FROM shortcuts ORDER BY rowid DESC')
      .map<Phrase>((r) => (r['zh'], r['en']))
      .toList();
  @override
  void addPhrase(Phrase pair) => db.execute(
    'INSERT OR REPLACE INTO shortcuts VALUES(?,?)',
    [pair.$1, pair.$2],
  );
  @override
  void removePhrase(Phrase pair) =>
      db.execute('DELETE FROM shortcuts WHERE en=?', [pair.$2]);

  File file(String code) {
    final item = catalog.firstWhere((e) => e['code'] == code);
    return File('${folder.path}/${item['code']}-${item['version']}.sqlite');
  }

  @override
  List<Pack> packs() => [
    for (final item in catalog)
      (
        code: item['code'] as String,
        name: item['name'] as String,
        version: item['version'] as String,
        installed: file(item['code']).existsSync(),
        bytes: item['bytes'] as int,
      ),
  ];

  @override
  Future<void> install(String code) async {
    final item = catalog.firstWhere((e) => e['code'] == code);
    final dest = file(code);
    final temp = File('${dest.path}.part');
    try {
      if (item['url'] == null) {
        final data = await rootBundle.load('assets/data/$code.sqlite');
        await temp.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      } else {
        final url = Uri.parse(item['url']);
        if (url.scheme != 'https') throw '城市包地址无效';
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 15);
        try {
          final req = await client.getUrl(url);
          req.followRedirects = false;
          final response = await req.close().timeout(
            const Duration(seconds: 30),
          );
          if (response.statusCode != 200) throw '城市包下载失败';
          var length = 0;
          final output = await temp.open(mode: FileMode.write);
          try {
            await for (final bytes in response.timeout(
              const Duration(seconds: 30),
            )) {
              length += bytes.length;
              if (length > item['bytes']) throw '城市包大小不匹配';
              await output.writeFrom(bytes);
            }
          } finally {
            await output.close();
          }
        } finally {
          client.close(force: true);
        }
      }
      if (await temp.length() != item['bytes'] ||
          (await sha256.bind(temp.openRead()).first).toString() !=
              item['sha256']) {
        throw '城市包校验失败';
      }
      await CityPackSearch.search(temp.path, code, '交通');
      await temp.rename(dest.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  @override
  Future<void> remove(String code) async {
    if (code != 'general' && await file(code).exists())
      await file(code).delete();
  }

  @override
  Future<List<Source>> lookup(String code, String question) async {
    final result = <Source>[];
    for (final key in {code, 'general'}) {
      final pack = packs()
          .where((e) => e.code == key && e.installed)
          .firstOrNull;
      if (pack == null) continue;
      final hits = await CityPackSearch.search(file(key).path, key, question);
      for (final h in hits) {
        result.add((
          title: '${pack.name} · ${h.title}',
          body: String.fromCharCodes(h.content.runes.take(200)),
          date: h.checkedAt,
        ));
        if (result.length == 3) return result;
      }
    }
    return result;
  }
}
