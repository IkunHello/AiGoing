import 'dialogue.dart';

// A model may select an index, never supply UI copy or a spoken utterance.
List<Phrase> replyOptions(String source) {
  final q = source.toLowerCase().replaceAll('’', "'").trim();
  bool has(String pattern) => RegExp(pattern).hasMatch(q);
  if (has(r"\b(not|don't|can't|never|except|without|unless|instead)\b") ||
      '?'.allMatches(q).length > 1)
    return [];
  if (has(r'\b(window|aisle)\b.*\b(or|seat)\b') &&
      has(r'\b(choose|like|prefer|or|want)\b')) {
    return const [
      ('靠窗，谢谢。', 'A window seat, please.'),
      ('靠过道，谢谢。', 'An aisle seat, please.'),
      ('都可以。', 'Either is fine.'),
    ];
  }
  if (has(
    r'\bwhere\b.*\b(sit|seated)\b|\b(seating preference|prefer to sit)\b',
  )) {
    return const [
      ('靠窗，谢谢。', 'By the window, please.'),
      ('安静一点的地方。', 'Somewhere quiet, please.'),
      ('哪里都可以。', 'Anywhere is fine.'),
      ('这里可以吗？', 'Could I sit here?'),
    ];
  }
  if (has(r'\bwhat\b.*\b(to drink|drink would|beverage)\b')) {
    return const [
      ('水就好，谢谢。', 'Just water, please.'),
      ('我想来杯茶。', 'Tea, please.'),
      ('暂时不用，谢谢。', 'Nothing for now, thanks.'),
    ];
  }
  if (has(r'\b(cash or card|card or cash|how .*like to pay|how .*paying)\b')) {
    return const [
      ('刷卡，谢谢。', 'By card, please.'),
      ('我付现金。', "I'll pay in cash."),
      ('能用手机支付吗？', 'Can I pay with my phone?'),
    ];
  }
  if (has(
        r'\b(which|what)\b.*\b(prefer|would you like|do you like|do you want)\b',
      ) &&
      !has(
        r'\b(time|date|day|name|address|number|drink|size|room|seat|way|language|kind|type)\b',
      )) {
    return const [
      ('我想选这个。', "I'd like this one."),
      ('我想再看看。', "I'd like to look around a bit more."),
      ('你推荐哪个？', 'Which one would you recommend?'),
    ];
  }
  if (has(r'\b(do you have|have you made)\b.*\b(booking|reservation)\b')) {
    return const [
      ('有，我找一下订单。', 'Yes, let me find my booking.'),
      ('没有，还有空位吗？', 'No. Is there any availability?'),
      ('能帮我查一下吗？', 'Could you check for me?'),
    ];
  }
  if (has(r'\b(how|what)\b.*\b(help you|assist you|do for you)\b')) {
    return const [
      ('我想问个问题。', 'I have a question.'),
      ('我先自己看看，谢谢。', "I'm just looking, thanks."),
      ('可以帮我指一下路吗？', 'Could you give me directions?'),
    ];
  }
  if (has(
        r"^(would you like|do you need|do you want|shall i|can i get you|may i get you)\b",
      ) &&
      !has(
        r"\b(or|where|when|what|who|which|why|how|me to|you to|cancel|pay|sign|agree|confirm|charge)\b",
      )) {
    return const [
      ('好的，谢谢。', 'Yes, please.'),
      ('不用了，谢谢。', 'No, thank you.'),
      ('让我考虑一下。', 'Let me think about it.'),
    ];
  }
  return [];
}

List<Phrase> rankReplies(List<Phrase> bank, String output) {
  final answer = output.trim();
  if (!RegExp(r'^[1-9]$').hasMatch(answer)) return bank;
  final index = int.parse(answer) - 1;
  if (index >= bank.length) return bank;
  return [
    bank[index],
    for (var i = 0; i < bank.length; i++)
      if (i != index) bank[i],
  ];
}

