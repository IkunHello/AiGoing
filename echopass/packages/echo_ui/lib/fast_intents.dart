import 'dialogue.dart';
import 'turn.dart';

// Exact utterances only. Keep negation, numbers and all internal punctuation.
String _key(String text) => text
    .trim()
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceFirst(RegExp(r'[?.!]$'), '')
    .trim();

class FastIntents {
  final _index = <String, Json>{};

  FastIntents(List rows) {
    for (final Json row in rows) {
      for (final String form in row['forms']) {
        final key = _key(form);
        if (key.isEmpty || _index.containsKey(key)) {
          throw FormatException('Duplicate or empty fast intent: $key');
        }
        _index[key] = row;
      }
    }
  }

  TurnResult? lookup(String text, Json dictionary) {
    final row = _index[_key(text)];
    if (row == null) return null;
    final String? preset = row['preset'];
    if (preset != null && !dictionary.containsKey(preset)) return null;
    final suggestions = <Phrase>[
      for (final pair in row['answers']) (pair[0] as String, pair[1] as String),
    ];
    return (
      translation: row['zh'] as String,
      card: row['card'] as String?,
      controls: preset == null
          ? <Adjustment>[]
          : adjustmentsFor([preset], dictionary, []),
      replies: preset == "quantity" || preset == "tickets"
          ? <Phrase>[]
          : {...suggestions, ...clarify}.take(preset == null ? 3 : 2).toList(),
    );
  }
}
