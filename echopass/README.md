# EchoPass · 中英离线旅行副驾

这是第一轮开发原型。使用 Flutter 3.38.9、Android API 24+ 或 iOS 16+。运行前准备 Android SDK 或完整 Xcode。应用不包含模型权重。

```sh
export PATH="$HOME/opt/echopass/flutter/bin:$PATH"
export JAVA_HOME="$(/usr/libexec/java_home -v 17)"
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
flutter pub get
dart analyze
(cd packages/echo_ui && flutter pub get && flutter test)
dart packages/echo_ui/tool/check.dart
flutter run
```

## 首次使用

1. 无模型时打开「快说」，从七类场景的 70 张双语卡中选一句，点击进入外文大字页。朗读需要本机英语音色。
2. 从 [LiteRT 社区仓库](https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/tree/main) 获取 `gemma-4-E2B-it.litertlm`，从 [whisper.cpp 仓库](https://huggingface.co/ggerganov/whisper.cpp/tree/main) 获取多语言 `ggml-base.bin`。核对来源与文件摘要后保存至手机。仅在「离线包」导入可信原件。文件选择器可能产生缓存，预留多份文件的空间。
3. 在「对话」选择方向，输入短句并点击发送，或长按底部按钮录音。松手后转写，最长 30 秒。英语输入先翻译，再请求三组双语回复。中文输入只翻译。建议回复需核对后再点按。清空按钮可清除历史。
4. 飞行模式冷启动重复以上流程。分别检查录音权限、静音、录音中切后台、缺音色、缺模型、连续 20 分钟发热及内存。未验证的机型不得标称完全离线可用。

## 当前边界

- `lib/engine.dart` 对接原生插件，`packages/echo_ui/lib/dialogue.dart` 管理提示词、卡片和输出校验。仅在内存保留最近两轮选择。没有用户账号或云端翻译。
- 目前导入只检查文件名和体积，未实现摘要验证、下载续传、资源修复或切换。替换权重需要清除应用数据。未做连续字幕、菜单 OCR、行程工具、数据库或支付。
- 敏感词规则覆盖有限，回复可能有误。请勿用于医疗判断或自动回答出入境问题。系统音色是否完全离线需在目标设备验证。
- `packages/echo_ui/test/widget_test.dart` 使用替身引擎验证界面，不衡量模型效果。发布前还需要真机测量延迟和隐私检查。

## Android 构建排障

本机使用 JDK 17、Gradle 8.14、NDK 28.2.13676358 和 CMake 3.22.1。若 Google Maven 连接失败，可以从项目根目录执行以下命令，仅对该次构建启用阿里云和华为云 Maven 镜像。首次执行前需由 Flutter 生成本机的 android/local.properties。

```sh
(cd android && ./gradlew -I ../tool/android-mirrors.gradle assembleDebug)
```

## 界面预览

[餐厅对话](previews/conversation.png) · [旅行快说](previews/phrases.png)

预览由 Flutter 测试渲染，使用固定示例数据。在本机可通过 `cd packages/echo_ui && flutter test test/preview.dart` 重新生成。
