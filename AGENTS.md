# Starfolio（星匣相册）AI 开发协作入口

Android 自用智能相册客户端（包名 `com.starfolio.album`），纯客户端直连阿里云百炼 OpenAI 兼容视觉 API，零自建后端。

## 锁定技术栈

- **框架与状态**：Flutter 3.47+ / Dart 3.13+ / Riverpod
- **数据库**：Drift (SQLite v2) + `sqlite3_flutter_libs` + FTS5 (`trigram`)
- **相册与离线 OCR**：`photo_manager`、`google_mlkit_text_recognition`（捆绑中文模型，不依赖 GMS）
- **网络与安全**：`dio`、`flutter_secure_storage`、`flutter_image_compress`、`shared_preferences`
- **后台与原生桥接**：`workmanager`（Wi-Fi + 充电约束）、Kotlin `MethodChannel`（`com.starfolio.album/file_ops`）

## 按需读取文档（单一事实来源）

| 涉及任务 | 先读文档 |
| --- | --- |
| 产品定位、兜底相册、视图范围、里程碑 | [docs/SPEC.md](docs/SPEC.md) |
| 分层结构、数据库表与 FTS5、状态机、原生桥接契约 | [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) |
| Prompt 编排、样图二次复判、隐私拦截与命名清洗 | [docs/PROMPT_AND_PIPELINE.md](docs/PROMPT_AND_PIPELINE.md) |
| 当前进度、验证基线、未完成待办与接棒入口 | [docs/devlog/PROGRESS.md](docs/devlog/PROGRESS.md) |
| 关键技术与体验决策原因（防回退踩坑） | [docs/devlog/DECISIONS.md](docs/devlog/DECISIONS.md) |
| 历史迭代变更与 Commit 索引 | [docs/devlog/CHANGELOG.md](docs/devlog/CHANGELOG.md) |

## 核心产品与工程红线

1. **零硬编码业务分类**：数据库仅预置不可删除的系统类 `uncategorized`（「待归类」）、`duplicates`（「重复与相似」）、`excluded`（「隐私与排除」）。
2. **扫描直入未分类**：增量扫描的新图/变动图先进入 `uncategorized`，自动 AI 分类从「待归类」取待处理图上传；人工覆盖（`is_manual_override = 1`）在规则重跑时始终保留。
3. **隐私硬拦截**：命中排除目录或本地 OCR 敏感正则（身份证校验位、银行卡 Luhn、自定义敏感词）的照片严禁上传云端。
4. **双色液态玻璃性能上限**：提供「晴空浅玻璃」「深空暗玻璃」（及跟随系统）。实时 `BackdropFilter` 仅限悬浮 Chrome（导航胶囊/侧边轨、搜索胶囊、顶栏动作胶囊、待审浮板、弹窗/抽屉），单屏活跃 Blur 控制在 ≤ 4 处；网格与列表卡片使用无 Blur 高透表面。
5. **toC 渐进式披露**：主设置页仅暴露高频项（API Key、隐私总开关、命名预设、外观、花费概览）；Base URL、模型名、阈值、并发、预算与 Tokens 明细收拢至次级折叠或弹窗。
6. **最小依赖与原生保护**：未获批准不新增第三方库；保留 `android/gradle.properties` 中的 `kotlin.incremental=false`（规避 Windows `C:` Pub 缓存与 `D:` 工程跨盘符冲突）。
7. **物理操作安全边界**：默认虚拟索引零改文件；首次触发物理移动/重命名才引导 `MANAGE_EXTERNAL_STORAGE`；`DCIM/Camera` 物理操作须弹风险确认并提供独立「仅虚拟分类」开关；全程写 `move_ledger` 支持一键撤销。

## 常用构建与验证命令（Windows PowerShell 5.1）

```powershell
# 拉取依赖（如受网络限制，仅在当前命令局部设置代理，勿改全局环境变量）
$env:HTTP_PROXY='http://127.0.0.1:7897'; $env:HTTPS_PROXY='http://127.0.0.1:7897'; flutter pub get

# 生成 Drift 数据库代码
dart run build_runner build

# 静态检查与全量测试
flutter analyze
flutter test --no-pub

# 构建 Debug APK（Gradle 需额外传入 JVM 代理参数）
$env:GRADLE_OPTS='-Dhttp.proxyHost=127.0.0.1 -Dhttp.proxyPort=7897 -Dhttps.proxyHost=127.0.0.1 -Dhttps.proxyPort=7897'
$env:JAVA_TOOL_OPTIONS=$env:GRADLE_OPTS
flutter build apk --debug --no-pub
```

## 每次开发收尾必做清单

1. 跑通 `flutter analyze`（0 issues）与 `flutter test --no-pub`；UI 改动须覆盖手机竖屏、平板竖屏、16:10 横屏、4:3 横屏及横屏软键盘态。
2. 更新 `docs/devlog/PROGRESS.md`（最新验证基线与下一步）与 `docs/devlog/CHANGELOG.md`（本轮变更摘要）；如有新的关键取舍或踩坑，追加至 `docs/devlog/DECISIONS.md`。
3. 严禁把技术文档、代码注释、Commit 信息混入聊天人设；严禁提交 API Key 或临时截图。
4. 按职责分批提交 Git Commit，并在交付说明中列明 Commit Hash 与分支。
