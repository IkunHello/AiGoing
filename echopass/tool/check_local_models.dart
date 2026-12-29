import 'dart:io';
import '../lib/local_models.dart';

/// Run from echopass with "dart run tool/check_local_models.dart <gguf-dir>".
/// This bypasses the phrasebook so latency includes actual model generation.
Future<void> main(List<String> args) async {
  final dir = Directory(args.single).absolute;
  final ai = LocalModels(
    (assistant) async =>
        '${dir.path}/${assistant ? 'Qwen3-0.6B-Q8_0.gguf' : 'HY-MT1.5-1.8B-Q4_K_M.gguf'}',
  );
  Future<void> run(
    String input, {
    bool assistant = false,
    bool replies = false,
  }) async {
    final timer = Stopwatch()..start();
    await ai.load(assistant);
    final load = timer.elapsedMilliseconds;
    int? first;
    final text = StringBuffer();
    await for (final delta in ai.run(
      [input],
      assistant: assistant,
      replies: replies,
    )) {
      if (delta.isNotEmpty) first ??= timer.elapsedMilliseconds;
      text.write(delta);
    }
    print(
      'load=$load first=$first total=${timer.elapsedMilliseconds} ms $text',
    );
    if (text.toString().trim().isEmpty || text.toString().contains('<think>'))
      exitCode = 1;
  }

  try {
    await run(LocalModels.translation('Who are you?', 'en', 'zh', 'Chinese'));
    await run(
      LocalModels.translation('Which one do you like?', 'en', 'zh', 'Chinese'),
    );
    await run(LocalModels.translation('我预订了三晚，不是四晚。', 'zh', 'en', '英语'));
    await run(LocalModels.translation('駅まで歩いて何分ですか？', 'ja', 'zh', 'Chinese'));
    await run(
      LocalModels.replies('Which one do you like?', '你喜欢哪一个？', [
        'I prefer this one.',
        'Either is fine.',
      ]),
      assistant: true,
      replies: true,
    );
    await run(
      LocalModels.replies('Where would you like to sit?', '你想坐哪里？', [
        'By the window, please.',
        'Somewhere quiet, please.',
      ]),
      assistant: true,
      replies: true,
    );
    await run('用中文简要解释什么是登机口。', assistant: true);
  } finally {
    await ai.close();
  }
}
