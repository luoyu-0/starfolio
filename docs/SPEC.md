# 星匣相册（Starfolio）技术规格书

## 1. 项目定位与边界

- **目标平台**：Android 自用客户端（包名 `com.starfolio.album`，`minSdk 26`，无需兼顾 iOS 限制）。
- **部署架构**：纯客户端直连**阿里云百炼 OpenAI 兼容 API**，零自建后端服务器。
- **核心能力**：
  1. **100% 用户自定义分类体系**：零硬编码业务分类，用户可随时增删改分类名称、自然语言判定描述、排除边界、冲突优先级、参考样图与目标目录。
  2. **AI 自动分类 + 有意义重命名 + 本地全文检索**：单次视觉模型调用同步产出主/次分类、置信度、有意义标题、理由与标签，结合本地离线中文 OCR 实现毫秒级搜图（按文字、标签、标题、画面理由）。
  3. **默认虚拟分类视图 + 可选/手动物理整理**：默认只建本地索引（零改动磁盘原文件与文件名）；Milestone 2 支持按需开启自动物理移动/重命名或手动批量执行，全程带事务账本与一键撤销。

## 2. 技术栈

| 层级 | 选型 | 说明 |
| --- | --- | --- |
| 客户端框架 | Flutter + Riverpod | 状态管理与异步任务调度 |
| 本地数据库 | Drift (SQLite) + FTS5 (`trigram`) | `sqlite3_flutter_libs` 捆绑 SQLite，确保 FTS5 `trigram` 全机型可用 |
| 相册读取 | `photo_manager` | 增量读取 `MediaStore` 与原生尺寸缩略图 |
| 本地离线 OCR | `google_mlkit_text_recognition` | 显式集成 `com.google.mlkit:text-recognition-chinese` 离线包，不依赖 GMS |
| 网络与凭据 | `dio` + `flutter_secure_storage` | `CancelToken` 暂停、指数退避重试与 Android Keystore 加密存储 API Key |
| 图像压缩与支撑 | `flutter_image_compress`、`shared_preferences`、`uuid`、`crypto`、`path`、`path_provider` | 硬件加速缩放压缩、非敏感偏好、指纹与路径管理 |
| 原生文件桥接（M2） | Android Kotlin `MethodChannel` | `MANAGE_EXTERNAL_STORAGE` 按需申请、四步原子事务、`original_mtime` 回写与媒体库刷新 |
| 后台增量任务（M2） | `workmanager` | 约束仅 Wi-Fi + 充电触发 |

## 3. 核心业务规则与数据模型

### 3.1 分类规则（`CategoryRule`）与系统兜底类

用户自定义分类字段：

- `id`（UUID）、`name`、`description`（自然语言判定标准）、`negative_hint`（可选排除边界）
- `priority`（整数，拖拽排序决定多标签冲突时的唯一归属，数字越小越优先）
- `reference_images`（0~3 张本地参考样图路径，用于难以纯靠文字描述的特定角色/元素）
- `visual_anchor_summary`（由参考样图提炼的高密度视觉特征文本，用户可编辑）
- `target_folder`（可选物理目录，默认 `Pictures/Sorted/<name>`）
- `color`、`enabled`、`sort_order`、`updated_at`

系统内置不可删除兜底类（`is_system = true`）：

- `uncategorized`：不满足任何自定义类或 `confidence < 阈值`（默认 `0.65`）时落入。
- `excluded`：用户排除目录或人工标记排除的照片，**严禁上传云端**。

### 3.2 Drift (SQLite) 核心表结构

1. `photos`：`id`、`media_store_id`、`content_uri`、`relative_path`、`display_name`、`file_hash`、`file_size`、`date_taken`、`date_modified`、`width`、`height`、`mime_type`、`ocr_text`、`privacy_flag`、`privacy_hit_reason`、`status`（`pending`/`classified`/`sensitive`/`excluded`/`missing`）、`error_message`、`updated_at`。
2. `categories`：对应 `CategoryRule` 全部字段，外加 `is_system`。
3. `classifications`：`photo_id`、`category_id`、`confidence`、`secondary_category_id`、`suggested_name`、`reason`、`tags_json`、`is_manual_override`、`rule_set_hash`、`model_name`、`prompt_tokens`、`completion_tokens`、`updated_at`。
4. `move_ledger`：`id`、`batch_id`、`photo_id`、`action_type`（`move`/`rename`/`move_and_rename`）、`src_path`、`dst_path`、`original_mtime`、`moved_at`、`reverted_at`。
5. `photos_fts`（FTS5 虚表，`tokenize='trigram'`）：联合索引 `suggested_name`、`tags`、`ocr_text`、`reason`、`display_name`。针对 1~2 字中文短词查询，在检索层自动回退 `LIKE` 联合匹配以消除 trigram 盲区。

## 4. 核心页面规划（MVP 4 视图）

1. **分类相册页（首页）**：扫描新图入口 + 任务进度/暂停卡片 + 「待确认」入口 + 全文秒搜框；主体为响应式分类卡片网格，进入分类支持查看大图、AI 理由、OCR 文本、重命名预览与多选批量改分类。
2. **审阅队列页（Inbox）**：集中处理未分类、低置信度及本地隐私拦截照片；展示主/次推荐、AI 理由、建议标题，支持一键采纳、修改标题、改选分类或标为排除（人工结果写入 `is_manual_override = 1`）。
3. **分类规则管理页（Rules）**：分类 CRUD、拖拽排优先级、启禁用开关、0~3 张参考样图与视觉锚点编辑/提炼、规则变更三档重跑弹窗，以及 1~5 张图的 **Dry-Run 试测工具**。
4. **设置与任务页（Settings）**：百炼 API 配置（Base URL / 加密 API Key / 主力与复判模型 / 连通性测试）、阈值/并发/预算上限、排除目录与隐私拦截开关（含自定义敏感词）、命名模板预览、主题切换、Token/费用统计与索引库概览（M2 增加物理事务历史与一键撤销、后台增量扫描开关）。

## 5. 分阶段实施路线与当前状态

| 阶段 | 核心内容 | 状态 |
| --- | --- | --- |
| Milestone 0（可选） | Python 脚本验证百炼 `qwen3-vl-flash` 动态 Prompt 与 JSON 稳定性 | 可按需执行 |
| Milestone 1（核心可用 MVP） | Flutter Android 工程、Drift + FTS5、规则管理与 Dry-Run、百炼配置、增量扫描、离线中文 OCR + 隐私拦截、并发分类流水线、虚拟相册/搜图/审阅闭环 | 当前开发阶段 |
| Milestone 2（物理事务与进阶） | Kotlin `MethodChannel` 四步原子事务 + `move_ledger` 一键撤销、低置信度样图二次复判、`workmanager` Wi-Fi + 充电后台增量扫描 | 规划中 |
