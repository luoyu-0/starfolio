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

## 2. 数据库 schema v4 与检索设计

- **`photos`**（v2 新增 `perceptual_hash`、`duplicate_group_id`、`duplicate_kind`、`duplicate_ignored`；v4 新增 `media_type`、`duration_ms`、`trashed_at`）：增量扫描新图先写入 `status = 'pending'` 并同时关联 `classifications(category_id = 'uncategorized')`；视频以 `media_type = 'video'`、`status = 'video'` 入库且不写入 `classifications`；软删除写入 `trashed_at` 进入虚拟回收站。
- **`categories`**（v3 新增 `pinned`、`cover_media_store_id`）：零硬编码业务类，仅预置 `uncategorized`、`duplicates`、`excluded`（「全部照片」「回收站」「视频」均为纯虚拟视图标识）。
- **`classifications`**：保存主/次分类、置信度、建议标题、理由、标签、`is_manual_override` 与 Token 统计。
- **`move_ledger`**：记录 `batch_id`、`photo_id`、`action_type`、`src_path`、`dst_path`、`original_mtime`、`moved_at`、`reverted_at`。
- **`photos_fts`（FTS5 `tokenize='trigram'`）**：联合索引 `suggested_name`、`tags`、`ocr_text`、`reason`、`display_name`；`>= 3` 字走 `MATCH`，`1~2` 字自动走 `LIKE` 兜底；结合 `SearchQueryParser` 离线解析中文时间词与维度（截图/GIF/横竖屏/含文字）。

## 3. Kotlin 原生四步原子物理事务与媒体桥接（`com.starfolio.album/file_ops`）

| 方法 | 说明 |
| --- | --- |
| `hasAllFilesAccess` | Android 11+ 检查 `Environment.isExternalStorageManager()` |
| `requestAllFilesAccess` | 按需跳转系统「所有文件访问权限」设置页 |
| `getExternalStorageRoot` | 获取主外部存储根路径（供构造 `Pictures/Sorted/<分类>` 与 `Movies/Starfolio`） |
| `executeBatchOperations` | 四步事务：① 冲突检测与 `_01`/`_02` 后缀 → ② 复制并校验字节一致后删源 → ③ `setLastModified(originalMtime)` → ④ `MediaScannerConnection.scanFile` 并回传新 `mediaStoreId` |
| `revertBatchOperations` | 逆向四步事务还原至原目录与原文件名并回写 `originalMtime` |
| `sharePhoto` / `shareMedia` | 基于 `MediaStore` ContentUri 组装 `Intent.ACTION_SEND` 调起系统分享面板（支持图片 `image/*` 与视频 `video/*`） |
| `shareMediaBatch` | 基于 `Intent.ACTION_SEND_MULTIPLE` 与 `ClipData` 批量分享多张图片/视频（单项自动回退 `shareMedia`） |
| `openVideo` | 通过 `MediaStore` ContentUri / `FileProvider` 拉起系统或第三方视频播放器（仅作为应用内播放器失败时的手动兜底） |
| `queryFolderOpeners` / `openFolderWithOption` | 动态枚举已安装文件管理器（含已安装时的 MT 管理器官方定位适配与系统选择器兜底）并按用户选择打开目标目录/定位文件 |

## 3.1 应用内视频播放、外部选图与 `DocumentsProvider` 契约

- **`com.starfolio.album/video_player`（`InlineVideoPlayerHandler.kt`）**：零依赖原生 `TextureRegistry + Surface + MediaPlayer` 应用内视频播放，支持 `create` / `play` / `pause` / `seekTo` / `setMuted` / `getState` / `dispose` / `disposeAll`。
- **`com.starfolio.album/external_picker`（`ExternalPickerActivity` + `ExternalPickerHandler.kt`）**：注册 `ACTION_PICK` 与 `ACTION_GET_CONTENT`（含 `CATEGORY_OPENABLE`，支持 `image/*` 与 `video/*`、单选/多选），独立任务栈不打乱主相册；直达 `ExternalMediaPickerPage`（虚拟相册 + 系统文件夹 + 离线搜索），确定后附带 `FLAG_GRANT_READ_URI_PERMISSION` 回传 MediaStore Content URI。
- **`StarfolioDocumentsProvider`（`content://com.starfolio.album.documents`）**：只读挂载至 Android SAF 系统文件选择器（`ACTION_OPEN_DOCUMENT`），暴露「全部照片」「视频」「已启用自定义分类」「待归类」，支持标准 SQLite `LIKE` 搜索、最近文档与缩略图管道；严禁暴露 `excluded` 分类、敏感拦截项与回收站。

## 4. 后台增量任务（`workmanager`）

- 定时本地扫描任务：`starfolio_periodic_incremental_scan`（无充电/Wi-Fi 约束，支持 `15 分钟 / 1 小时 / 6 小时` 三档频率，仅执行本地增量扫描与去重聚类，不调用云端 AI）。
- 后台自动 AI 整理任务：`starfolio_periodic_auto_classify`（独立三档模式：`off` 取消 / `charging_wifi` 每小时检查且仅充电+Wi-Fi / `realtime` 前台感知 `PhotoManager` 变更与恢复后 2.5s 防抖触发 + 后台每 15 分钟联网兜底，每轮最多 20 张）。
- 编辑保存原生桥接：`FileOpsHandler.saveEditedImage` 默认在 Android 10+ 走 `MediaStore` `IS_PENDING` 原子写入（免除全盘文件管理权限）；确认覆盖原图时先写临时文件校验再原子替换并刷新 `MediaStore`。
- 数据库 schema v5：`photos` 新增 `is_favorite` 列（幂等补齐），支撑跨图片与视频的「我的收藏」虚拟相簿（`__favorites__`）。
