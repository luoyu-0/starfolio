# 星匣相册架构设计

## 1. 客户端分层与目录结构

项目采用 Feature-first + 清晰数据/服务分层，确保状态流转可控且核心逻辑可脱离设备单测：

```text
lib/
├── main.dart                          # 应用入口与 ProviderScope
├── app/
│   ├── app.dart                       # MaterialApp 与主题绑定
│   └── app_shell.dart                 # 响应式主壳（窄屏 NavigationBar / 宽屏 NavigationRail）
├── core/
│   ├── constants/
│   │   └── system_categories.dart     # 系统兜底类 ID、默认模型/Endpoint/颜色/价格估算常量
│   ├── theme/
│   │   └── app_theme.dart             # 柔和浅色画廊风 / 深色暗房双主题
│   └── utils/
│       ├── naming_formatter.dart      # 命名模板渲染、非法字符清洗、UTF-8 字节安全截断、防重名
│       ├── privacy_guard.dart         # 身份证校验位、银行卡 Luhn、自定义敏感词拦截
│       └── prompt_builder.dart        # rule_set_hash、Prompt 编排与 JSON 容错解析
├── data/
│   ├── database/
│   │   ├── tables.dart                # Drift 表定义（Photos/Categories/Classifications/MoveLedger）
│   │   ├── app_database.dart          # DB 初始化、FTS5 虚表与全部 DAO 操作
│   │   └── app_database.g.dart        # Drift 代码生成文件
│   ├── models/
│   │   └── domain_models.dart         # 领域模型（CategoryRuleModel / SearchHit / DryRunResult 等）
│   ├── repositories/
│   │   └── settings_repository.dart   # SharedPreferences + FlutterSecureStorage 设置状态管理
│   └── services/
│       ├── bailian_api_client.dart    # OpenAI 兼容 API、退避重试、CancelToken、连通性与视觉锚点提炼
│       ├── image_compressor.dart      # 512px / 768px 缩略图硬件加速压缩
│       ├── media_scan_service.dart    # photo_manager 权限、相册列表、增量扫描与快速 file_hash
│       └── ocr_service.dart           # ML Kit 离线中文 OCR 封装
└── features/
    ├── albums/                        # 分类相册首页、分类详情多选页、照片详情页
    ├── inbox/                         # 审阅队列页（全部 / 未分类与低置信度 / 敏感拦截）
    ├── pipeline/                      # 并发分类流水线状态机与 Dry-Run 调度
    ├── rules/                         # 规则列表（拖拽排序/三档重跑）、编辑页、Dry-Run 试测页
    └── settings/                      # API 配置、隐私与排除目录、命名模板、主题与费用统计
```

## 2. 数据库与 FTS5 检索设计

### 2.1 `photos_fts` 虚表与同步策略

```sql
CREATE VIRTUAL TABLE IF NOT EXISTS photos_fts USING fts5(
  photo_id UNINDEXED,
  suggested_name,
  tags,
  ocr_text,
  reason,
  display_name,
  tokenize='trigram'
);
```

- 每次写入或更新 `classifications`、人工改分类或更新 `ocr_text` 时，在同一事务中执行 `DELETE FROM photos_fts WHERE photo_id = ?` 后重新 `INSERT`，保证索引与业务表强一致。
- **中文短词盲区兜底**：FTS5 `trigram` 以连续 3 个字符建倒排索引，因此长度 `< 3` 的查询词无法通过 `MATCH` 召回。检索方法 `searchPhotos(query)` 按空白分词：
  - 每个词条长度 `>= 3` 走 `photos_fts MATCH '"词条"'`；
  - 存在长度 `1~2` 的短词时走跨字段 `LIKE '%词条%'`（转义 `%`、`_`、`\`）；
  - 过滤 `status != 'missing'`，返回结果按更新时间倒序排列。

### 2.2 增量去重与规则变更重跑

- 增量扫描以 `(media_store_id, date_modified, file_size)` 识别变动，未变动的已索引记录跳过 OCR 与上传。
- 对新增或变动图计算快速指纹 `file_hash`（头部 64KB + 尾部 64KB + 文件大小 SHA-256）；若库中已存在同 `file_hash` 且 `rule_set_hash` 匹配的分类结果，直接复用结果而不重复请求 API。
- 规则变更产生新的 `rule_set_hash` 时提供三档选择：
  1. **仅对新图生效**：不重置旧图状态；
  2. **仅重跑未分类/低置信度图**：重置 `is_manual_override = false` 且（`category_id = 'uncategorized'` 或 `confidence < threshold`）的照片为 `pending`；
  3. **全量重跑**：重置所有非 `excluded`/`missing`/`sensitive` 且 `is_manual_override = false` 的照片为 `pending`。

## 3. AI 并发分类流水线状态机

```text
idle -> scanning -> readyToConfirm -> running <-> paused
                                         |-> budgetExceeded
                                         |-> completed
                                         |-> error
```

- **Generation Token 防重入**：每次启动或重置扫描/分类时递增 `_generation`，所有 `await` 前后校验代数一致，杜绝旧异步任务回写新状态。
- **启动前确认**：完成本地增量扫描后先展示待调用 API 张数与预估费用，经用户确认才进入 `running` 阶段。
- **有界并发与断点续跑**：使用 `1~5` 并发工作池与 `CancelToken`，每完成一张即落库 SQLite 与 `photos_fts`，中断或预算熔断后可无缝续跑。
- **隐私硬拦截**：命中排除目录直接标记 `excluded`；命中本地敏感正则直接标记 `sensitive` 并阻断云端上传。

## 4. Kotlin 原生文件桥接契约（Milestone 2 预留）

- **Channel 名称**：`com.starfolio.album/file_ops`
- **按需权限**：默认虚拟视图仅请求 `READ_MEDIA_IMAGES`（Android 13+）或 `READ_EXTERNAL_STORAGE`（Android 12-）；首次执行物理移动/重命名时再引导开启 Android 11+ `MANAGE_EXTERNAL_STORAGE`。
- **四步原子事务**：
  1. 目标路径冲突检测与自动 `_01`/`_02` 重名后缀处理；
  2. 先复制到目标路径（含新文件名），校验目标文件存在且字节数等于源文件后再删除源文件；
  3. 调用 `File.setLastModified(originalMtime)` 回写原时间戳；
  4. 调用 `MediaScannerConnection.scanFile()` 刷新新旧路径，同时写入 `move_ledger`。
- **计划方法接口**：`hasAllFilesAccess`、`requestAllFilesAccess`、`executeBatchOperations(ops)`、`revertBatchOperations(ledgerRows)`。
