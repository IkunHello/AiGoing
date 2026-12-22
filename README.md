# AiGoing · EchoPass

面向中文出境旅客的离线沟通助手。旅客可以听懂对方、调好自己的回复、把外语亮给对方看，也可以在飞行模式下用本地 AI 查询已安装的旅行资料。

**换电脑接手请先读 [HANDOFF.md](HANDOFF.md)**，再按[开发与测试说明](echopass/README.md)运行。AI 编程工具可从 [AGENTS.md](AGENTS.md) 进入。

<img src="echopass/previews/v1.3/01.png" width="220" alt="对话首页"> <img src="echopass/previews/v1.3/07.png" width="220" alt="调节酒店晚数"> <img src="echopass/previews/v1.3/66.png" width="220" alt="离线 AI 助手">

[查看全部 84 张界面与状态](echopass/previews/v1.3/README.md) · [原始产品策划](离线出海AI副驾_产品策划案.md) · [技术方案 v1.2](离线出海AI副驾_技术方案.md)

## v1.3 开发进度

- 首页支持中英文字输入、双向按住说话、12 种回复调节预设、朗读和大字展示。
- 左上角菜单可进入「离线 AI 助手」「旅行快说」「离线资源」。助手支持多轮问答、停止、资料引用、历史搜索、收藏和临时对话。可将答复编辑为个人快说。
- Gemma 4 E2B 与 Whisper Base 的权重在构建前准备。仓库提供下载和校验脚本，模型共约 2.63 GB。仅做 UI 开发可跳过下载。
- 已通过 Flutter 组件测试、SQLite 集成测试和静态分析。图中使用测试数据。Android、iOS 的安装、端侧推理和飞行模式验收仍待真机完成。

v1.3 是产品迭代名称，应用清单仍为 `0.1.0+1`。仓库中的开发版尚未发布。
