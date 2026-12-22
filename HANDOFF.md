# EchoPass v1.3 · 跨电脑开发交接

仓库 [IkunHello/AiGoing](https://github.com/IkunHello/AiGoing) · 分支 `main` · 实际应用目录 `echopass/`。本轮在 v1.3 离线助手基础上完成三种现场交互和出发前准备流程。用 `git log -1 --oneline` 确认拉到的提交。

## 新电脑的第一条 AI 指令

> 阅读 AGENTS.md、HANDOFF.md 和 echopass/README.md。先核对当前 Git 状态和工具链，运行 echo_ui 单线程测试，确认 375 × 812 首页和助手页。不要主动启动 Android 模拟器。根据当前目标继续开发，保留已有改动。区分测试替身、桌面模型实测和手机真机结果。

## 用户和产品背景

目标用户是独自出行或带家人出境的中文旅客。在酒店前台、餐厅和出租车上，他们需要单手操作，并随时能把手机递给对方看。在飞机或地铁里，用户需要离线问答和可核对的旅行资料。核心离线能力计划免费，城市包首个免费、额外城市可用联网激励广告解锁是早期商业化设想，尚无权益或广告实现。

初版是中英翻译与固定快说。v1.2 规划了动态回复、本地随身资料卡和城市检索。v1.3 将离线导游合并到通用 AI 助手，入口放在首页左上角菜单。实际运行代码使用 **Gemma 4 E2B**。旧规格中的 Gemma 3n、参考图中的 32B 均未切换。当前不需要第二份大语言模型。

## v1.3 最新体验与开发进度

- 首页改为「面对面对话」。两枚录音键分别用于我说中文和对方说英语，支持长按和点按。录音失败保留上一轮结果，并提供重录、打字、系统设置或快说入口。
- 「出发前检查」分开显示文字翻译、语音翻译与中英本地音色的准备状态。模型可一键分两步准备。可用空间不足时提示预计缺口。检测到文件和音色后，仍需用户通过飞行模式试说和试听验证。
- 快说和回复卡点正文静默亮字，点喇叭直接播报。快说提供「我的」「最近使用」和常驻「求助」。最近使用为本次应用会话内记录，个人快说移除后可撤销。
- 首页和快说可打开酒店名片，菜单的「随身卡」可管理多张酒店、目的地、返程航班、过敏与忌口卡。识别到相关问句时推荐相应类别，用户点按确认后大字出示。旧酒店名片一次性迁移到独立的 `travel_tools.sqlite`。
- 快捷回复按场景离线累计风格选择（直接、礼貌、澄清），用于后续候选生成和排序。可在菜单中重置，仅持久化计数。档位器支持本地 12 项预设，识别到常见英文问法时可以在模型漏报或输出不可用时给出经过校验的控件。
- 助手用具体旅行问题引导提问。回答区区分通用建议、引用本地资料、实时信息限制和资料降级。降级到资料时提供查看资料，不显示继续生成按钮。
- 三张最新预览来自当前 Flutter 界面。旧版 MasterGo 和 84 张静态图保留为设计基线。 [三种现场交互](echopass/previews/interaction/)

## 现在可以从哪些地方接手

| 用户路径 | 实现与入口 | 边界 |
|---|---|---|
| 首页 → 对话 | [ui.dart](echopass/packages/echo_ui/lib/ui.dart)、[turn.dart](echopass/packages/echo_ui/lib/turn.dart)、[dialogue.dart](echopass/packages/echo_ui/lib/dialogue.dart) | 文字自动判断中英，可手动切换。双向按住说话，最长 30 秒。普通英语来话一次生成 JSON，敏感场景单独翻译并给澄清句。数字核对主要比较阿拉伯数字。 |
| 对话 → 快捷回复 | [turn.dart](echopass/packages/echo_ui/lib/turn.dart)、[本地偏好与随身卡](echopass/lib/travel_tools_store.dart) | 按场景统计风格选择，影响生成和排序。长期记录仅保存风格计数，可重置。 |
| 菜单 → 随身卡 | [卡片界面](echopass/packages/echo_ui/lib/travel_tools.dart)、[本地存储](echopass/lib/travel_tools_store.dart) | 支持多卡管理和意图推荐。卡片原文独立保存，用户确认后出示。匹配到的已保存卡片内容在翻译请求中会被遮盖。 |
| 酒店晚数、点餐、时间 | [预设字典](echopass/assets/data/presets.json)、[light.dart](echopass/packages/echo_ui/lib/light.dart) | 12 种预设，最多两条。时间以 30 分钟为步长，档位用完整目标句。数字范围与模板在客户端校验。 |
| 快说 → 场景或我的 | [ui.dart](echopass/packages/echo_ui/lib/ui.dart)、[assistant_store.dart](echopass/lib/assistant_store.dart) | 七类 70 句及三条澄清语。助手消息菜单可编辑并加入「我的」，支持按需展示、朗读与撤销移除。 |
| 菜单 → 离线 AI 助手 | [聊天界面](echopass/packages/echo_ui/lib/assistant.dart)、[数据与提示词](echopass/packages/echo_ui/lib/assistant_data.dart)、[历史和知识库](echopass/packages/echo_ui/lib/assistant_library.dart) | 语音转文字后可编辑发送。支持流式、停止、重试、继续、复制、朗读、展示、送入翻译、收藏和临时对话。收藏筛选含收藏的会话。实时问题先走关键词规则，覆盖有限。 |
| 离线知识库 | [目录清单](echopass/assets/data/catalog.json)、[检索](echopass/lib/local_data.dart)、[本地库](echopass/lib/assistant_store.dart) | 通用旅行 8 条，东京 4 条。通用包首次初始化，东京包手动安装。查当前城市及通用包，最多合并 3 条，引用保存在回答里。两份文件是小型起步资料。 |
| 设备推理 | [main.dart](echopass/lib/main.dart)、[engine.dart](echopass/lib/engine.dart)、[Android](echopass/android/app/src/main/kotlin/app/echopass/mobile/MainActivity.kt)、[iOS](echopass/ios/Runner/AppDelegate.swift) | 共享 Gemma，Whisper Base 转写，系统音色朗读。聊天最多取 5 轮，按字符及 token 预算缩短，模型窗口 2048。空闲 120 秒或离开聊天时请求释放。聊天有内存与温度检查，低配整机保护仍需补测。 |

会话和个人快说使用应用私有目录中的 `assistant.sqlite`。搜索和删除在本地执行，临时对话跳过持久化。清空对话不会清空已保存的快说。新电脑不会获得用户个人记录。

## 设计交付

用户最终确认的是**雾蓝柔光**。首页有蓝色光球、半透明白色胶囊和底部两个录音按钮。旧深色版、白底声波版和 Python 桌面预览只作历史参考。

- [完整状态图与编号](echopass/previews/v1.3/README.md)对应 MasterGo 文件 AiGoing，文档 ID `213450067490384`，页面 ID `M`。在图层搜索 `v1.3 雾蓝柔光版`。01 首页，02 侧边菜单，07 酒店回复，31 快说，46 资源，66–84 为 AI 助手和我的快说。
- 84 张画板均收到生成成功及图片导入回执。每张为完整 Flutter 渲染图，按钮、文本没有独立图层，也没有原型连线。参考图使用测试数据、模拟状态栏及 Windows 字体，真机可能有字体和安全区差异。
- 新电脑需要编辑 MasterGo 时，在已登录的客户端打开目标文件并确认本地 MCP 服务。原配置在客户端使用 `npx -y @mastergo/vibe-mcp@latest --url=http://127.0.0.1:30678`。Git 只同步源文件与画面快照，设计文件由 MasterGo 管理。

## 验证记录与风险

| 已执行 | 能证明什么 |
|---|---|
| Flutter 3.38.9，主工程与 UI 包分别执行静态分析 | Dart 源码及测试分析通过 |
| UI 包 13 个测试，含 375 × 812 的 85 个界面状态和三张 2× 导出 | 固定数据下验证三种交互、偏好提示、本地档位兜底、资料遮盖、小屏大字号及异常恢复 |
| 本机 SQLite 存储测试和 Python 三组数据测试 | 验证旧酒店卡单次迁移、多卡增删改、偏好重开与清除，及城市数据生成。上一轮已验证助手历史、收藏和 FTS5 查询 |
| Android Flutter 与 Kotlin 编译、iOS Swift 语法检查 | Android 仅做代码编译，检查时排除了模型分块校验任务。iOS 未执行完整构建 |
| Windows Python + LiteRT LM，真实 Gemma 权重，CPU 两线程 | 本机英译中及结合东京条目的问路回答成功。移动端插件另需验证 |
| 上一台电脑完成 157 个权重分块的 SHA-256 校验 | 模型可由脚本重建。Git 不含权重、Flutter SDK、Android SDK 或安装包 |

早期原型曾生成 ARM64 Debug APK。该包早于本轮改动。v1.3 完整 APK 与 IPA 尚未生成，本机缺少模型分块。旧机器曾在安卓模拟器与多项下载并发运行时卡死重启，根因未知。后续按用户要求用低负载方式验证。Windows Python 原型和 Flutter 移动端代码位于不同入口。原机 SDK 在被忽略的 `.dev/`，不要照抄绝对路径。

## 建议接下来的开发顺序

1. **先验证真实设备闭环。** 用 USB 安卓真机完成构建、安装、飞行模式首次准备。依次验证文字、录音、TTS、助手首字、停止后重试、切回翻译、后台及两分钟释放。记录冷启动、峰值内存、持续运行 20 分钟温度和失败原因。iOS 用 Mac 和真机单独验证。检查渠道对超大包的限制、签名、许可及备份排除。Android release 目前沿用调试签名。
2. **验证并扩展随身卡。** [迁移 SQL](echopass/assets/data/profile_v1.sql) 与 Profiles 仓库已有，已完成多张随身卡的编辑、选择和大字展示，以及对话意图推荐。后续验证日期联动、多卡优选和真机上的亮度与方向体验。助手使用独立数据库。按[技术方案第 10 节](离线出海AI副驾_技术方案.md#increment)落地，增加敏感数据不进入提示词和日志的测试。
3. **扩充可信知识。** 将正式包源资料、授权、更新日期与生成脚本纳入版本控制。当前 `tool/fixtures/tokyo.json` 是独立测试样本，与两份内置 SQLite 数据不同。远端安装逻辑支持清单中的 HTTPS 地址和摘要，当前清单仅有随包资源。待做正式托管、签名清单、断点续传、版本升级和更多城市。
4. **继续验证助手。** 重点检查长中文输入、语音权限、模型超时和异常退出、低内存及高温时的恢复。翻译页面与聊天页面的资源降级策略需要分别验证。历史和收藏量大时测试检索性能。切换模型或升级插件前先做兼容性回归。

构建环境、模型传输和命令见[开发说明](echopass/README.md)。
