# 星匣相册架构设计

## 1. 客户端分层与目录结构

```text
lib/
├── main.dart                                  # 应用入口、Workmanager 初始化与 ProviderScope
├── app/
│   ├── app.dart                               # MaterialApp 与双色液态玻璃主题绑定
│   ├── app_shell.dart                         # 悬浮玻璃胶囊底栏 (<720dp) / 悬浮玻璃侧边轨 (>=720dp)
│   └── providers.dart                         # 全局 Riverpod Provider 与数据版本触发器
├── core/
│   ├── constants/system_categories.dart       # 系统兜底类 ID、阈值与默认配置常量
│   ├── theme/app_theme.dart                   # 晴空浅玻璃 / 深空暗玻璃双色 ThemeExtension
│   └── utils/
│       ├── naming_formatter.dart              # 模板渲染、非法字符清洗、UTF-8 字节安全截断
│       ├── perceptual_hash.dart               # 零依赖 64-bit dHash、汉明距离与并查集聚类
│       ├── privacy_guard.dart                 # 身份证校验位、银行卡 Luhn、自定义敏感词
│       └── prompt_builder.dart                # rule_set_hash、Prompt 编排与 JSON 容错解析
├── data/
│   ├── database/
│   │   ├── tables.dart                        # Drift v2 表结构
│   │   └── app_database.dart                  # 迁移、FTS5 同步、去重、物理账本 DAO
│   ├── models/domain_models.dart              # 领域模型（含 DuplicateGroup / MoveLedgerItem）
│   ├── repositories/settings_repository.dart  # SharedPreferences + FlutterSecureStorage
│   └── services/
│       ├── background_sync_service.dart       # workmanager Wi-Fi + 充电后台增量扫描
│       ├── bailian_api_client.dart            # OpenAI 兼容 API、退避重试、样图二次复判
│       ├── image_compressor.dart              # 512px / 768px 缩略图压缩
│       ├── media_scan_service.dart            # 增量扫描（直入未分类）+ fileHash & dHash
│       ├── native_file_ops_service.dart       # com.starfolio.album/file_ops MethodChannel
│       ├── ocr_service.dart                   # ML Kit 离线中文 OCR
│       └── physical_organizer_service.dart    # 批量物理整理、相机保护与账本撤销编排
├── shared/widgets/
│   ├── asset_thumbnail.dart                   # 异步缩略图加载与内存缓存
│   ├── liquid_glass.dart                      # LiquidGlassBackground / Surface / GlassSurfaceCard
│   └── section_card.dart                      # 通用卡片与空状态占位
└── features/
    ├── albums/                                # 相册首页、分类详情（含物理整理）、照片详情、去重页
    ├── pipeline/                              # 并发分类（含样图二次复判与自动物理整理）与 Dry-Run
    ├── rules/                                 # 分类规则列表、编辑页（含灵感标签）、效果试测
    └── settings/                              # toC 精简设置页、物理整理记录与一键撤销页
```

## 2. 数据库 schema v3 与检索设计

- **`photos`**（v2 新增 `perceptual_hash`、`duplicate_group_id`、`duplicate_kind`、`duplicate_ignored`）：增量扫描新图先写入 `status = 'pending'` 并同时关联 `classifications(category_id = 'uncategorized')`。
- **`categories`**（v3 新增 `pinned`、`cover_media_store_id`）：零硬编码业务类，仅预置 `uncategorized`、`duplicates`、`excluded`。
- **`classifications`**：保存主/次分类、置信度、建议标题、理由、标签、`is_manual_override` 与 Token 统计。
- **`move_ledger`**：记录 `batch_id`、`photo_id`、`action_type`、`src_path`、`dst_path`、`original_mtime`、`moved_at`、`reverted_at`。
- **`photos_fts`（FTS5 `tokenize='trigram'`）**：联合索引 `suggested_name`、`tags`、`ocr_text`、`reason`、`display_name`；`>= 3` 字走 `MATCH`，`1~2` 字自动走 `LIKE` 兜底；结合 `SearchQueryParser` 离线解析中文时间词与维度（截图/GIF/横竖屏/含文字）。

## 3. Kotlin 原生四步原子物理事务（`com.starfolio.album/file_ops`）

| 方法 | 说明 |
| --- | --- |
| `hasAllFilesAccess` | Android 11+ 检查 `Environment.isExternalStorageManager()` |
| `requestAllFilesAccess` | 按需跳转系统「所有文件访问权限」设置页 |
| `getExternalStorageRoot` | 获取主外部存储根路径（供构造 `Pictures/Sorted/<分类>`） |
| `executeBatchOperations` | 四步事务：① 冲突检测与 `_01`/`_02` 后缀 → ② 复制并校验字节一致后删源 → ③ `setLastModified(originalMtime)` → ④ `MediaScannerConnection.scanFile` |
| `revertBatchOperations` | 逆向四步事务还原至原目录与原文件名并回写 `originalMtime` |
| `sharePhoto` | 基于 `MediaStore` ContentUri 组装 `Intent.ACTION_SEND` 调起系统分享面板 |

## 4. 后台增量任务（`workmanager`）

- 任务名：`starfolio_periodic_incremental_scan`
- 约束条件：`NetworkType.unmetered`（仅 Wi-Fi）+ `requiresCharging: true`（仅充电）
- 行为：在独立 Isolate 中初始化 Drift 数据库与 `MediaScanService`，增量扫描新图落入「待归类」并刷新去重聚类（不自动消耗云端 Token 上传，避免后台意外计费）。
