# 星匣相册（Starfolio）

基于 Flutter + Riverpod + Drift (SQLite/FTS5) + ML Kit 离线中文 OCR 构建的 Android 智能相册客户端。纯客户端直连阿里云百炼 OpenAI 兼容视觉模型 API，零自建后端，支持 100% 用户自定义分类体系、AI 智能命名与本地中文全文检索。

## 核心特性（Milestone 1 MVP）

- **100% 自定义分类规则**：零硬编码业务分类，支持分类 CRUD、拖拽排序决定多标签冲突优先级、排除边界、色标、目标目录与 0~3 张参考样图（支持 AI 提炼视觉锚点）。
- **本地离线 OCR 与隐私防线**：集成 ML Kit 中文离线模型（无需 GMS）；内置身份证校验位、银行卡 Luhn 与自定义敏感词拦截，命中照片严禁上传云端。
- **并发 AI 分类与断点续跑**：动态拼接固定前缀 System Prompt 提升上下文缓存命中；支持文件指纹去重、启动前预估费用确认、1~5 并发、指数退避重试、`CancelToken` 暂停/续跑与预算熔断。
- **本地毫秒级搜图**：Drift SQLite FTS5 (`trigram`) 联合索引 `suggested_name`、`tags`、`ocr_text`、`reason`、`display_name`，并对 1~2 字中文短词自动走 `LIKE` 兜底检索。
- **默认虚拟分类视图**：不改动磁盘原文件与文件名；内置 Dry-Run 试测工具与审阅队列（Inbox），人工修改写入 `is_manual_override = 1` 不被规则重跑覆盖。

## 技术栈

- **框架**：Flutter 3.47+ / Dart 3.13+ / Riverpod
- **数据库**：Drift + `sqlite3_flutter_libs`（SQLite FTS5 `trigram`）
- **相册与 OCR**：`photo_manager`、`google_mlkit_text_recognition`（捆绑中文模型）
- **网络与安全**：`dio`、`flutter_secure_storage`、`flutter_image_compress`

## 本地开发与验证

```bash
# 安装依赖
flutter pub get

# 生成 Drift 数据库代码
dart run build_runner build --delete-conflicting-outputs

# 静态检查与测试
flutter analyze
flutter test

# 构建 Android Debug 真包
flutter build apk --debug
```

## 文档索引

- [技术规格书](docs/SPEC.md)
- [架构设计与表结构](docs/ARCHITECTURE.md)
- [Prompt 编排、隐私防线与命名规范](docs/PROMPT_AND_PIPELINE.md)

## 里程碑进度

- **Milestone 1（已完成核心实现）**：工程搭建、Drift + FTS5、规则管理与 Dry-Run、百炼配置与连通性测试、增量扫描、离线中文 OCR + 隐私拦截、并发分类流水线、虚拟分类浏览、全文搜图与审阅队列闭环。
- **Milestone 2（待开发）**：Kotlin `MethodChannel` 四步原子物理移动/重命名事务 + `move_ledger` 一键撤销、低置信度参考样图二次复判、`workmanager` Wi-Fi + 充电后台增量扫描。
