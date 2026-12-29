import 'dart:convert';
import 'package:llamadart/llamadart.dart';

class LocalModels {
  LlamaEngine? _mt, _qwen, _active;
  final Future<String> Function(bool) path;
  LocalModels(this.path);

  Future<LlamaEngine> _open(bool assistant) async {
    final file = await path(assistant);
    return LlamaEngine.load(
      LlamaModel(ModelSource.path(file)),
      params: const ModelParams(
        contextSize: 2048,
        gpuLayers: 0,
        numberOfThreads: 4,
        numberOfThreadsBatch: 4,
      ),
    );
  }

  bool loaded(bool assistant) => (assistant ? _qwen : _mt) != null;
  Future<void> load(bool assistant) async {
    if (assistant) {
      _qwen ??= await _open(true);
    } else {
      _mt ??= await _open(false);
    }
  }

  void interrupt() => _active?.cancelGeneration();

  Future<void> close() async {
    final a = _mt, b = _qwen;
    _mt = _qwen = null;
    try {
      await a?.dispose();
    } finally {
      await b?.dispose();
    }
  }

  static String translation(
    String text,
    String from,
    String to,
    String language,
  ) {
    if (from == 'zh' || to == 'zh') {
      final target = to == 'zh' ? '简体中文' : language;
      return '将以下文本翻译为$target，注意只需要输出翻译后的结果，不要额外解释：\n\n$text';
    }
    return 'Translate the following segment into $language, without additional explanation.\n\n$text';
  }

  static String replies(
    String text,
    String translation,
    List<String> options,
  ) =>
      '''
对方说：${jsonEncode([text, translation])}
从以下选项中选出最贴切、自然的旅客答句。仅输出一个选项编号。
${[for (var i = 0; i < options.length; i++) '${i + 1}. ${options[i]}'].join('\n')}''';

  Stream<String> run(
    List<String> prompts, {
    required bool assistant,
    bool replies = false,
  }) async* {
    final engine = (assistant ? _qwen : _mt)!;
    _active = engine;
    try {
      String? selected;
      for (final prompt in prompts) {
        if ((await engine.tokenize(prompt)).length <= 1536) {
          selected = prompt;
          break;
        }
      }
      if (selected == null) throw '内容过长，请缩短后再试';
      final params = assistant
          ? GenerationParams(
              maxTokens: replies ? 1 : 400,
              temp: replies ? 0.15 : 0.55,
              penalty: replies ? 1.02 : 1.1,
              seed: replies ? 42 : null,
              topK: 20,
              topP: 0.8,
            )
          : const GenerationParams(
              maxTokens: 384,
              temp: 0.2,
              seed: 42,
              topK: 20,
              topP: 0.6,
              penalty: 1.05,
            );
      yield* engine
          .create(
            [
              LlamaChatMessage.fromText(
                role: LlamaChatRole.user,
                text: selected,
              ),
            ],
            enableThinking: false,
            params: params,
          )
          .textDeltas();
    } finally {
      _active = null;
    }
  }
}
