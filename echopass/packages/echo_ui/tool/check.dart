import '../lib/dialogue.dart';

void main() {
  const valid =
      '[{"zh":"室内","target":"Inside"},{"zh":"室外","target":"Outside"},{"zh":"哪里安静","target":"Which is quieter?"}]';
  if (parseReplies(valid).first.$1 != '室内') throw StateError('valid');
  for (final bad in [
    '[]',
    valid.substring(0, 30),
    valid.replaceFirst('Outside', 'Inside'),
    'null',
    'not json',
  ]) {
    if (!identical(parseReplies(bad), clarify)) throw StateError('invalid');
  }
  if (!sensitive('Any allergies?', '餐厅') ||
      !sensitive('What is the purpose of your visit?', '机场') ||
      sensitive('Where to?', '交通'))
    throw StateError('scene');
  if (cards.length != 7 || cards.values.any((list) => list.length != 10))
    throw StateError('cards');
  print('Dialogue checks passed');
}
