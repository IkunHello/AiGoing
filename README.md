# AiGoing · EchoPass

面向出境旅行的中英离线沟通助手。Flutter 原型支持按住说话、双向翻译、三条双语建议回复，以及七类场景的 70 张快说卡。

[开发与运行说明](echopass/README.md) · [技术方案](离线出海AI副驾_技术方案.md) · [产品策划案](离线出海AI副驾_产品策划案.md)

应用打包时内置 Gemma 4 E2B 和 Whisper Base，首次构建前需按开发说明准备权重。以下为 Flutter 使用示例数据渲染的界面，端侧推理尚待真机验证。

<img src="echopass/previews/conversation.png" width="320" alt="面对面对话"> <img src="echopass/previews/phrases.png" width="320" alt="旅行快说">

## 当前进度

- 已接入随包分发和首次使用自动准备模型的代码。本地已校验 157 个分块，合计约 2.63 GB。权重不随 Git 分发。首次构建前在 echopass 目录执行 `python tool/bundle_models.py`，脚本按固定版本下载并核验 SHA-256。
- 尚未完成 Android APK 打包、双端真机推理及飞行模式验收。
- [v1.2 增量方案第 10 节](离线出海AI副驾_技术方案.md#increment) 已覆盖智能调节器、随身资料卡和离线导游。上述功能处于设计阶段。下一步验证 Gemma 3n 单模型替换和 SQLite FTS5 中文检索，当前代码仍使用 Gemma 4 E2B。
