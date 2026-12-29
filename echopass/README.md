# EchoPass 开发与复现

[项目首页](../README.md) · [跨电脑交接](../HANDOFF.md) · [快捷回复与随身卡预览](previews/interaction/) · [历史状态图](previews/v1.3/README.md)

## 1. 新电脑先跑界面

使用 Git、Flutter 3.38.9、Dart SDK ^3.10.8。以下从存放项目的父目录开始。首次获取依赖需要联网。UI 子包可在没有权重、手机和模拟器时开发。

```sh
git clone https://github.com/IkunHello/AiGoing.git
cd AiGoing/echopass/packages/echo_ui
flutter --version
flutter doctor -v
flutter pub get
dart analyze lib test
flutter test --no-pub -j 1 -r expanded test/widget_test.dart test/turn_test.dart test/travel_tools_test.dart test/performance_test.dart
dart tool/check.dart
```

原机环境变量为 `PUB_HOSTED_URL=https://pub.flutter-io.cn` 和 `FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn`，锁文件里有对应源地址。按本机网络设置。首次运行原生插件可能需要访问 GitHub。

### 生成界面快照

当前目录保持在 `echopass/packages/echo_ui/`。设置 `FLUTTER_ROOT` 指向实际 SDK 目录。以下 PowerShell 示例使用 SDK 的 flutter.bat。

```powershell
$env:FLUTTER_ROOT = Split-Path (Split-Path (Get-Command flutter.bat).Source)
flutter test --no-pub -j 1 -r expanded test/preview.dart
```

Windows 默认微软雅黑，macOS 默认苹方。其他环境可设置 `PREVIEW_FONT` 指向支持中英日文的字体文件。状态图输出到 `echopass/build/light-preview/`，文件编号见 `names.json`。三张最新交互另以 750 × 1624 输出到 `echopass/build/interaction-previews/`。仓库和 MasterGo 画板编号从 01 开始，更新时需加一。

界面验收优先覆盖三条路径。出发前完成离线准备和试说。在前台听完问题后调节回复，分别测试静默大字和朗读。麦克风不可用时切换到打字或快说。首页和快说可再次打开本地酒店名片。菜单「随身卡」可管理酒店、目的地、返程航班和过敏忌口卡。对话识别到相关意图后，确认要出示的卡片再亮给对方。回复风格偏好只保存本地计数，可从菜单重置。

## 2. 主工程与数据库

从上面的 UI 包回到 `echopass/`，运行以下命令。数据脚本使用 Python 3.10+ 和 SQLite FTS5。

```sh
cd ../..
flutter pub get
dart analyze lib test
flutter test --no-pub --no-test-assets -j 1 -r expanded test/assistant_store_test.dart test/travel_tools_store_test.dart
python -B tool/test_data.py
python -B tool/build_city_pack.py
```

数据库测试直接读取磁盘上的内置资料，跳过大型资源复制。llamadart 和 sqlite3 的构建钩子可能首次下载主机原生库。Python 脚本生成 `build/samples/tokyo.sqlite` 测试样本。移动端安装的是 `assets/data/catalog.json` 登记的 `general.sqlite` 和 `jp-tokyo.sqlite`，修改后需更新版本、字节数和 SHA-256。

## 3. 权重与真机构建

在 echopass/ 下执行 `python tool/bundle_models.py`，需安装 Python 与 curl。串行校验并生成 assets/offline 下的 Whisper Base、HY-MT1.5 1.8B Q4_K_M、Qwen3 0.6B Q8_0、Zipformer 中英流式识别和 MeloTTS 中英朗读模型分块，共 139 块、2,180,102,892 字节。可用 `python tool/bundle_models.py --local-dir <两份GGUF所在目录>` 导入匹配校验值的原始文件。换机也可以复制该目录下的 .chunk 再跑脚本校验。保留同目录许可和声明文件，详见 [HY-MT 条款](assets/offline/HY-MT-LICENSE.txt)。

`dart run tool/check_local_models.dart <两份GGUF所在目录>` 可在电脑绕过短句库直接测试翻译、候选排序和问答。仅对开发机计时，不代表手机。新版 Flutter 客户端不读取旧 assets/models 的 Gemma 权重。

- Android 使用 JDK 17、compileSdk 36、minSdk 24、Gradle 8.14 和 AGP 8.11.1。原生依赖涉及 NDK 28.2.13676358 与 CMake 3.22.1。首次由 Flutter 生成本机配置。若缺少 Gradle 启动文件，可用已安装的 Gradle 8.14 在 android 目录执行 `gradle wrapper --gradle-version 8.14 --distribution-type bin`，保留已有分发摘要。可选镜像脚本为 `tool/android-mirrors.gradle`。
- iOS 目标 16.0+，需要 macOS、完整 Xcode、CocoaPods 和设备签名。
- 使用 `flutter devices` 查找 USB 真机，执行 `flutter run -d <设备ID>`。安卓 ARM64 调试构建可用 `flutter build apk --debug --target-platform android-arm64`。这些为待验证路径，Android release 当前仍使用调试签名。

## 4. 旧桌面原型

Preview.cmd 为独立的旧版 Python 原型，依赖原 Gemma 环境。v1.5 请使用上面的 Dart 工具测试推理，使用第 1 节的 Flutter 测试查看界面。
