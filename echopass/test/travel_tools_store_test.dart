import 'dart:io';

import 'package:echo_ui/travel_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import '../lib/travel_tools_store.dart';

void main() {
  test('language preferences work without translation history tables', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    LocalTravelTools(db);
    SqlLanguageSettings(db).storeSetting('direction', 'zh:ja');
    expect(SqlLanguageSettings(db).setting('direction'), 'zh:ja');
    expect(
      db.select(
        "SELECT name FROM sqlite_master WHERE name IN ('translation_pairs','translations')",
      ),
      isEmpty,
    );
  });

  test(
    'migrates old hotel once, keeps separate cards, and reopens preferences',
    () {
      final directory = Directory.systemTemp.createTempSync('echopass-tools-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final path = '${directory.path}/travel.sqlite';
      var db = sqlite3.open(path);
      var store = LocalTravelTools(db);
      store.importHotel('Old hotel', 'Original street 47');
      store.importHotel('Old hotel', 'Original street 47');
      store.saveCard((
        id: null,
        kind: CardKind.hotel,
        title: 'Second hotel',
        content: 'Hill street 84',
      ));
      store.saveCard((
        id: null,
        kind: CardKind.destination,
        title: 'Train station',
        content: 'Station street 9',
      ));
      store.recordSelection('酒店', ReplyStyle.polite);
      store.recordSelection('酒店', ReplyStyle.clarify);
      expect(store.preferredStyle('酒店'), isNull);
      store.recordSelection('酒店', ReplyStyle.polite);
      db.close();

      db = sqlite3.open(path);
      addTearDown(db.close);
      store = LocalTravelTools(db);
      final hotels = store.cards(kind: CardKind.hotel);
      expect(hotels.map((card) => card.title), ['Second hotel', 'Old hotel']);
      expect(
        store.cards(kind: CardKind.destination).single.title,
        'Train station',
      );
      expect(store.preferredStyle('酒店'), ReplyStyle.polite);
      expect(store.preferredStyle('交通'), isNull);
      store.saveCard((
        id: hotels.first.id,
        kind: hotels.first.kind,
        title: hotels.first.title,
        content: 'Updated street 112',
      ));
      expect(
        store.cards(kind: CardKind.hotel).first.content,
        'Updated street 112',
      );
      store.deleteCard(hotels.last.id!);
      store.importHotel('Old hotel', 'Original street 47');
      expect(store.cards(kind: CardKind.hotel), hasLength(1));
      store.clearPreferences();
      expect(store.preferredStyle('酒店'), isNull);
      expect(store.cards(), hasLength(2));
    },
  );
}
