# 星匣相册（Starfolio）技术规格书

## 1. 项目定位与边界

- **目标平台**：Android 客户端（包名 `com.starfolio.album`，`minSdk 26`，`targetSdk 35`）。
- **部署架构**：纯客户端直连**阿里云百炼 OpenAI 兼容 API**，零自建后端服务器。
- **核心能力**：
  1. **100% 用户自定义分类体系**：零硬编码业务分类，用户可随时增删改分类名称、自然语言判定描述、排除边界、冲突优先级、参考样图与目标目录。
  2. **扫描直入「待归类」+ AI 自动分类 + 命名与检索**：新扫描图片先统一落入「待归类（`uncategorized`）」兜底相册；自动 AI 分类从「待归类」取图上传，结合本地离线中文 OCR 与 FTS5 实现毫秒级中文搜图。
  3. **重复与相似去重虚拟相册**：基于快速 `file_hash`（完全相同）与 64-bit dHash 感知哈希（极其接近，汉明距离 `<= 5`）自动聚类至「重复与相似（`duplicates`）」兜底相册，由用户自主决定删除或忽略。
  4. **默认虚拟视图 + 安全物理整理**：默认只建本地索引（零改动磁盘原文件）；支持开启高置信度自动物理整理或手动批量执行，全程带 `move_ledger` 事务账本与一键撤销。

## 2. 技术栈

| 层级 | 选型 | 说明 |
| --- | --- | --- |
| 客户端框架 | Flutter + Riverpod | 状态管理与异步任务调度 |
| 本地数据库 | Drift (SQLite v4) + FTS5 (`trigram`) | `sqlite3_flutter_libs` 捆绑 SQLite，确保 FTS5 `trigram` 全机型可用 |
| 相册读取 | `photo_manager` | 增量读取 `MediaStore`、缩略图与系统确认删除 |
| 本地离线 OCR | `google_mlkit_text_recognition` | 集成 `com.google.mlkit:text-recognition-chinese` 离线包，不依赖 GMS |
| 网络与凭据 | `dio` + `flutter_secure_storage` | `CancelToken` 暂停、指数退避重试与 Android Keystore 加密存储 API Key |
| 原生文件桥接 | Android Kotlin `MethodChannel` | `MANAGE_EXTERNAL_STORAGE` 按需申请、四步原子物理事务、`original_mtime` 回写与媒体库刷新 |
| 后台增量任务 | `workmanager` | 约束仅 Wi-Fi + 充电触发定期增量扫描 |

## 3. 核心业务规则与系统兜底类

### 3.1 分类规则（`CategoryRule`）

用户自定义分类字段：`id`（UUID）、`name`、`description`、`negative_hint`、`priority`（拖拽排序，数字越小越优先）、`reference_images`（0~9 张本地参考样图路径）、`visual_anchor_summary`、`target_folder`（默认 `Pictures/Sorted/<name>`）、`color`、`enabled`、`sort_order`、`updated_at`。

### 3.2 系统内置不可删除兜底类（`is_system = true`）

- `uncategorized`（「待归类」）：新扫描图片、不满足任何自定义类或 `confidence < 阈值`（默认 `0.65`）时落入。
- `duplicates`（「重复与相似」）：`file_hash` 完全相同或感知哈希 dHash 汉明距离 `<= 5` 的照片分组聚集，供用户自主保留或删除副本。
- `excluded`（「隐私与排除」）：排除目录、人工排除或本地敏感拦截照片，**严禁上传云端**。

## 4. 视觉与交互原则（toC 双色液态玻璃）

- **双色液态玻璃模式**：支持「晴空浅玻璃」（Scheme A）、「深空暗玻璃」（Scheme B）与跟随系统。
- **渐进式披露**：主设置页仅展示 AI 服务连接（1 个 API Key）、隐私总开关、命名 3 预设、外观切换与紧凑花费概览；Base URL、模型名、阈值、并发与 Tokens 明细收拢至次级折叠或弹窗。
- **核心 3 视图 + 子页**：
  1. **相册首页**：大封面画廊网格（支持置顶与自定义封面）、液态玻璃多维搜索胶囊（搜索历史、高频标签、本地自然时间词解析）、「全部照片」时间轴入口（默认最新时间置顶）、3 步冷启动引导卡、均匀三格「其他相簿」（待归类 / 重复与相似 / 隐私与排除）。
  2. **分类规则（Rules）**：拖拽排序、效果试测（Dry-Run）、可选灵感标签快速填表、进阶折叠（参考样图与视觉锚点）；QQ 风格全屏相册选图器（相册下拉切换 + 最新时间置顶 + 大图预览勾选）。
  3. **设置与任务（Settings）**：精简 toC 配置 + 模型预设/远端拉取 + 物理整理设置 + 后台增量扫描开关。
  4. **相簿与全部照片页（CategoryPhotos）**：按月时间轴分组、右侧快速滚动条（带月份气泡）、多维筛选与排序、批量改分类/物理整理/删除。
  5. **沉浸式大图浏览器（PhotoDetail）**：全相簿左右滑切图、双击/双指缩放、下拉返回、上滑液态玻璃 AI 详情抽屉、原生系统分享。
  6. **重复与相似（Duplicates）**：按组展示完全相同/极其接近照片，支持全屏清晰度对比、预计释放空间统计、系统确认删除或忽略。
  7. **整理记录与撤销（MoveLedger）**：按批次或单条一键原路撤销物理移动/重命名。

## 5. 里程碑状态

| 阶段 | 核心内容 | 状态 |
| --- | --- | --- |
| Milestone 1 | Flutter Android 工程、Drift + FTS5、规则管理与 Dry-Run、百炼配置、离线 OCR + 隐私拦截、并发分类流水线、虚拟浏览与搜图 | 已完成 |
| Milestone 2 + UX 重构 | Kotlin 四步原子物理事务与一键撤销、参考样图低置信度二次复判、`workmanager` 后台扫描、扫描直入未分类、dHash 去重虚拟相册、双色液态玻璃与 toC 设置重构 | 已完成 |
| 第 17 轮：编辑、收藏、性能与后台调度 | 方形裁切旋转与 6 项标记编辑（含签名持久化与 MediaStore 免权限另存）、Drift v5「我的收藏」虚拟相簿、全局 1.5s 统一 SnackBar、定时本地扫描与三档后台自动 AI 整理（关闭/充电+Wi-Fi/实时）、原生视频零拷贝与 UI 零 Blur 优化 | 当前阶段 |
