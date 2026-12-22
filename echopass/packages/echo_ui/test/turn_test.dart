import 'dart:convert';
import 'package:echo_ui/turn.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final spec = {
    'mode': 'number',
    'label_zh': '晚数',
    'unit_zh': '晚',
    'min': 1,
    'max': 30,
    'step': 1,
    'default': 1,
    'template_singular': 'One night',
    'template_plural': '{value} nights',
  };
  TurnResult parse(Object value) => parseTurn(
    jsonEncode({
      'translation': '住几晚？',
      'stepper': value,
      'suggested_card': 'hotel_address',
    }),
    {'nights': spec},
  );

  test('preset and singular/plural', () {
    final bar = parse({'preset': 'nights'}).controls.single;
    expect(bar.render(1).$2, 'One night');
    expect(bar.render(2).$2, '2 nights');
  });
  test('bad controls preserve translation and valid card', () {
    for (final bad in [
      {'preset': 'unknown'},
      {...spec, 'step': 0},
      {...spec, 'default': 31},
      [spec, spec, spec],
      [spec, {}],
    ]) {
      final turn = parse(bad);
      expect(turn.controls, isEmpty);
      expect(turn.card, 'hotel_address');
      expect(turn.translation, '住几晚？');
      expect(turn.replies, hasLength(3));
    }
    expect(parseTurn('{', {}).replies, hasLength(3));
  });
}
