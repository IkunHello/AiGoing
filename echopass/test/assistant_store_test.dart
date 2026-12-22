import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:echo_ui/assistant_data.dart';
import 'package:echopass/assistant_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'sqlite packs, citations, private mode, saved phrases and deletion',
    () async {
      final dir = Directory.systemTemp.createTempSync('echo-chat-');
      final catalog = jsonDecode(
        File('assets/data/catalog.json').readAsStringSync(),
      );
      final messenger = binding.defaultBinaryMessenger;
      messenger.setMockMessageHandler('flutter/assets', (message) async {
        final name = utf8.decode(message!.buffer.asUint8List());
        if (!name.startsWith('assets/data/')) return null;
        return ByteData.sublistView(File(name).readAsBytesSync());
      });
      LocalAssistant connect() => LocalAssistant(
        sqlite3.open('${dir.path}/assistant.sqlite'),
        dir,
        catalog,
      );
      var store = connect();
      addTearDown(() {
        store.db.close();
        messenger.setMockMessageHandler('flutter/assets', null);
        dir.deleteSync(recursive: true);
      });
      await store.install('general');
      await store.install('jp-tokyo');
      final docs = await store.lookup('jp-tokyo', '羽田机场进城');
      expect(docs.first.title, contains('东京'));
      final item = Exchange('从机场进城', answer: '问路', star: true, sources: docs);
      store.save(Conversation('general', temporary: true, items: [item]));
      expect(store.history('', false), isEmpty);
      final thread = Conversation('jp-tokyo', items: [item]);
      store.save(thread);
      store.addPhrase(('问路', 'Which way?'));
      store.db.close();
      store = connect();
      expect(store.history('问路', true).single.id, thread.id);
      expect(store.open(thread.id!).items.first.sources, docs);
      store.rename(thread.id!, '出发');
      expect(store.open(thread.id!).title, '出发');
      await store.remove('jp-tokyo');
      expect(
        (await store.lookup('jp-tokyo', '机场')).first.title,
        contains('通用'),
      );
      store.delete(null);
      expect(store.history('', false), isEmpty);
      expect(store.phrases().single.$2, 'Which way?');
    },
  );
}