// Sample once per completed utterance. Rebuilding the page never changes
// the visible choices. Only exact greetings tolerate missing word spaces.
({String zh, List<Phrase> choices})? smallTalk(String source) {
  final q = source
      .trim()
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'[?!.？]+$'), '')
      .trim();
  final greeting = q
      .replaceFirst(RegExp(r'^(?:hello|hey|hi)[,!]?[ ]+'), '')
      .replaceAll(' ', '');
  if (const {
    'whatsup',
    "what'sup",
    "what'snew",
    'whatsnew',
  }.contains(greeting)) {
    return (
      zh: '最近怎么样？',
      choices: ([
        ('没什么特别的，你呢？', 'Not much. How about you?'),
        ('一切都好！', 'All good!'),
        ('最近有点忙。', "I've been a little busy."),
        ('还是老样子。', 'Same as usual.'),
      ]..shuffle()).take(3).toList(),
    );
  }
  if (greeting == 'howwasyourday') {
    return (
      zh: '你今天过得怎么样？',
      choices: ([
        ('今天过得不错。', 'It was a good day.'),
        ('有点累，不过挺开心。', 'Tiring, but fun.'),
        ('挺平常的一天。', 'Just a normal day.'),
        ('挺好的，你呢？', 'Good, how was yours?'),
      ]..shuffle()).take(3).toList(),
    );
  }
  final zh = switch (greeting) {
    'howareyou' || 'howareyoudoing' => '你好吗？',
    'howareyoutoday' || 'howareyoudoingtoday' => "你今天过得怎么样？",
    'howareyoufeeling' || 'howareyoufeelingtoday' => '你现在感觉怎么样？',
    'howhaveyoubeen' || 'howhaveyoubeendoing' => '你最近过得怎么样？',
    "how'sitgoing" || 'howisitgoing' || 'howsitgoing' => '最近怎么样？',
    "how'syourdaygoing" || 'howisyourdaygoing' => '你今天过得怎么样？',
    _ => null,
  };
  if (zh == null) return null;
  final groups = <List<Phrase>>[
    [
      ('我很好，谢谢！', "I'm good, thanks!"),
      ('挺好的，谢谢关心。', "Pretty good, thanks for asking."),
      ('很不错！', "Doing great!"),
    ],
    [
      ('有点累，不过还好。', "A little tired, but I'm okay."),
      ('还行。', "Not bad."),
      ('我感觉还可以。', "I'm doing okay."),
    ],
    [
      ('我挺好的，你呢？', "I'm doing well. How about you?"),
      ('还不错，你呢？', "Pretty good. And you?"),
      ('一切顺利，你怎么样？', "All good here. How are things with you?"),
    ],
  ];
  return (
    zh: zh,
    choices: [for (final group in groups) (group..shuffle()).first],
  );
}

List<Phrase> conversationOptions(String input) {
  final q = input
      .toLowerCase()
      .trim()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'[?!.？]+$'), '');
  bool matches(String pattern) => RegExp(pattern).hasMatch(q);
  if (matches(
    r"^(?:how (?:is|was) your (?:trip|journey|flight|stay)|how's your (?:trip|stay)(?: going)?|how was the (?:trip|flight|journey))$",
  )) {
    return const [
      ('一切顺利，谢谢。', 'All good, thanks.'),
      ('有点累，不过挺值得的。', 'A little tiring, but worth it.'),
      ('总体还不错。', 'Pretty good overall.'),
      ('很棒，谢谢关心！', 'Great, thanks for asking!'),
    ];
  }
  if (matches(
    r"^(?:what do you think of|how do you like|how (?:is|was)) (?:your |the )?(?:food|meal|dish|dinner|lunch|breakfast)$",
  )) {
    return const [
      ('很好吃！', "It's delicious!"),
      ('味道比我习惯的重一些。', "The flavor is stronger than I'm used to."),
      ('挺不错的，谢谢。', 'Pretty good, thanks.'),
      ('我特别喜欢这个味道。', 'I really like the flavor.'),
    ];
  }
  if (matches(
    r"^(?:what are your plans|what do you (?:want|plan) to do|what would you like to do)(?: for)?(?: today| tomorrow| tonight| next| later)?$",
  )) {
    return const [
      ('我想在附近逛逛。', "I'd like to explore the area."),
      ('我还没计划好。', "I haven't decided yet."),
      ('有什么推荐吗？', 'What would you recommend?'),
      ('我想休息一下。', "I'd like to take a break."),
    ];
  }
  if (matches(
    r"^(?:what (?:kind of )?food do you like|what (?:do you want|would you like) to eat)$",
  )) {
    return const [
      ('我想尝尝当地菜。', "I'd like to try some local food."),
      ('清淡一点的就好。', 'Something light, please.'),
      ('我想看看菜单。', 'Could I see the menu?'),
      ('你推荐什么？', 'What would you recommend?'),
    ];
  }
  if (matches(
    r"^(?:what do you think|how do you feel) (?:of|about) (?:it|this|that|this place|the idea)$",
  )) {
    return const [
      ('我挺喜欢的。', 'I like it.'),
      ('我还不太确定。', "I'm not sure yet."),
      ('让我想一想。', 'Let me think about it.'),
      ('感觉不错，你觉得呢？', 'Seems good. What do you think?'),
    ];
  }
  return [];
}
