# 星匣相册（Starfolio）

基于 Flutter + Riverpod + Drift (SQLite/FTS5) + ML Kit 离线中文 OCR 构建的 Android 智能相册客户端。纯客户端直连阿里云百炼 OpenAI 兼容视觉 API，零自建后端。

## 核心特性

- **双色液态玻璃体验**：支持「晴空浅玻璃」「深空暗玻璃」与跟随系统，悬浮玻璃胶囊导航栏/侧边轨 + 无 Blur 高透内容画廊层，兼顾通透光感与滚动流畅度。
- **toC 极简配置**：渐进式披露设置页，主界面只需填入 1 个 API Key 即可开箱使用；Base URL、模型名、阈值、并发、预算与 Tokens 明细收拢至次级折叠。
- **扫描直入「待归类」+ 100% 自定义分类**：零硬编码业务分类；增量扫描新图先进入「待归类」，自动 AI 分类从「待归类」取图上传，支持拖拽优先级、灵感标签与效果试测。
- **精准 + 相似去重虚拟相册**：内置「重复与相似」相册，结合 `file_hash` 与零依赖 64-bit dHash 自动聚类，支持自主勾选并经系统确认删除或忽略。
- **本地离线 OCR、隐私拦截与毫秒搜图**：集成 ML Kit 中文离线模型、身份证/银行卡校验拦截、FTS5 `trigram` + 1~2 字中文短词 `LIKE` 兜底检索。
- **Milestone 2 全量就绪**：参考样图低置信度二次复判、Kotlin 四步原子物理移动/重命名事务 + `move_ledger` 一键撤销 + `DCIM/Camera` 保护、`workmanager` Wi-Fi + 充电后台增量扫描。

## 文档索引

- **AI 开发协作入口**：[AGENTS.md](AGENTS.md)
- **蓝图与规范**：[SPEC.md](docs/SPEC.md) · [ARCHITECTURE.md](docs/ARCHITECTURE.md) · [PROMPT_AND_PIPELINE.md](docs/PROMPT_AND_PIPELINE.md)
- **动态开发记录**：[PROGRESS.md](docs/devlog/PROGRESS.md) · [DECISIONS.md](docs/devlog/DECISIONS.md) · [CHANGELOG.md](docs/devlog/CHANGELOG.md)

## 常用命令

```powershell
flutter pub get
dart run build_runner build
flutter analyze
flutter test --no-pub
flutter build apk --debug --no-pub
```
