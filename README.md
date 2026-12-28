# AIGoing · 离线旅行助手

面向中文出境旅客的离线沟通助手。旅客可以听懂对方、调好自己的回复、把外语亮给对方看，也可以在飞行模式下用本地 AI 查询已安装的旅行资料。

**换电脑接手请先读 [HANDOFF.md](HANDOFF.md)**，再按[开发与测试说明](echopass/README.md)运行。AI 编程工具可从 [AGENTS.md](AGENTS.md) 进入。

当前首页支持整块输入、单麦克风录音和语言切换。识别、翻译和结果共用白色面板，没听清时保留原内容。[查看本版界面](echopass/previews/quiet/)

<img src="echopass/previews/quiet/0.png" width="220" alt="翻译首页"> <img src="echopass/previews/quiet/22.png" width="220" alt="录音"> <img src="echopass/previews/quiet/5.png" width="220" alt="译文">

### 快捷回复与随身卡

<img src="echopass/previews/interaction/01-快捷回复.png" width="220" alt="三条双语快捷回复"> <img src="echopass/previews/interaction/02-档位器.png" width="220" alt="住宿晚数档位器"> <img src="echopass/previews/interaction/03-酒店随身卡.png" width="220" alt="酒店随身卡大字展示">

[快捷回复与随身卡预览](echopass/previews/interaction/) · [历史设计状态图](echopass/previews/v1.3/README.md) · [原始产品策划](离线出海AI副驾_产品策划案.md) · [技术方案](离线出海AI副驾_技术方案.md)

## v1.4 开发中

[离线性能迭代计划与进度](V1.4.md) · 首版内置模型。新增高频整句直出、译文优先的流式建议、动态释放和分阶段计时。真机性能待测。

| 功能 | 当前实现 |
|---|---|
| 快捷回复 | 展示三条双语建议。按场景在本地学习直接、礼貌或澄清风格，可从菜单重置。点正文静默亮字，点喇叭朗读。 |
| 档位器 | 12 种本地预设，每轮最多两个。常见英语问法可在模型漏报时补出控件，调整后立即更新英文回复。 |
| 随身卡 | 支持管理酒店、目的地、返程航班和过敏忌口卡。命中对话意图时提示对应类别，点按确认后大字出示。原酒店名片自动迁移。 |
| 面对面对话 | 支持文字、双向长按或点按录音。出发前可检查文字翻译、语音翻译和离线音色。录音失败保留上一轮结果，可改用打字或快说。 |
| 离线助手 | 支持多轮问答、资料查找、历史、收藏和临时对话，目前内置通用旅行与东京起步资料。 |

三张图由当前 Flutter 界面用示例数据渲染，尺寸为 750 × 1624。静态分析、22 项 Flutter 测试、SQLite 迁移与持久化测试、3 项数据测试已通过。v1.4 安卓 ARM64 调试包已完成内置模型打包和签名校验。安卓、iOS 安装及飞行模式真机验收仍待完成。移动端模型共约 2.63 GB，构建前按开发说明准备。

v1.4 是产品迭代名称，应用清单仍为 `0.1.0+1`。仓库中的开发版尚未发布。
