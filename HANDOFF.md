# AIGoing v1.5 本地测试 · 跨电脑开发交接

仓库 [IkunHello/AiGoing](https://github.com/IkunHello/AiGoing) · 分支 `main` · 实际应用目录 `echopass/`。首版内置模型。先读 [v1.4 计划与开发记录](V1.4.md)。用 `git log -1 --oneline` 确认拉到的提交。

## 当前版本 v1.5 · 数量档位与开放问答

英语译中文时，How many do you need 等通用数量问句与票数使用 1～99 档位，保留原有专用档位，改值后可播报和大字展示。[数量预览](echopass/previews/v1.5/quantity.png) · [问候预览](echopass/previews/v1.5/greeting.png)。howareyou 等完整问候从本地分组抽取三条双语答句，旅程、用餐、计划等已覆盖话题从本地候选抽取并由 Qwen 排序。不识别的问法仍可能只有译文。51 个高频意图、306 种问法、14 个档位。32 项交互测试、90 个页面预览、3 项数据校验通过。AIGoing-replies.apk 复用带音色的 ARM64 调试底包，签名、对齐、CRC、分块和新词典校验通过，未装机。SHA-256 cb4b79223d1bf5257f3c76c7743c8b7d5a62f1d715c6f45332421ee72e7f2994。

## v1.5 · 中英离线朗读修复

Android 8.0 及以上优先用本地 MeloTTS 中英混合单音色（约 60.6 MB）和 AAudio 输出。点击模型列表内中文、英文按钮分别试听。其他语种沿用系统离线语音，同语言回退允许不同地区。英文词典外词汇、专名和数字读法仍需实测。脚本和分块路径见 [开发说明](echopass/README.md)。

AIGoing-voice.apk 复用 ARM64 调试底包，SHA-256 为 32c15ae116e3b8fa54f054a7554b43daea2ff393cb3910b7d5de1a94c428ac9d。已覆盖安装在小米真机并启动。中英文试听分别向 AudioTrack 交付 91,352 和 72,704 帧，AAudio 正常关闭。未人工核验外放听感，每次试听需初始化模型，注意首次延迟。Windows 三段中英文合成均返回非静音波形。28 项 UI 测试、87 个状态、静态分析、签名、对齐、CRC 与分块内容检查通过。

## v1.5 · 首个测试包

移动端按最新决定移除 Gemma 及 flutter_gemma。翻译使用腾讯 HY-MT1.5 1.8B Q4_K_M，离线助手和推荐排序使用 Qwen3 0.6B Q8_0，均通过 llamadart 在本地运行。旧版 Python 桌面原型未迁移。当前权重目录为 echopass/assets/offline，构建步骤见 [开发说明](echopass/README.md)。

- [录音界面](echopass/previews/v1.5/streaming.png)持续显示原文。中英使用双语 Zipformer 在线解码接口（完全在端侧），其他语种及自动检测使用 Whisper Base 分段更新，停录复核。30 秒上限。尚需验证真机麦克风、语种切换、长句尾字和噪声表现。
- 译文独立流式显示。Who are you 和 Which one do you like 等命中本地审核短句。Qwen 自由生成测试出现跑题、复读和错误语言，因此普通英译中推荐只让模型选择本地候选编号，偏好只在本地排序，未命中可不出建议。对话中的事实回答可能出错，优先核对资料来源。继续扩展 reply_bank.dart 和测试。
- Windows 离线测试绕过短句库，一次冷加载并完成 Who are you 约 1.30 秒，下一句 Which one do you like 约 0.23 秒。三段中英混合音频结束前分别返回 17、9、14 次临时结果，有误识别。非 Android 性能结果。主工程和 UI 分析通过，28 项 UI 子包测试、3 项数据库测试、87 个界面状态渲染通过。
- E 盘本地 echopass/build/AIGoing-v1.5.apk 复用原生调试底包（app.echopass.repair），替换 Flutter 代码、模型资源及 ARM64 推理库。缺少完整 Android SDK，未完成 Gradle 源码构建。v2/v3 签名、zipalign、CRC、130 个分块及库清单通过检查，已在 USB 真机完成安装和启动。SHA-256 为 6d95f12f17f48ef5150e7af6a56fe785c8c0bbef5293d7e02387009d12114848。先验证 Android 原生加载、飞行模式翻译、切后台、内存与温度，再考虑发布。旧版已解压的 Gemma 不会被自动删除。
- [腾讯许可](echopass/assets/offline/HY-MT-LICENSE.txt)不覆盖欧盟、英国、韩国。公开分发前确认授权范围、运营主体披露和许可证要求。勿上传权重和签名。

## 旧版 v1.4 历史记录（不代表 v1.5 状态）

首页未听清或转写为空时保留原面板和上次译文，移除红字及重录、改用打字、用快说整行，保留权限提示。24 项测试、87 个状态渲染和静态分析通过。复用原生组件的调试包 echopass/build/AIGoing-quiet.apk 已通过签名、对齐及双模型校验，已通过 USB 安装到小米 Civi 4 Pro 并冷启动成功。

### 接手时先看这里

- 当前 375 × 812 模拟预览涵盖[首页](echopass/previews/quiet/0.png)、[侧栏](echopass/previews/quiet/1.png)、[录音](echopass/previews/quiet/22.png)、[翻译中](echopass/previews/quiet/4.png)、[译文](echopass/previews/quiet/5.png)和[未听清后](echopass/previews/quiet/24.png)。首页与侧栏不再提供历史入口。单麦克风支持点按和长按，点语言可切换方向或选择语种。模型状态在标题下方。
- 调试包标识为 `app.echopass.repair`，源码 Gradle 默认标识为 `app.echopass.mobile`。从新电脑常规构建会得到另一应用，不能假定能覆盖该调试包或继承数据。调试签名、原生底包、模型与 APK 不随仓库同步。
- 下一步优先在 USB 真机断网测试冷启动预热、输入「你好」、点按和长按录音、静音后保留译文、切换语言与权限拒绝。记录冷暖启动延迟、峰值 PSS 和闲置释放。尚需用完整 Android 工具链从源码重建验证，iOS 未验证。下文各旧包结果仅代表当时版本。

## 历史版本记录

### 上一版

[翻译中](echopass/previews/inline/4.png)与[译文](echopass/previews/inline/5.png)共用白色面板。首页只有录音期间显示光球，识别与翻译在面板内完成。UI 静态分析、24 项测试（含面板复用、原文坐标）、87 个状态渲染、签名、对齐和模型摘要均通过。echopass/build/AIGoing-inline.apk 已装机，SHA-256 为 7cbd7253921f571bcb68e01fb788662efb5ab38314ea78609d945242aa64a201。

## 麦克风改版

[首页](echopass/previews/mic/0.png)中央按钮使用 MicLens，保留点按与长按手势。[动效](echopass/previews/mic/motion.png)包含入场扫光、按压回弹和录音光圈，支持减少动态效果，未读取实时音量。echopass/build/AIGoing-mic.apk 沿用原生组件及调试签名，SHA-256 为 fd6c2894b849264ddec1b6eae1773422fa411b62c484ebc28fe06b34db56d356。静态分析、24 项交互、87 个界面状态、签名、对齐与模型摘要验证通过，未装机。

## 上一版

[首页](echopass/previews/no-history/0.png)已移除翻译历史拉手和手势。[侧栏](echopass/previews/no-history/1.png)仅文字，首项为「离线AI实时翻译」。已停止保存及读取翻译历史，旧表保留不动。多语言偏好和独立 AI 助手聊天不受影响。以下旧版本中的翻译历史说明已过时。

echopass/build/AIGoing-no-history.apk 采用原生组件复用及原调试签名，SHA-256 为 63780e49b63f68a206da3032377072a28f33414e11b6f15daa6368f92dad9261。已验证静态分析、24 项交互、2 项数据库测试、87 个模拟状态、APK 签名、对齐和模型摘要。尚未安装此版。

## AIGoing 上一版多语言版

[左侧抽屉](echopass/previews/languages/1.png)、[源语言](echopass/previews/languages/2.png)、[目标语言](echopass/previews/languages/87.png)、[搜索](echopass/previews/languages/88.png)。20 种可选语言。手动选择、置顶和最近使用写入 language_settings。旧 translations 表迁移至 translation_pairs，按原文及语言对去重。切换目标语言用原文重译。中英以外使用 Gemma 文本提示、Whisper 语言码与系统本地音色，不生成中英专用建议。切换到对侧已选语言会交换方向。

echopass/build/AIGoing-multilingual.apk 使用原调试包的原生组件和签名，摘要 37a0239b66be5a72f18c2df241df4d04607afc0e608ad597fbf56532edb132bb。通过静态分析、25 项 UI 测试、3 项数据库测试、89 个状态渲染与签名及权重验证。本版未装机，需真机验证语种质量、语音和升级。

## AIGoing 上一版调试包

[首页](echopass/previews/aigoing/0.png) 标题 AiGoing，左上[菜单](echopass/previews/aigoing/1.png)，右上[模型](echopass/previews/aigoing/45.png)。按需加载，状态由 NativeEngine 通知，无自动预热。[录音](echopass/previews/aigoing/22.png)光球为循环动画，不读取音量。输入面板下拉或点底部横条进入[翻译历史](echopass/previews/aigoing/85.png)，上滑横条返回。记录保存在 travel_tools.sqlite 的 translations 表，跳过已遮盖和数字核对失败的结果，按原文和方向去重。[清除历史](echopass/previews/aigoing/86.png)保留收藏，与助手聊天分开。

echopass/build/AIGoing.apk 使用上版原生组件和调试证书，包名 app.echopass.repair，SHA-256 为 68d91fb4b08f06ba8f143834899428b6870def1838480004cd32a41ebace3463。两包静态分析、24 项交互测试、2 项数据库测试、87 个模拟状态及 APK 签名、对齐、资源摘要通过。此版本未安装，仍需真机检查升级、手势与录音动效。

## 上一版单麦克风改版

该版界面以 [首页](echopass/previews/single-mic/0.png)、[输入](echopass/previews/single-mic/3.png)、[酒店回复](echopass/previews/single-mic/5.png)、[译文](echopass/previews/single-mic/16.png)、[录音](echopass/previews/single-mic/22.png) 为准，替代旧双录音键。用户要求参考谷歌翻译录屏，保留雾蓝视觉。上方整块编辑，点击粘贴才读剪贴板，命中本地短句显示预览，其他输入确认后调用模型。底部切换方向，单麦克风支持点按和长按，两侧快说与随身卡。录屏的相机、手写、实时同传未新增。

UI 静态分析、23 项测试及 85 张模拟状态渲染通过。Windows 复用上版原生组件生成 echopass/build/EchoPass-v1.4-single-mic-arm64.apk，包名和签名与 Echo 修复版一致，SHA-256 为 9a57038fc0ca6b373face84a913b37e2654b2767ff0a172f2fb764b15d36bd34。未安装，待验证软键盘、录音按住与松开、方向切换及横向小屏布局。下文真机推理记录来自上版。

## 新电脑的第一条 AI 指令

> 阅读 AGENTS.md、HANDOFF.md 和 echopass/README.md。先核对当前 Git 状态和工具链，运行 echo_ui 单线程测试，确认 375 × 812 首页和助手页。不要主动启动 Android 模拟器。根据当前目标继续开发，保留已有改动。区分测试替身、桌面模型实测和手机真机结果。

## 用户和产品背景

目标用户是独自出行或带家人出境的中文旅客。在酒店前台、餐厅和出租车上，他们需要单手操作，并随时能把手机递给对方看。在飞机或地铁里，用户需要离线问答和可核对的旅行资料。核心离线能力计划免费，城市包首个免费、额外城市可用联网激励广告解锁是早期商业化设想，尚无权益或广告实现。

初版是中英翻译与固定快说。v1.2 规划了动态回复、本地随身资料卡和城市检索。v1.3 将离线导游合并到通用 AI 助手，入口放在首页左上角菜单。实际运行代码使用 **Gemma 4 E2B**。旧规格中的 Gemma 3n、参考图中的 32B 均未切换。当前不需要第二份大语言模型。

## v1.4 第一批改动

模型打包前在开发机串行准备。没有添加用户端下载。普通英语来话先检查敏感场景与资料遮盖，再用整句匹配 50 类 300 种问法，命中可直接出译文、档位或随身卡入口。未命中采用单次 JSON Lines 推理，译文核对后逐条追加建议。新录音可中断建议。资源检查扩展至翻译，低内存和后台请求释放。DevTools 事件及未实现项见 [迭代记录](V1.4.md)。

**真机排查进展**　旧 ARM64 Debug APK（约 2.97 GB，157 块）在小米 Civi 4 Pro 首页输入「你好」时触发 BackendInitException。权重摘要正常。GPU 张量缓冲区初始化失败，CPU 拒绝权重偏移。详见 [真机记录](V1.4.md#usb-debug)。

当前源码固定 Gemma 4 E2B 的 6e5c4f1e 权重，Android 选择 CPU，其他平台保留原后端策略。Windows 已校验 9 + 155 个分块。原 APK 热重载同一推理路径并使用独立测试文件后，真机「你好」返回 Hello。热重载仅对当前进程有效。正式覆盖升级仍需按[开发说明](echopass/README.md)使用原签名构建。

Windows 已生成并行调试包 `echopass/build/EchoPass-v1.4-fixed-arm64.apk`（不入 Git），3,073,581,409 字节，SHA-256 为 `2df8f9f05675bae969fe8408ebbebff6cf11cb31b91f68cca15619cbdcf49848`。复用哈希核对过的原 APK 原生组件，重新编译 Flutter kernel，更新资源、清单和模型分块，以 Windows 调试证书签名。仅此包使用 app.echopass.repair（Echo 修复版），与旧包数据隔离，工程默认包名未改。通过 V2/V3、16 KB 对齐、CRC 和双模型摘要验证。首次 USB 安装受限，解锁后重试成功。小米 Civi 4 Pro 已完成并排安装、首次展开、进程重启和真实 CPU 推理，手机模型 SHA-256 一致。首次引擎创建 6076 ms、生成 930 ms，进程重启后引擎创建 405 ms，连续两次生成 935 / 1245 ms。飞行模式与语音尚未验证。

## v1.3 基础体验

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
| 首页 → 对话 | [ui.dart](echopass/packages/echo_ui/lib/ui.dart)、[turn.dart](echopass/packages/echo_ui/lib/turn.dart)、[dialogue.dart](echopass/packages/echo_ui/lib/dialogue.dart) | 文字自动判断中英，可手动切换。双向按住说话，最长 30 秒。非直出普通英语来话一次流式生成 JSON Lines，敏感场景单独翻译并给澄清句。数字核对主要比较阿拉伯数字。 |
| 对话 → 快捷回复 | [turn.dart](echopass/packages/echo_ui/lib/turn.dart)、[本地偏好与随身卡](echopass/lib/travel_tools_store.dart) | 按场景统计风格选择，影响生成和排序。长期记录仅保存风格计数，可重置。 |
| 菜单 → 随身卡 | [卡片界面](echopass/packages/echo_ui/lib/travel_tools.dart)、[本地存储](echopass/lib/travel_tools_store.dart) | 支持多卡管理和意图推荐。卡片原文独立保存，用户确认后出示。匹配到的已保存卡片内容在翻译请求中会被遮盖。 |
| 酒店晚数、点餐、时间 | [预设字典](echopass/assets/data/presets.json)、[light.dart](echopass/packages/echo_ui/lib/light.dart) | 12 种预设，最多两条。时间以 30 分钟为步长，档位用完整目标句。数字范围与模板在客户端校验。 |
| 快说 → 场景或我的 | [ui.dart](echopass/packages/echo_ui/lib/ui.dart)、[assistant_store.dart](echopass/lib/assistant_store.dart) | 七类 70 句及三条澄清语。助手消息菜单可编辑并加入「我的」，支持按需展示、朗读与撤销移除。 |
| 菜单 → 离线 AI 助手 | [聊天界面](echopass/packages/echo_ui/lib/assistant.dart)、[数据与提示词](echopass/packages/echo_ui/lib/assistant_data.dart)、[历史和知识库](echopass/packages/echo_ui/lib/assistant_library.dart) | 语音转文字后可编辑发送。支持流式、停止、重试、继续、复制、朗读、展示、送入翻译、收藏和临时对话。收藏筛选含收藏的会话。实时问题先走关键词规则，覆盖有限。 |
| 离线知识库 | [目录清单](echopass/assets/data/catalog.json)、[检索](echopass/lib/local_data.dart)、[本地库](echopass/lib/assistant_store.dart) | 通用旅行 8 条，东京 4 条。通用包首次初始化，东京包手动安装。查当前城市及通用包，最多合并 3 条，引用保存在回答里。两份文件是小型起步资料。 |
| 设备推理 | [main.dart](echopass/lib/main.dart)、[engine.dart](echopass/lib/engine.dart)、[Android](echopass/android/app/src/main/kotlin/app/echopass/mobile/MainActivity.kt)、[iOS](echopass/ios/Runner/AppDelegate.swift) | 共享 Gemma，Whisper Base 转写，系统音色朗读。聊天最多取 5 轮，按字符及 token 预算缩短，模型窗口 2048。按内存情况空闲 30/90/180 秒或离开聊天时请求释放。聊天有内存与温度检查，低配整机保护仍需补测。 |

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
| UI 包 22 个测试，含 375 × 812 的 85 个界面状态和三张 2× 导出 | 固定数据下验证三种交互、偏好提示、本地档位兜底、资料遮盖、小屏大字号及异常恢复 |
| 本机 SQLite 存储测试和 Python 三组数据测试 | 验证旧酒店卡单次迁移、多卡增删改、偏好重开与清除，及城市数据生成。上一轮已验证助手历史、收藏和 FTS5 查询 |
| Android Flutter 与 Kotlin 编译、iOS Swift 语法检查 | Android ARM64 Debug 含模型打包和签名验证完成。iOS 未执行完整构建 |
| Windows Python + LiteRT LM，真实 Gemma 权重，CPU 两线程 | 本机英译中及结合东京条目的问路回答成功。移动端插件另需验证 |
| 本机完成 164 个权重分块的 SHA-256 校验 | 模型可由脚本重建。Git 不含权重、Flutter SDK、Android SDK 或安装包 |

早期小型原型 APK 不含本轮模型，请使用 v1.4 内置版。尚未生成 IPA。旧机器曾在安卓模拟器与多项下载并发运行时卡死重启，根因未知。后续按用户要求用低负载方式验证。Windows Python 原型和 Flutter 移动端代码位于不同入口。原机 SDK 在被忽略的 `.dev/`，不要照抄绝对路径。

## 建议接下来的开发顺序

1. **先验证真实设备闭环。** 用 USB 安卓真机完成安装、飞行模式首次准备。依次验证文字、录音、TTS、助手首字、停止后重试、切回翻译、后台及分档空闲释放。记录冷启动、峰值内存、持续运行 30 分钟温度和失败原因。iOS 用 Mac 和真机单独验证。检查渠道对超大包的限制、签名、许可及备份排除。Android release 目前沿用调试签名。
2. **验证并扩展随身卡。** [迁移 SQL](echopass/assets/data/profile_v1.sql) 与 Profiles 仓库已有，已完成多张随身卡的编辑、选择和大字展示，以及对话意图推荐。后续验证日期联动、多卡优选和真机上的亮度与方向体验。助手使用独立数据库。按[技术方案第 10 节](离线出海AI副驾_技术方案.md#increment)落地，增加敏感数据不进入提示词和日志的测试。
3. **扩充可信知识。** 将正式包源资料、授权、更新日期与生成脚本纳入版本控制。当前 `tool/fixtures/tokyo.json` 是独立测试样本，与两份内置 SQLite 数据不同。远端安装逻辑支持清单中的 HTTPS 地址和摘要，当前清单仅有随包资源。待做正式托管、签名清单、断点续传、版本升级和更多城市。
4. **继续验证助手。** 重点检查长中文输入、语音权限、模型超时和异常退出、低内存及高温时的恢复。翻译页面与聊天页面的资源降级策略需要分别验证。历史和收藏量大时测试检索性能。切换模型或升级插件前先做兼容性回归。

构建环境、模型传输和命令见[开发说明](echopass/README.md)。
