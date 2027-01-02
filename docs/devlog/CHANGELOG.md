# 开发变更日志

> 按日期倒序记录每轮迭代的核心变更、验证结果与 Commit 索引。

## 2027-01-02（v1.0.0 正式版发布）— Android 正式签名配置与首个 Release

- **正式签名配置**：`.gitignore` 新增忽略 `android/key.properties`、`*.jks`、`*.keystore` 与 `/dist/`；`android/app/build.gradle.kts` 支持读取本地 `android/key.properties` 进行正式 Release 签名，未配置时回退 Debug 签名以兼容开源克隆构建。
- **正式安装包与校验**：
  - `Starfolio-v1.0.0-arm64-v8a.apk`（36.05 MB，推荐主流 64 位 Android 真机）
  - `Starfolio-v1.0.0-armeabi-v7a.apk`（29.74 MB，32 位 ARM 设备）
  - `Starfolio-v1.0.0-x86_64.apk`（38.14 MB，x86_64 模拟器/平板）
  - `Starfolio-v1.0.0-universal.apk`（96.04 MB，通用全量包）
  - 证书签发者 `CN=Starfolio`（SHA-256：`f19f4080...1321`），全量附带 `SHA256SUMS.txt`。
- **验证**：`flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 224/224 全部通过；4 个 APK 均通过 `apksigner verify --print-certs`。

## 2027-01-02（第二十八轮补丁）— 去重页按钮文案精简、设置页默认折叠与「关于我们」栏

- **重复与相似页文案优化**（`3a1189c`）：`duplicates_page.dart` 底部主按钮从「移入回收站」简化为「删除」，与二次确认弹窗内的「移入回收站 / 彻底删除 / 取消」选项匹配。
- **设置页大模块统一默认折叠**：`settings_page.dart` 新增统一 `_buildCollapsibleSectionCard`，将「AI 服务连接」「扫描与隐私安全」「整理、命名与角色词典」「外观风格与识别偏好」「开发者选项」「关于我们」统一改造为与开发者选项一致的可折叠卡片并默认全部折叠，折叠头保留紧凑状态摘要（主力模型、连接状态、隐私锁状态、角色数、后台模式、主题与置信度）。连点版本号 5 次解锁开发者模式时自动展开开发者选项便于立即操作。
- **底部新增「关于我们」折叠栏**：抽离 `lib/features/settings/widgets/about_section_content.dart`，收纳产品简介、当前版本（含 5 连击开发者彩蛋）、隐私使用声明弹窗（4 条本地存储/离线拦截/最小权限/API 直连说明）与反馈与贡献弹窗（GitHub 仓库及 Issue 链接一键复制，零新增依赖）。
- **设置页「用量与模型对比」入口精简与控制台直达**：`settings_page.dart` 移除「已索引 XX 张」，直接以「用量与模型对比」作为行标题并统一左侧图标样式；`FileOpsHandler.kt` 与 `native_file_ops_service.dart` 新增零依赖 `openExternalUrl`（严格校验 `http/https`）；`usage_stats_page.dart` 新增「前往阿里云百炼控制台」入口卡（`https://bailian.console.aliyun.com/`，失败自动回退复制并提示，支持长按复制）。
- **开发版本彩蛋对称退出**：`settings_page.dart` 中 `_handleVersionTap` 支持连点版本号 5 次进入开发者模式后，再次连点 5 次对称退出（第 3、4 次提示「再点 2/1 次退出开发者模式」，第 5 次同步关闭首次使用预览并收起「开发者选项」）。
- **验证**：`flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 224/224 全部通过（含新增默认折叠与 4 视口「关于我们」弹窗测试）。

## 2027-01-02（第二十八轮）— 回收站与弹窗精修、丝滑多选自动滚动、30天倒计时与后台功耗内存优化

- **统一确认弹窗与移除移入回收站 SnackBar**：新建 `starfolio_confirm_dialog.dart`，为 `category_photos_page.dart`、`photo_detail_page.dart`、`duplicates_page.dart` 全部移入回收站入口补充二级确认（说明 30 天内可恢复、到期自动清理）并移除成功后的 SnackBar；重复与相似图清理弹窗重构为通栏主行动「移入回收站」+ 次行等宽「取消 / 彻底删除」。
- **回收站顶栏精简、30 天倒计时标识与静默清理**：移除重复的存储提醒卡片与「一键清空」按钮；顶栏副标题显示 `存储大小 · N 项`，清空按钮简化为「清空」；缩略图左上角新增倒计时徽章（≤3 天红底警示，隐私角标自动避让）；新增 `FileOpsHandler.kt` `deleteFilesSilently` 与 `MediaScanService.purgeExpiredTrashSilently` 实现到期静默清理（未授全文件管理权限时绝不强删 DB 防复活）。
- **帧同步丝滑多选自动滚动（全应用）**：新建 `drag_select_auto_scroller.dart`（单 `Ticker` + `dt` 二次加速 + 可见项轻量注册表 `O(可见数)` 命中与 45ms 触觉节流），全量接入 `category_photos_page.dart`、`gallery_picker_dialog.dart` 与 `external_media_picker_page.dart`（多选模式）。
- **内存、后台占用、耗电与发热优化（ADR-027）**：收紧 Flutter `imageCache`（400 项 / 56 MB）与 `AssetThumbnail` LRU（180 项 / 12 MB）；`OcrService` 支持闲置释放 `releaseIfIdle()`；`AppShell` 退后台/低内存时注销 MediaStore 监听、停定时器、清缓存并释放闲置 OCR；新增 `hasLikelyMediaChanges()` 极速指纹探测杜绝切前台空扫；`BackgroundSyncService` 增加 `requiresBatteryNotLow`、`realtime` 周期调整为 30 分钟并在启动时对账清理历史无约束 15 分钟僵尸任务；`AndroidManifest.xml` 禁用 ML Kit 后台遥测 `JobInfoSchedulerService` 与 `AlarmManagerSchedulerBroadcastReceiver`。
- **验证**：`flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 219/219 全部通过；分 ABI Release 构建 `app-arm64-v8a-release.apk`（35.99 MB）覆盖安装真机 `2710407a`，冷启 `353ms` 零崩溃，后台 PSS 由 **191.0 MB** 降至 **121.1 MB**（`-36.6%`），`Bitmap (malloced)` 由 **24.8 MB** 降至 **2.4 MB**（`-90.4%`），`Graphics` 由 **20.1 MB** 降至 **5.3 MB**（`-73.6%`），历史僵尸 Job 归零。

## 2027-01-02（第二十七轮 UI 微调）— 角色词典卡片标签换行规整

- **排版优化**：`character_glossary_sheet.dart` 中将角色名称独立置于第一行（`maxLines: 1, overflow: TextOverflow.ellipsis`），作品、`→ 优先分类` 与 `N 张样图` 标签统一收拢到第二行 `Wrap` 中，不再与标题抢占宽度。
- **验证**：`flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 210/210 全部通过；`app-arm64-v8a-release.apk`（35.99 MB）覆盖安装真机 `2710407a` 冷启 `291ms` 零崩溃。

## 2027-01-02（第二十七轮补丁）— 修复排他置信度误杀（53%）并统一术语「置信度」

- **修复高优先级特化分类误杀**：真机发现 `GPT龙娘` 被正确认出归入「AI形象」但因同时匹配通用大类「二次元图片」（`runner_up_confidence = 0.85`），旧排他校准公式 `1.0 - 0.55 * 0.85 = 0.53` 将其压低至 `53%` 误踢回「待归类」。升级 `PromptBuilder.parseAiClassificationJson`：主选优先级高于次选时跳过暴力惩罚（`has_rule_overlap` 仅温和封顶 `0.92`）；非优先级主导时，对 `rawConfidence >= threshold && rawConfidence >= runnerUpConfidence` 的判定增加防误杀底线 `max(threshold, 0.68)`。
- **全应用文案统一**：将 `photo_meta_sheet.dart`、`category_photos_page.dart`、`settings_page.dart`、`config_backup_sheet.dart`、`prompt_builder.dart` 及相关注释中的「把握度」统一改为「置信度」。
- **验证**：`flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 210/210 全部通过（含新增优先级主导与反向重叠回归断言）；分 ABI `app-arm64-v8a-release.apk`（35.99 MB）覆盖安装真机 `2710407a` 冷启 `334ms` 零崩溃。

## 2027-01-02（第二十七轮）— Token 记账防丢、角色分层容错与 0~4 张单图拼贴复判、OCR 装饰字降权

- **根治前后台 Token 记账丢失（ADR-026）**：
  - `SettingsRepository.save()` 停止写入 6 个用量统计键，彻底杜绝前台修改搜索历史/设置时用旧缓存覆盖后台 Isolate 记账。
  - 新增 `recordTokenUsageDelta()`（写前 `prefs.reload()` 原子增量合并）与 `reloadUsageOnly()`；`ClassificationPipelineNotifier` 与 `background_sync_service.dart` 在 HTTP 200 返回后第一时间（`shouldAbort` 与 JSON 解析之前）记账；`AppShell` 回前台与 `UsageStatsPage` 初始化自动同步磁盘用量。
- **角色分层容错与 OCR 装饰性外文降权**：
  - `CharacterProfile` 新增 `flexibleTraits` 与 `referenceImages`（0~4 张）；`ConfigBackupCodec` 导出保留 `flexible_traits`、剥离本地样图绝对路径并在合并覆盖时保留本机样图。
  - `PromptBuilder` 新增 `isLikelyDecorativeOcr`：低信息量纯英文/拉丁艺术字或 `@` 水印自动降权为 `ocr_decorative_hint`，System Prompt 补充反装饰字劫持原则与「核心强骨架 + 允许浮动」二创多形态容错。
- **角色 0~4 张独立样图管理 + 单图拼贴定向复判**：
  - `ImageCompressor.composeSingleContactSheet` 将 2~4 张角色样图本地拼贴为 1 张图（1 张直传、0 张跳过）；`BailianApiClient.verifyWithReferenceImages` 支持规则样图与角色拼贴图合并单次调用。
  - `CharacterGlossarySheet` 支持用户按单独图片选择/展示/删除 0~4 张角色样图（不强求 4 张），新增「允许浮动与多形态」输入框，AI 提取支持 1~4 张并自动回填；删除角色时安全清理无引用样图文件。
- **验证**：`flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 210/210 全部通过；分 ABI Release 构建产出 `app-arm64-v8a-release.apk`（35.99 MB）、`app-armeabi-v7a-release.apk`（29.67 MB）、`app-x86_64-release.apk`（38.01 MB）；覆盖安装真机 `2710407a` 冷启 `303ms` 零崩溃。

## 2027-01-01（第二十六轮）— 开发者模式与首次预览、隐私锁 v2 重置与恢复码、规则/OCR 精修及独立可回滚重构

- **开发者模式、首次使用预览、后台自动化精简与压缩配置备份（`5e53717`，ADR-025）**：
  - `SettingsPage` 底部显示版本 `v1.0.0 (1)`（与 `pubspec.yaml` 同步），2s 内连点 5 次解锁开发者模式；新增纯内存态 `previewFirstLaunchProvider` 预览首次使用空态与引导流程（顶部提供一键退出轻条，100% 不删改用户 API Key、规则或相册数据），并将「开发者 AI 诊断日志」收拢至开发者选项。
  - 移除「后台定时自动扫描」UI，后台自动整理独立于旧 `backgroundScanEnabled` 调度并在同步时自动取消历史定时扫描任务；自动物理整理取消 `>=85%` 置信度门槛（保留 `DCIM/Camera` 与 `move_ledger` 安全护栏）并将 3 档选项调整为单行 `SegmentedButton`。
  - `ConfigBackupCodec` 升级单行压缩短码 `SFBK1:`（gzip + base64Url，向后兼容明文 JSON），`ConfigBackupSheet` 支持剪贴板完整读取与枚举本机 `backups/*.json` 一键加载/复制压缩码，严禁导出 API Key。
- **隐私相册本地锁安全区、生物识别优先与忘记 PIN 兜底（`74aece6`，ADR-025）**：
  - `privacy_lock_gate.dart` 统一使用 `_computeModalBottomGap` 与 `SafeArea` 避让系统导航栏与软键盘；`guardOpenExcludedAlbum` 与 `PrivacyLockGate` 在生物识别开启且可用时先直调原生验证，避免提前闪烁 PIN 面板，取消/失败平滑回退无死循环。
  - `MainActivity.kt` 新增 `authenticateWithDeviceCredential` 兼容 API 28/29/30+；`PrivacyLockService` 新增机主系统认证重设/关闭 PIN（`resetPinWithDeviceAuth` / `disablePinWithDeviceAuth`）与一次性恢复码 `SF-XXXX-XXXX`（`Random.secure()`、16B 盐 + 4096 轮 SHA-256 常量时间比对 + 防暴力冷却，重设轮换、关闭全清）。
- **规则更新弹窗、整块 OCR 与统一改名文案（`042ae5d`、`a89be7a`）**：
  - `RulesPage` 移除「重跑待确认图」，重构为双色液态玻璃 `RuleRerunPromptDialog`（单层 `LiquidGlassSurface`）；`PhotoDetailPage` 恢复整块简洁 `SelectableText` OCR 展示；`PhotoDetailPage` 与 `CategoryPhotosPage` 磁盘改名文案统一为「修改文件名」「确认修改」；同步 `responsive_layout_test.dart` 折叠标题断言。
- **独立可回滚架构重构与异步守卫加固（`7f4e837`，单独 1 笔 Commit 可一键 `git revert`）**：
  - 新增 `lib/core/utils/formatters.dart`（`AppFormatters`）统一 7 处页面的字节体积、存储占用、视频时长与分钟级日期格式化，配套 `test/core/formatters_test.dart`。
  - 拆解超大页面文件：`settings_page.dart`（3418 → 1677 行）5 个重型弹窗迁至 `lib/features/settings/widgets/` 并 re-export `ConfigBackupSheet`；`photo_detail_page.dart`（4474 → 2744 行）详情抽屉、OCR 区、文件夹打开器与对话框组件迁至 `lib/features/albums/widgets/`。
  - 加固 `SettingsPage`、`AlbumsPage`、`PhotoDetailPage`、`CategoryPhotosPage`、`RulesPage`、`MoveLedgerPage` 中 `await` 后调用 `ref.read`/`setState`/`context` 的 `mounted` 生命周期守卫，并清理无引用的 `backgroundScanIntervalOptionsMinutes` 常量。
- **验证**：`flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 204/204 全部通过；分 ABI Release 构建产出 `app-arm64-v8a-release.apk`（35.92 MB）、`app-armeabi-v7a-release.apk`（29.63 MB）、`app-x86_64-release.apk`（38.01 MB）；`arm64-v8a` 正式包覆盖安装真机 `2710407a`，冷启 `Status: ok`、`TotalTime: 226ms`、进程存活且 `logcat -b crash` 零报错。

## 2027-01-01（第二十五轮）— 11 项 C 端体验全量优化、隐私锁集成与分 ABI 瘦身构建

- **上手引导、灵感规则包、配置 JSON 备份与分 ABI 瘦身脚本（#1/#2/#6/#7-A，ADR-024）**：
  - 新增 `lib/features/settings/api_key_guide_sheet.dart`（3 步获取百炼 Key 指引与 HTTP 401/402/403/404/429 报错速查），`SettingsPage` API Key 卡片新增「获取指引」按钮；`BailianApiClient` 新增 `formatFriendlyError` 输出中文排查建议并保留原始状态码。
  - 新增 `lib/core/constants/rule_template_packs.dart`（通用日常包 / 二次元与表情包 / 学习办公包，仅用户主动点击一键导入入库，零硬编码预置）；`RulesPage` 顶部显著操作区直挂「常驻角色词典」入口。
  - 新增 `lib/core/utils/config_backup_codec.dart`（`schema_version=1` + 规范键序 SHA-256 `checksum`，导出自定义规则/角色词典/敏感词/命名模板/阈值，100% 禁止读取或导出 API Key 并剥离本地绝对路径，导入支持合并跳过/合并覆盖/覆盖恢复）；`SettingsPage` 新增「配置备份与恢复」入口（剪贴板与文档目录备份文件）。
  - 新增 `scripts/build_release_split.ps1` 封装 `flutter build apk --release --split-per-abi --no-pub` 与可选代理注入，不修改默认 `android/app/build.gradle.kts`。
- **本机来源相册、回收站空间提醒、大批量费用确认与去重新图增量检测（#3/#4/#8/#9）**：
  - `domain_models.dart` 与 `app_database.dart` 新增 `SourceAlbumSummary`、`getSourceAlbumSummaries()` 单遍聚合 SQL、`getPhotosBySourceAlbum()`、`TrashStorageSummary`、`getTrashStorageSummary(expireDays: 30)` 及 `countPhotosMissingPerceptualHash()`。
  - 新增 `lib/features/albums/source_albums_page.dart`，首页「其他相簿」底部新增「本机相册」直达入口并复用 `CategoryPhotosPage`（扩展 `sourceAlbumPath`/`sourceAlbumTitle`）。
  - 回收站非空顶部展示空间占用与 30 天过期提示，提供二次确认后的「清理 30 天前」与「一键清空」（走真实系统删除链路，零静默删文件）。
  - `ClassificationPipelineNotifier.startOrResumeClassification({int? maxPhotos})` 支持限量处理；`AlbumsPage` 待归类 > 30 张时弹出预估费用区间确认卡（提供「先整理最新 50 张」「全部整理」「取消」）。
  - `MediaScanService` 与 `ClassificationPipelineNotifier` 新增 `incrementalScanMissingDuplicates()`，仅补算缺失 dHash 的新图并保留已忽略分组；`DuplicatesPage` 顶部新增「有 N 张新图尚未参与相似度检测」+「快速检测」轻条。
- **隐私相册本地锁、现场纠偏教 AI、OCR 分段复制/搜索命中高亮与视频截帧存图（#5/#7-B/#10/#11）**：
  - 新增 `lib/data/services/privacy_lock_service.dart`（16B 随机盐 + 4096 轮 SHA-256 常量时间校验存 `flutter_secure_storage`、无明文落盘、5 次起持久化递增冷却、内存会话解锁及 `PrivacyLockNotifier` 异步 `mounted` 守卫）与 `lib/features/albums/privacy_lock_gate.dart`；`MainActivity.kt` 注册 `com.starfolio.album/privacy_lock`（原生 `BiometricPrompt`/`KeyguardManager` 平滑回退 PIN），`AndroidManifest.xml` 补充 `USE_BIOMETRIC` 权限。
  - 完成 5 处集成接线：`AlbumsPage` 进入 `excluded` 前接入 `PrivacyLockHelper.guardOpenExcludedAlbum`，`_buildSearchResults` 卡片文字流内挂入 `SearchHitReasonBadge(compact: true)`；`CategoryPhotosPage` 对 `excluded` 外包 `PrivacyLockGate` 并增顶栏「隐私锁设置」按钮；`SettingsPage` 隐私分区新增「隐私相册本地锁」状态入口。
  - `PhotoDetailPage` 手动改自定义分类或编辑智能标题后提供非阻塞液态玻璃浮条一键加样图/提取角色词典；`_CollapsibleOcrSection` 升级为段落/行卡片 + `SelectableText` + 单段快捷复制；新增 `lib/core/utils/search_hit_highlighter.dart`（Unicode `.runes` 安全截断）。
  - `InlineVideoPlayerHandler.kt` 新增后台 `MediaMetadataRetriever` 按当前播放进度提帧并经 `MediaStore.Images.Media` 存入 `Pictures/Starfolio/Frames/`（JPEG 92%，`finally` 必释资源并回收 `Bitmap`）；`InlineVideoController` 新增 `captureCurrentFrame`；`PhotoDetailPage` 播放控制栏新增「截帧存图」按钮并刷新本地索引。
- **验证**：`flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 176/176 全部通过；分 ABI Release 构建产出 `app-arm64-v8a-release.apk`（35.86 MB，较 94.6 MB 瘦身 62.1%）、`app-armeabi-v7a-release.apk`（29.55 MB）、`app-x86_64-release.apk`（37.95 MB）；`arm64-v8a` 包覆盖安装真机 `2710407a` 冷启成功（`568ms`，零崩溃）。

## 2027-01-01（第二十四轮）— 冷启动根治、AOT Release 正式包、编辑器悬浮条形变与多选删除 FLIP 补位

- **冷启动与数据库性能根治（ADR-023）**：
  - `lib/main.dart` 将 `BackgroundSyncService.initialize()` 延后至 `addPostFrameCallback` 异步执行，不再阻塞首帧启动。
  - `AppDatabase.beforeOpen` 开启 `PRAGMA journal_mode = WAL` 与 `synchronous = NORMAL`，幂等创建 5 个高频复合二级索引（`photos`/`classifications`/`move_ledger`）；将 v4/v5 列检查收敛至建库/升级分支；`_seedSystemCategoriesIfNeeded` 与 `healOrphanClassifications` 改为先只读探测、无缺项零写盘；`getCategorySummaries()` 合并 N+1 循环查询为 2 条单遍聚合 SQL。
  - `android/app/proguard-rules.pro` 补充 `com.starfolio.album.**` 与 WorkManager R8 防混淆规则，产出 94.5MB 全量 ABI AOT Release APK（原 Debug JIT 包 215MB）覆盖安装真机，彻底消除 Debug JIT 冷启前几十秒卡顿。
- **图片编辑器悬浮条丝滑形变**：
  - `ImageEditorPage._buildFloatingPanel` 将裁切比例条与标记参数面板统一至同一底边锚定的 `AnimatedContainer` + `ClipRRect` + `AnimatedSize(alignment: Alignment.bottomCenter)` 容器，内部 `AnimatedSwitcher` 改为底部对齐与非对称快速淡出/轻上浮淡入，消除切换子工具时的高度跳变与居中重影。
- **多选删除同帧零闪跳 FLIP 二维滑行补位**：
  - `CategoryPhotosPage` 在目标项原位缩小淡出（165ms）后，移除列表的同一帧基于当前视口坐标与月份分组槽位预计算留存瓦片二维位移差，通过 `AnimationController`（280ms）与 GPU `Transform.translate` 平滑滑行补位，彻底消除 `SliverGrid` 瞬移闪跳感。
- **R8 闪退根治与纯本地无感自动同步（第 24 轮补充）**：
  - 修复首次 Release 包启动时因缺少 `com.google.mlkit.common.**` / `com.google.firebase.components.**` 保留规则导致 `MlKitInitProvider` 抛出 `Unsatisfied dependency` 闪退的问题，在 `proguard-rules.pro` 完整保留 ML Kit 与 Firebase Components DI 框架。
  - 新增纯本地无感自动同步：`MediaScanService.hasPermissionSilently()`（不弹权限窗）+ `markMissingPhotosNotIn()` 返回删失计数；`ClassificationPipelineNotifier.silentSyncNewMedia()`（重入锁 + 8s 冷却 + 跳过去重聚类 + 零 AI 扣费 + 仅在有增删时刷新 UI）；`AppShell` 在首帧后 600ms、切回前台（`resumed`）及前台运行期间常驻 `PhotoManager` 变更监听自动同步，手动扫描退居兜底与全量去重聚类入口。
- **验证**：`flutter analyze` 0 issues；`flutter test --no-pub` 138/138 全部通过；Release APK（94.6MB）覆盖安装真机 `2710407a` 实测冷启 `321ms`（原 `977ms`）、0 丢帧、首滑 `220ms / moveCount: 26`（120Hz 满帧）且零崩溃。

## 2027-01-01（第二十三轮）— 多选删除零闪白、SnackBar 准时关闭与全应用灵动动效升级

- **多选删除零闪白**：
  - `CategoryPhotosPage` 移除删除后强制置空/全屏 loading 的旧刷新方式，新增 `_removingIds` 与 `_animateRemoveFromLocalList`：目标项原位执行 180ms 缩小淡出退场，并发写库后从本地列表直接移除，其余照片自然补齐位置；撤销恢复改为 `_loadPhotos(silent: true)` 静默刷新。
- **带撤销 SnackBar 1.5s 准时关闭**：
  - `app_toast.dart` 引入 `_AutoDismissSnackContent`，用绑定组件生命周期的定时器兜底调用 `controller.close()`，解决 Android 开启无障碍服务时带 `SnackBarAction` 提示永久常驻的问题。
- **全应用统一灵动微动效（独立 Commit `d5c73a6`）**：
  - 新增 `lib/shared/widgets/motion_widgets.dart`（`AnimatedFloatingOverlay`、`AnimatedExpandableSection`、`AnimatedExpandArrow`，自动响应 `MediaQuery.disableAnimationsOf` 且收起后卸载子树防空转 Blur）。
  - 统一接入 `ImageEditorPage`（悬浮参数面板、100% 复位胶囊、工具内容与裁切/标记工具条切换）、`CategoryPhotosPage`（底部多选栏、FAB、角标与 AppBar 标题）、`PhotoDetailPage`（识别中胶囊与居中视频播放态切换）、`AlbumsPage`（状态横幅与清空搜索按钮）、`SettingsPage`（3 个折叠区、自定义模板与 2 个子项）、`RuleEditorPage`（进阶选项折叠区）。
- **测试**：在 `responsive_layout_test.dart` 新增 `accessibleNavigation: true` 下带按钮 SnackBar 1.5s 自动关闭与多选删除无整页 loading 闪白回归测试（138/138 全部通过）。

## 2027-01-01（第二十二轮）— 扩大搜索框点击热区与精简用量统计页

- **顶部搜索框点击热区扩大**：
  - `AlbumsPage._buildSearchCapsule` 外层包裹 `GestureDetector(behavior: HitTestBehavior.opaque)` 触发 `_searchFocus.requestFocus()` 并扩展上下各 4dp 透明命中区，内部 `TextField` 改为 `contentPadding: EdgeInsets.symmetric(vertical: 12)`（移除 `isDense: true`），点击搜索胶囊内部边界或搜索图标区域均可即时拉起输入。
- **精简用量统计页并全链路清扫死代码**：
  - `UsageStatsPage` 移除「预设模型千张成本对比」与「各模型实际消耗对比」两张柱状图卡片，保留「累计消耗总览」「每日消耗趋势」「各模型输入/输出占比」「各渠道消耗占比」四张核心图表。
  - 清扫 `usage_chart_data.dart` 中不再使用的 `PricingComparisonBarItem`、`buildPricingComparisonBars` 及 `usage_stats_page.dart` 中全部柱状图私有组件与状态字段。
- **测试**：新增首页搜索框边界/图标点击聚焦测试，更新 `usage_chart_data_test.dart` 与 `responsive_layout_test.dart`（136/136 全绿）。

## 2027-01-01（第二十一轮）— 多选点图放大与角标热区分离、视频旋转校正与播放底栏对比度修复

- **多选态交互与热区优化**：
  - `CategoryPhotosPage` `_PhotoGridTile` 分离点击事件：选择模式下点击图片主体直接进入 `PhotoDetailPage` 放大查看（返回后保留选集）；点击右上角角标切换选中态，并将角标点击热区向左下各扩大 12dp（总 36×36dp，`HitTestBehavior.opaque`）提升点击容错。
- **视频播放体验与旋转 Bug 根治**：
  - 修复竖拍视频起播自动横置 90°：`InlineVideoPlayerHandler.kt` 区分编码器原始宽高（`rawWidth`/`rawHeight`）与展示宽高，`applyBufferSize` 改传原始宽高并按 `SurfaceProducer.handlesCropAndRotation()` 判断是否回传 `rotationDegrees`；`InlineVideoController` 新增 `rotationDegrees`/`quarterTurns`，`_InlineVideoSlide` 在需要时使用 `RotatedBox` 校正，避免 Impeller HardwareBuffer 路径未应用 MP4 旋转矩阵导致画面横倒。
  - 修复视频播放时底栏看不清：`_ViewerActionButton` 新增 `darkSurface` 参数，在播放态深色胶囊内强制使用高对比度白色图标/文字与亮红破坏色，解决浅色主题下黑字黑底问题。
  - 移除播放条右侧易与底栏分享混淆的「外部打开」图标按钮（保留解码失败兜底卡片内的外部打开入口）。
- **测试**：更新 `responsive_layout_test.dart` 覆盖视频 90° 旋转 `RotatedBox`、浅色主题深色底栏白字对比度、精简播放条及多选态点角标勾选/点图放大返回保留选集（136/136 全部通过）。

## 2027-01-01（第二十轮）— 编辑器液态玻璃菜单、文件定位真实图标/默认管理与防键盘顶起

- **编辑器右上角选项菜单液态玻璃化**：
  - `ImageEditorPage` 移除默认 `PopupMenuButton`，改为右上角圆形按钮触发的液态玻璃悬浮气泡菜单（`showGeneralDialog` + `BackdropFilter(18)` + `ScaleTransition(topRight)`，双色模式自适应），分组展示「另存为新图」「覆盖原图」与「重置全部编辑」。
- **文件定位真实应用图标与默认应用管理（方案 A）**：
  - `FileOpsHandler.kt` 将 `queryFolderOpeners` 迁至后台 `ioExecutor`，通过 `PackageManager` 提取各应用 96×96 PNG 图标并内存缓存，经 `iconBytes` 回传 Flutter。
  - `FolderOpenerOption` 新增 `iconBytes`；`_FolderOpenerPickerSheet` 展示真实圆角 App 图标、修复 MT 管理器标题被胶囊挤断成省略号的问题，并新增「设为默认，下次直接打开」勾选与「改为每次询问」快捷操作。
  - `SettingsRepository` 持久化 `defaultFolderOpenerId` / `defaultFolderOpenerLabel`；`SettingsPage` 新增「文件定位方式」入口与 `_DefaultFolderOpenerSheet`；`PhotoDetailPage` 的「定位文件所在位置」与详情抽屉「所在文件夹」均支持短按直达默认、长按原地重选，默认应用失效时自动清除并回退选择弹窗。
- **根治弹窗输入时键盘顶起背景图片与底栏**：
  - 为 `PhotoDetailPage`、`ImageEditorPage`、`CategoryPhotosPage`、`DuplicatesPage` 主 `Scaffold` 统一设置 `resizeToAvoidBottomInset: false`，确保软键盘升起时仅顶层输入框弹窗避让，背后图片与底栏保持静止。
  - 顺手修复 `SettingsPage` 在 360dp 窄屏下底部概览卡片 33px 溢出及 `SegmentedButton` 紧凑内边距。
- **测试**：新增默认定位持久化与 `iconBytes` 解析单测（`bailian_models_test.dart`），新增 `PhotoDetailPage` 软键盘防顶起与 4 视口 `SettingsPage` 文件定位方式配置测试（`responsive_layout_test.dart`，136/136 全绿）。

## 2027-01-01（第十九轮）— 详情页「更多」悬浮菜单、精简抽屉与「物理移动到」选文件夹

- **详情页操作收口（ADR-022）**：
  - 移除 `PhotoDetailPage` 顶栏右上角重复的「重命名」「详情」按钮；照片底栏 5 键按序调整为 **分享、编辑、收藏、删除、更多**（视频同步收口「更多」），`_ViewerActionButton` 新增选中态柔和胶囊高亮。
  - 新增右下角锚定悬浮磨砂「更多」菜单（`showGeneralDialog` + `FadeTransition`/`ScaleTransition(bottomRight)`），照片菜单分组收口 `详情 / 改分类 / 重新 AI 分类 / 记入角色词典` 与 `重命名 / 物理移动到 / 定位文件所在位置`，视频菜单收口 `详情 / 重命名 / 移至视频目录 / 定位文件所在位置`。
  - 精简 `_PhotoMetaSheet`：移除照片抽屉内的 5 个操作按钮（视频抽屉仅保留「播放视频」），保留完整元数据、可点击「所在文件夹」、归类说明、标签、OCR 折叠区与上滑打开手势。
- **单图「物理移动到」指定文件夹**：
  - `PhysicalOrganizerService` 新增静态 `sanitizeTargetRelativeFolder` 与 `movePhotoToFolder`（校验权限、拦截应用缓存目录、同目录跳过并写 `move_ledger` 支持一键撤销）。
  - `PhotoDetailPage` 新增 `_MoveTargetFolderSheet`（合并系统相册与分类目标目录、标记「当前所在」并禁用）与 `_NewFolderDialog`（支持自定义相对路径，仅填名称默认建在 `Pictures/` 下）。
- **测试**：新增 `test/core/physical_move_to_folder_test.dart`，更新并新增 `PhotoDetailPage` 4 视口「更多」菜单与文件夹选择器测试（`flutter analyze --no-pub` 0 issues，`flutter test --no-pub` 133/133 通过）。

## 2027-01-01（第十八轮）— 编辑器恒定画布与双指缩放重构、首页 3×2 对称布局及状态横幅精修

- **图片编辑器重构（ADR-021）**：
  - `ImageEditorPage` 固定顶栏高度（`52.0`）与裁切/标记等高的底部操作基座（`_buildFixedBottomDock`）；将标记参数面板与裁切比例条改为画布 `Stack` 内 `Positioned` 悬浮叠层（`_buildFloatingPanel`），切换模式或展开/收起浮板不再挤压主画布展示尺寸。
  - 浮板展开态（`_paramsPanelVisible == true`）下，首次触摸画布仅收起浮板并消费整次手势，防止误画笔触或误拖裁切框。
  - 移除彩虹自定义色盘与 `_CustomColorDialog`，收敛为精选 10 色 2 行 × 5 列等距对齐网格；选中色点展示双环高光边框与按亮度自适应深/浅色的居中 `Icons.check_rounded`。
  - `image_editor_models.dart` 新增不可变 `EditorViewportTransform`（1.0x~4.0x 缩放、偏移限幅、列主序 `toMatrix4`、`screenToImageLocal`/`screenToNormalized` 逆变换与 `fromPinch` 双指锚定）；标记画布基于 `Listener` 仲裁单指绘制与双指缩放平移（单指落笔后立即按第二指自动取消草稿/恢复对象预态并切入缩放），放大时在右上角展示「100% 复位」胶囊，切回裁切态或重置全部编辑时自动复位。
- **首页「其他相簿」与 `_PipelineBanner` 精修**：
  - `AlbumsPage` 新增 `_AllPhotosCard`，将「全部照片」改为独占整行的通栏横排卡片；下方 6 项系统相簿按 3 行 × 2 列对称排布（我的收藏|视频、待归类|重复与相似、隐私与排除|回收站），消除孤立半行卡片。
  - 重构 `_PipelineBanner`（配套 `_BannerActionButton` / `_BannerCloseButton`，无实时 Blur）并精简 `ClassificationPipelineNotifier` 文案：移除无底部按钮时的固定 `SizedBox(height: 10)` 与空 `Wrap` 留白；`completed` 改为紧凑单行（`扫描完成，新增 N 项` / `扫描完成，已是最新` / `整理完成，已处理 N 张` 仅非零追加拦截/跳过）；`running` / `paused` 合并进度与行内紧凑按钮并隐藏全零指标；`error` 提供简短原因与按需引导按钮。
- **测试与验证**：扩展 `image_editor_models_test.dart` 与 `responsive_layout_test.dart`，`flutter analyze --no-pub` 0 issues，`flutter test --no-pub` 130/130 全部通过。

## 2027-01-01（第十七轮）— 图片编辑、收藏功能、1.5s 统一提示、后台三档整理与视频性能优化

- **全局 1.5s 提示统一（ADR-020）**：
  - 新增 `AppDefaults.snackBarDuration = 1500ms` 与 `lib/shared/widgets/app_toast.dart`（`showAppSnackBar` / `showAppSnackBarWithMessenger`），统一迁移全部 12 个功能文件共 70 处 `showSnackBar`。
- **后台扫描解耦与三档自动 AI 整理**：
  - `BackgroundSyncService` 拆分定时本地扫描任务（`starfolio_periodic_incremental_scan`，移除充电与 Wi-Fi 约束，新增 `15 分钟 / 1 小时 / 6 小时` 三档周期）与独立自动 AI 整理任务（`starfolio_periodic_auto_classify`）。
  - `SettingsPage` 独立展示「后台自动整理（AI 分类）」三档水平 `SegmentedButton`（`关闭` / `充电+Wi-Fi` / `实时`）；`AppShell` 在 `realtime` 模式下监听 `PhotoManager` 变化与前台恢复并 2.5s 防抖触发整理。
  - `SettingsRepository` 新增 `backgroundAutoClassifyMode`、`backgroundScanIntervalMinutes`、`savedSignaturesJson` 并自动迁移旧布尔/小时配置。
- **Drift v5 收藏功能全链路**：
  - `photos` 新增幂等 `is_favorite` 列（schema v5），新增 `setPhotoFavorite` / `setPhotosFavoriteBatch` / `getFavoritePhotos` 与 `LibraryStats.favoriteCount`。
  - 首页「其他相簿」新增「我的收藏」卡片并重排 4 行对齐；相册列表新增「已收藏」筛选 chip、封面左下角小红心角标与多选收藏/取消收藏；大图页图片与视频底部栏补齐收藏切换；外部选图器支持虚拟收藏相簿。
- **视频播放性能优化**：
  - `InlineVideoPlayerHandler.kt` 将元信息解析与 `setDataSource` 移至后台单线程 `prepExecutor`，优先采用 `SurfaceProducer` 零拷贝通道并回调 `onCompleted` 事件。
  - `InlineVideoController` 拆分 `positionMsNotifier` 局部刷新并在控制条隐藏时停止 400ms 轮询。
  - `PhotoDetailPage` 对 `Texture` 包裹 `RepaintBoundary`，播放期间禁用实时 `BackdropFilter` 改用深色半透明胶囊，并添加 3s 自动收起控制栏计时器。
- **图片裁切旋转与 6 项标记编辑（零新增依赖）**：
  - `FileOpsHandler.kt` 新增 `saveEditedImage`（Android 10+ 走 `MediaStore` `IS_PENDING` 另存副本免全盘权限，支持二次确认后原子覆盖原图）。
  - 新增 `lib/features/editor/`（`image_editor_models.dart`、`image_editor_renderer.dart`、`image_editor_page.dart`）：支持自由/1:1 方形/4:3/3:4/16:9/9:16 比例裁切、左右 90° 旋转、水平镜像，以及画笔、马赛克、橡皮、规则图形（矩形/椭圆/箭头/直线，支持实心）、文字（无底/半透/实底）、手写签名（模板持久化复用）6 项标记，不含贴纸。
  - `PhotoDetailPage` 图片底部 5 键调整为 `分享 / 收藏 / 编辑 / 改分类 / 删除`，顶栏新增 `详情` 图标并在详情抽屉保留「物理整理」按钮。
- **测试**：新增 `image_editor_models_test.dart`、`background_sync_test.dart`，扩展 `database_fts_test.dart` 与 `responsive_layout_test.dart`（125/125 全绿）。

## 2027-01-01（第十六轮）— 外部选图能力、多图批量分享与 SAF `DocumentsProvider` 挂载

- **多图批量分享（ADR-019）**：
  - `FileOpsHandler.kt` 新增 `shareMediaBatch`（`Intent.ACTION_SEND_MULTIPLE` + `ClipData` + `FLAG_GRANT_READ_URI_PERMISSION`，单项复用 `shareMedia`），`NativeFileOpsService` 新增 `shareMediaBatch`。
  - `CategoryPhotosPage` 普通/分类/全部/视频相册多选栏最左侧新增「分享」按钮。
- **外部选图入口（机制 A：`ACTION_PICK` + `ACTION_GET_CONTENT`）**：
  - 新增 `ExternalPickerActivity` 与 `ExternalPickerHandler`（`com.starfolio.album/external_picker`），注册至 `AndroidManifest.xml`（独立任务栈不打乱主相册、不生成多余桌面图标）。
  - 新增 `ExternalPickerService` 与 `ExternalMediaPickerPage`（默认展示「虚拟相册」并支持切换「系统文件夹」、实时 FTS5 离线搜图、单选/多选编号角标、确认附带临时读权限回传 MediaStore Content URI）。
- **SAF 系统文件选择器挂载（机制 B：`StarfolioDocumentsProvider`）**：
  - 注册 `content://com.starfolio.album.documents`，只读暴露「全部照片」「视频」「已启用自定义分类」「待归类」，支持标准 SQLite `LIKE` 搜索、最近文档与缩略图管道；严禁暴露 `excluded` 分类、敏感拦截项与回收站。
- **测试与文档**：新增 `test/core/external_picker_and_share_test.dart`，扩展 `responsive_layout_test.dart`，同步更新 `docs/ARCHITECTURE.md`、`PROGRESS.md`、`CHANGELOG.md`、`DECISIONS.md`。

## 2027-01-01（第十五轮）— 用量多图型可折叠重构与零依赖应用内视频播放

- **用量与模型对比页多图型升级（ADR-018）**：
  - 扩展 `UsageChannel`、`ChannelUsageStat`、`DailyUsageStat`，并在 `SettingsRepository`（最多保留 90 天按日记录）、`ClassificationPipelineNotifier`、`BackgroundSyncService` 全链路按渠道（自动初判/样图复判/效果试测/角色词典提取/视觉锚点提炼/后台自动分类）与本地自然日采集；`AppDatabase` 新增只读 `getDailyUsageBreakdown` 兼容历史分类数据。
  - `UsageChartBuilder` 新增 `formatCompactCny`、`shortModelLabel`、`buildTotalIoDonutSlices`、`buildModelShareDonutSlices`、`buildChannelShareDonutSlices`（自动将升级前历史差额归入「历史分类累计」）与 `buildDailyTrendPoints`。
  - `UsageStatsPage` 重构为 6 个可独立折叠/展开的液态玻璃卡片（AppBar 支持「全部展开/收起」），采用多元图型：累计总览含「总输入/输出占比」**环形图**（Tokens/费用切换）、每日消耗趋势**折线面积图**（7/14/30 天 + 费用/Tokens 切换 + 点击/横滑节点）、各模型实际消耗对比**竖向堆叠柱状图**、各模型输入/输出占比**环形图**（全部/输入/输出 × Tokens/费用）、各渠道消耗占比**环形图**、预设模型千张成本对比**竖向柱状图**。
- **应用内原生视频播放器（零新增依赖）**：
  - 新增 Kotlin `InlineVideoPlayerHandler`（`TextureRegistry` + `Surface` + `MediaPlayer`，注册至 `com.starfolio.album/video_player`）及 Dart `InlineVideoController`，支持 `create`、`play`、`pause`、`seekTo`、`setMuted`、`getState`、`dispose`、`disposeAll` 与旋转角宽高自适应。
  - `PhotoDetailPage` 将 `_VideoPreviewSlide` 升级为 `_InlineVideoSlide`：点击居中播放按钮直接原地播放，悬浮控制条提供播放/暂停、进度条拖动、静音、重播及手动「外部打开」兜底；切页、后台挂起与销毁自动暂停释放原生资源。
- **测试**：扩展 `usage_chart_data_test.dart`、`bailian_models_test.dart`、`database_fts_test.dart` 与 `responsive_layout_test.dart`（含 4 视口用量多图表展开/切换与内嵌视频播放 Mock 验证）。

## 2027-01-01（第十四轮）— UI 精简、非标准目录免误排、角色词典升级、置信度排他校准与极简新图标

- **细节追修（选择器统一与 OCR 折叠）**：
  - `CharacterGlossarySheet` 编辑弹窗将「优先归属分类」从原生 `DropdownButtonFormField` 替换为与设置页统一的圆角选择框 + 底部弹窗列表（带分类色标圆点），并将提取按钮文案精简为「从相册选图 AI 提取（≤3 张）」。
  - `PhotoDetailPage` 离线 OCR 区块抽离为 `_CollapsibleOcrSection`：有文字时默认展开，点击标题栏可顺滑收起/展开（收起态显示 `已收起 · 共 N 字，点击展开`），保留一键复制。

- **界面精简与目录策略修正（ADR-017）**：
  - `GalleryPickerPage` 移除顶栏右上角重复的「虚拟相册/文件夹」切换按钮，仅保留下拉面板内分段切换。
  - `AlbumsPage` 移除「其他相簿」下方 4 张卡片的第二行描述，并在 `_OnboardingCard` 增加「排除无需整理的文件夹（可选）」步骤。
  - `SettingsRepository` 与 `MediaScanService` 将 `scanUserDirsOnly` 默认改为 `false`（一次性迁移键 `scan_user_dirs_only_migrated_v2`），保留 `excludeAppResourceDirs` 拦截高危缓存/系统资源目录；非标准用户目录不再被自动归入「隐私与排除」。
- **角色词典升级与 AI 置信度/复判重构**：
  - `CharacterGlossarySheet` 移除外层重复的「选图 AI 提取」按钮，仅保留「添加」入口；编辑弹窗内选图 AI 提取上限由 `1` 提升至 `3` 张（`extractCharacterProfileFromImages` 交叉提炼多图共同不变特征）。
  - `CharacterProfile` 新增可选 `preferredCategoryId`（「优先归属分类」），并在 System Prompt 与 `ruleSetHash` 中绑定路由。
  - `PromptBuilder` 引入反向排除思维链、`has_rule_overlap` 与 `runner_up_confidence` 确定性排他校准（存在竞争或重叠封顶 `0.78`），并解除 `maxVerifyConfidence` 对跨类防漏网（`higher_priority_ref_recall` / `uncategorized_ref_recall`）与次选召回的截断。
  - `ImageCompressor` 新增 `composeReferenceContactSheets`：参考样图 `5~9` 张时在本地合成 1~2 张清晰多宫格拼图送检。
- **极简「星匣」应用图标重绘**：
  - 使用 2048px 矢量超采样重新绘制全套 5 密度 `ic_launcher.png`、透明前景 `ic_launcher_foreground.png` 与 Adaptive Icon 渐变背景 `drawable/ic_launcher_background.xml`。

## 2027-01-01（第十三轮）— 扫描与 AI 整理拆分、单图重分类、大图缩放修复与动漫目录防误拦

- **扫描与 AI 分类入口解耦 + 单图即时重分类**：
  - `AlbumsPage` 顶部操作胶囊拆分为「扫描」（调用 `scanOnly()`，仅索引新图与视频，不触发 AI 分类）与「AI整理」（直接分类「待归类」队列）。
  - `ClassificationPipelineNotifier` 新增单图即时 AI 重分类能力；`PhotoDetailPage` 详情抽屉「重新 AI 分类」接入直跑并展示执行结果反馈。
- **大图双指缩放修复与隐私/排除原因可视化**：
  - `PhotoDetailPage` 修复多指捏合缩放与 `PageView` 翻页手势冲突，缩放流畅度与还原行为恢复正常。
  - `MediaPathGuard` 放行 `stickers`、`Tencent/QQ_Images`、`Bilibili`、`Pixiv`、`MIUI/Gallery` 等常见用户/二次元图片目录，保持对 `Android/data`、`cache` 及包名目录的拦截，并新增 `explainExclusionReason` 透传具体拦截原因至扫描与详情抽屉（含无明确原因时的兜底说明）。
- **测试与验证**：
  - 扩展 `media_path_guard_test.dart`（放行/拦截与 `explainExclusionReason`）与 `responsive_layout_test.dart`（360dp/平板竖屏/16:10/4:3 四视口首页双胶囊零溢界与详情页隐私/排除原因渲染）。
  - `flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 95/95 全部通过；Debug APK 编译并覆盖安装冷启真机 `2710407a` 无崩溃。

## 2027-01-01（第十二轮）— 回收站、虚拟视频相册、GIF 动图、文件夹选择器、网格密度与液态玻璃新图标

- **Drift v4 回收站与虚拟视频相册（ADR-016）**：
  - `photos` 新增 `media_type`、`duration_ms`、`trashed_at` 字段，保持数据库仅预置 3 个系统内置类；新增虚拟视图 `SystemCategories.trash`（「回收站」）与 `SystemCategories.videos`（「视频」）。
  - 普通相簿、大图详情与去重页删除默认软删至回收站并提供「撤销」与恢复，彻底删除及清空回收站才调用系统删除接口。
  - 扫描接入本地视频但不入 AI 分类队列；视频支持详情页关键帧封面预览、原生拉起外部播放器播放、视频分享、重命名与定向物理移入 `Movies/Starfolio`（全程写入 `move_ledger` 可撤销）。
- **GIF 原字节多帧播放与原生桥接升级**：
  - `AssetThumbnail` 补齐 `isGif` / `animateGif` 参数，修复 GIF 缩略图与大图静帧/加载异常。
  - Kotlin `FileOpsHandler` 新增 `queryFolderOpeners`、`openFolderWithOption`、`openVideo`、`shareMedia` 及统一重命名；文件夹定位升级为应用选择器（动态枚举已安装文件管理器并保留系统选择器兜底，已安装 MT 管理器时标注「官方适配 · 直达高亮定位」且不再硬编码强制跳转）。
- **首页/相簿高密度排版、规则样图精简、去重全局重算与新图标**：
  - 首页「我的分类」调整为响应 3/4/5 列，「其他相簿」改为 3 行对称双列（「待归类 | 重复与相似」「隐私与排除 | 回收站」「全部照片 | 视频」）并移除底部冗长说明文案；相簿媒体网格升级为 4/6/8 列并支持单选重命名。
  - `RuleEditorPage` 移除冗余「启用此分类」开关并重构参考样图网格区；`DuplicatesPage` 新增「全局重算」以恢复忽略分组并全量重聚。
  - 更新 Android 自适应与传统星匣液态玻璃桌面图标资源。
- **验证**：`flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 88/88 全量通过（含 4 视口 + 软键盘回归）。

## 2027-01-01（第十一轮）— 液态玻璃通透度升级、重复组置左与选择角标统一

- **液态玻璃光学质感精修**：
  - `StarfolioGlassTheme.light` 降低 `glassTint` 不透明度（`0xA6FFFFFF` → `0x5CFFFFFF`）并微调高光描边、阴影与激活底色。
  - `LiquidGlassSurface` 默认 `blurSigma` 提升至 `20.0`，开启模糊时采用左上至右下的微透明镜面渐变填充；无模糊场景（如长按弹窗卡片/高对比度）保持高不透明度纯色回退。
  - `AppShell` 底部导航栏与侧边轨提升浅色模式下未选中文字/图标对比度（`onSurface` 76% 不透明）。
- **重复与相似页与统一选择角标**：
  - 新增共用组件 `PhotoSelectionBadge`：固定尺寸圆形，白色 `1.8px` 外描边严格贴合阴影边界；未选中态为空心白边圆圈叠加半透明暗底，选中态填充底色并保留统一白边。
  - `DuplicatesPage` 新增 `orderGroupPhotosForDisplay`，将「建议保留」照片固定排在最左侧（对比页同步），移除左上角放大按钮，右上角切换为 `PhotoSelectionBadge`（选中删除为红底白色垃圾桶）。
  - `CategoryPhotosPage` 多选角标切换为 `PhotoSelectionBadge`（选中为蓝底白勾+白边）。

## 2027-01-01（第十轮）— 文件夹直达真机修复、选图器双视图与 7 项真机交互精修

- **真机 `openFolder` 根治（ADR-015）**：排查确认小米 HyperOS 上 `FileOpsHandler.openFolder` 给外部 `content://com.android.externalstorage.documents/...` URI 附加 `FLAG_GRANT_READ_URI_PERMISSION` 会触发 `SecurityException` 被静默吞掉；移除该标志、补齐 `resource/folder` Intent 候选与 `<queries>` 声明，并支持单段目录名常见前缀自动探查。
- **排除相册弹窗交互升级**：`AlbumFolderInfo` 补齐 `relativePath`；弹窗左侧点击相册名直接调系统文件管理器查看，右侧独立复选框控制排除勾选。
- **界面精修与死功能清理**：
  - `AlbumsPage` 将快捷筛选行与最近搜索/高频标签统一收拢进搜索框聚焦下拉区，键盘收起/滚动时自动收起。
  - `DuplicatesPage` 卡片头部改用 `Expanded(Wrap)` + 紧凑按钮，消除窄屏黄黑条溢出。
  - `CategoryPhotosPage` `_TimelineFastScroller` 固定 32px 宽，手势仅绑定滑块本体，日期气泡包裹 `IgnorePointer` 仅作展示。
  - `RulesPage` `ReorderableListView.builder` 添加透明圆角 `proxyDecorator`，消除拖拽时的方角白底遮挡。
  - `PhotoDetailPage` 移除顶栏右上角与底部/抽屉重复的「记入角色词典」和「详情」按钮。
  - 全链路移除「单次预算保护上限」（`SettingsPage`、`ClassificationPipelineNotifier`、`BackgroundSyncService`、`SettingsRepository`、`AppDefaults`、`AlbumsPage`）。
- **选图器双视图**：`GalleryPickerPage` 新增「文件夹 / 虚拟相册」双视图统一样式切换（支持 `全部照片`、自定义分类及系统兜底分类），分页按 `AssetEntity.fromId` 懒加载并支持跨视图混选。
- **详情抽屉 Tag 轻透微胶囊重设计**：`_PhotoMetaSheet` 移除方角深灰边框，改用呼应分类色 `catColor` 的全圆角微胶囊（浅色 8% / 深色 16% 底色 + 0.8px 细描边 + 柔和 `#` 前缀），保持原有紧凑尺寸。
- **规则编辑页精简与 MT 管理器「定位所在位置」直达**：
  - `RuleEditorPage` 移除底部重复的「保存分类规则」按钮，仅保留右上角「保存」。
  - `FileOpsHandler.openFolder`、`NativeFileOpsService`、`MediaScanService`、`PhotoDetailPage` 与 `SettingsPage` 协同透传 `mediaStoreId`/`mimeType`，优先调用 MT 管理器显式组件 `OpenFileActivity`（支持 `bin.mt.plus` 与 `bin.mt.plus.canary`）定位文件所在目录；未安装或失败时无缝回退标准目录 Intent（`<queries>` 同步补充包名）。
- **搜索下拉防收键盘与占位符完整展示**：
  - `AlbumsPage` 下拉卡片内的快捷维度改用 `Wrap` 多行平铺（免横滑彻底杜绝冒泡至父 `CustomScrollView(onDrag)` 误收键盘）；结果态横向条包裹 `NotificationListener<ScrollNotification>` 阻断冒泡；搜索框 `hintText` 精简为「搜标题、文字、标签或时间」，组合示例移入下拉区提示行。
  - `SettingsPage` 自定义命名模板移除单行截断 `helperText`，下方改为可自动换行的 6 个占位符微胶囊（`{YYYYMMDD}`、`{YYYY}`、`{MM}`、`{DD}`、`{分类}`、`{AI标题}`），支持点击直接插入光标位置。
- **角色词典提示、紧凑搜索下拉与变速切页动效**：
  - `_CharacterGlossarySheet` 顶部补充说明小字，明确提示「选图 AI 提取使用复判模型（当前：`<model>`）」。
  - `AlbumsPage` 搜索下拉移除「高频标签」以防键盘遮挡，仅保留快捷维度与「最近搜索」；全部标签升级为紧凑无边框 `_CompactSearchPill`（选中态无勾勾直接切实色背景）；下拉区新增快启缓刹弹出/加速收回动效。
  - `AppShell` 3 个主视图切换升级为变速曲线（`Cubic(0.16, 1.0, 0.3, 1.0)`）与 `_DeceleratingPageScrollPhysics` 阻尼物理。
- **孤儿照片幂等自愈与「待归类」`LEFT JOIN` 兜底**：
  - `AppDatabase.beforeOpen` 新增幂等自愈方法 `healOrphanClassifications()`，启动时自动将 `status NOT IN ('missing', 'excluded', 'sensitive')` 且在 `classifications` 表中无记录的历史孤儿照片补写为 `category_id = 'uncategorized'`。
  - `getCategorySummaries` 与 `getPhotosByCategory` 的 `uncategorized` 分支统一改为 `LEFT JOIN` 并兜底 `c.photo_id IS NULL`。
- **「全部照片」位置调整、键盘性能根治与胶囊样式统一**：
  - 抽离公开复用组件 `CompactGlassPill`（无外框、选中态无勾勾实色底），统一应用于 `AlbumsPage` 搜索下拉与 `CategoryPhotosPage` 顶部筛选行；`SettingsPage` 4 个命名模板 `ChoiceChip` 统一设置 `showCheckmark: false`。
  - `AlbumsPage` 将「全部照片」入口移至「其他相簿」（「隐私与排除」）正下方；移除 `didChangeDependencies` 中的 `MediaQuery.viewInsetsOf` 订阅与冗余 `KeyboardInsetSpacer`，改用 `WidgetsBindingObserver.didChangeMetrics()` 零重建监听键盘高度，键盘开始收回瞬间立即 `unfocus()` 并快速收拢下拉区（160ms）。

## 2026-12-31（第九轮）— 全仓审计 P0/P1 根治、底栏红屏/键盘卡顿修复与相册内页精修

- **全仓 Code Review P0 根治（ADR-014）**：
  - `FileOpsHandler.kt` 改用 `Executors.newSingleThreadExecutor()` 串行执行文件事务、`createNewFile()` 原子占位、`canonicalPath` 越界校验，并在 `scanFile` 后通过 `CountDownLatch` 解析回传 `newMediaStoreId`；`PhysicalOrganizerService` 与 `AppDatabase.updatePhotoLocationAfterPhysicalOp` 同步更新 `photos.mediaStoreId`，消除物理整理后裂图与丢分类风险。
  - `AppDatabase` 新增 `requeuePhotoForAi(photoId)` 并接入 `PhotoDetailPage._requeueForAi()`，修复「重新 AI 分类」始终未回到 `pending` 的失效问题。
  - `AndroidManifest.xml` 补全目录查看 `<queries>` 声明并移除 `Uri.fromFile` 候选，保障 Android 11+ `openFolder` 正常调用文件管理器。
- **P1/P2 稳定性与性能加固**：
  - `PrivacyGuard` 兼容 OCR 带空格/短横线分隔身份证号；`OcrService` 新增 `recognizeFileStrict`，开启隐私拦截时异常走 fail-closed。
  - `SettingsNotifier` 增设串行写锁 `_writeChain` 与 `saveUsageOnly`（避免每张图重写 Android Keystore）；`SettingsPage` 等 `isHydrated` 后锁定输入并改为预算防抖实时保存。
  - `ClassificationPipelineNotifier` 首轮/复判分开按实际模型累加用量、`extractVisualAnchor` 计费、`dispose()` 取消在途令牌、`runDryRun` 支持 `CancelToken`；`AiTraceLogger` 增加异步写串行锁。
  - `BackgroundSyncService` 补充 `WidgetsFlutterBinding.ensureInitialized()` 并更新 `modelUsageStats`；`AssetThumbnail` 大图跳过字节缓存并按 24MB 预算控容；`RuleEditorPage` 保留 `pinned`/`coverMediaStoreId` 并加 `cacheWidth: 200`；`RulesPage` 补传 `characterGlossary`。
- **真机体验与红屏修复**：
  - `AppShell` 绑定稳定 `GlobalKey`、底栏严格校验 `positions.length == 1` 根治 `_positions.length == 1` 红屏；移除 `SafeArea` 改用恒定 `MediaQuery.viewPaddingOf(context).bottom` 消除键盘弹起/收回时的底栏移位与卡顿；恢复原版通透浅蓝 `g.navActiveBg` 并去掉导航栏水波纹。
  - `CategoryPhotosPage` 拆分独立 `_inSelectionMode`（取消最后一张不退出多选）、移除选中卡片描边、改用 `ValueNotifier` 驱动自动淡入淡出右侧日期滑条（时间排序下显示年月日）、增加上下羽化渐变边界并将自定义分类「添加」移至右下角悬浮圆形加号按钮。
  - `AlbumsPage` 精简「待归类」「重复与相似」重复副标题并修复搜索异步竞态 `_searchSeq`；`PhotoDetailPage` 缩放 slide 增加 `ValueKey`。

## 2026-12-31（第八轮）— 路径三层防护、去重截图置顶、滑选多选、仿原生菜单与液态水滴底栏

- **三层应用/游戏资源防护（ADR-013）**：新增 `MediaPathGuard`，默认开启「仅扫描常用用户目录」白名单与「自动排除应用缓存与资源」；物理整理层新增强制拦截，杜绝误动其他应用或游戏资源。
- **角色词典去噪加严**：看图提取与分类 Prompt 明文禁止写入或依据表情（笑脸/哭泣等）、瞬时姿势、服装与背景匹配角色，仅保留永久/半永久身份特征。
- **「重复与相似」排序与风险提示**：含截图/高文字重复组优先置顶并标注「含截图/文字 · 请核对」，其次按组内最新时间降序；每张图展示来源相册名，保留默认预选副本。
- **相册与大图交互升级**：
  - `CategoryPhotosPage` 新增短长按（240ms）后滑动连续多选/取消多选（含边缘自动滚动），保留单击连点逻辑，修复多选悬浮底栏「物理整理」折行。
  - `AlbumsPage` 长按「我的分类」改为全屏毛玻璃聚焦菜单（预览卡 + 置顶/编辑规则/更换封面/停用/删除）。
  - `PhotoDetailPage` 详情抽屉去掉冗余「改分类」、将「重新 AI 分类」与「记入角色词典」并排一行、缩小 Tag 尺寸；「所在相册」改为可点击「所在文件夹」，通过 Kotlin `openFolder` 调用系统文件管理器。
- **导航动效、首切预热与设置页重组**：
  - `AppShell` 启用 `allowImplicitScrolling` 与首帧后数据预热消除首次跨 Tab 卡顿；底部悬浮胶囊新增随滑动实时拉伸回弹的液态水滴指示器。
  - `UsageStatsPage` 右上角改为刷新统计按钮；`SettingsPage` 重组为 4 张层次清晰卡片（小白高频外露 / 进阶折叠），外观切换改为不折行的「自动 / 晴空浅 / 深空暗」。

## 2026-12-31（第七轮）— 复判上限可调、常驻角色词典（看图提取）、用量对比图与底部遮挡修复

- **省流复判上限（默认 `0.90`）**：
  - 「设置 → 高级识别偏好」为「判定把握度」补充说明，并新增「样图复判上限」滑块（`0.60~1.00`，默认 `0.90`，`1.00` 为强制全核验）；`PromptBuilder.planReferenceVerification` 对达到上限且非待归类的首轮结果直接跳过复判。
- **常驻角色词典 + 看图一键提取（ADR-012）**：
  - 新增 `CharacterProfile`（角色名必填，作品选填/不确定写「未知」，核心外貌弱化服饰权重）并持久化至 `SharedPreferences`；注入 `System Prompt` 前缀并纳入 `ruleSetHash`。
  - 新增 `BailianApiClient.extractCharacterProfileFromImage` 与 `ClassificationPipelineNotifier.extractCharacterFromAsset`。
  - 新增 `CharacterGlossarySheet`（设置页入口）并在 `PhotoDetailPage`（顶部栏 + 详情抽屉）接入一键「记入角色词典」，自动提取当前图核心特征。
- **Token 用量与模型对比可视化页面（`diagram-craft` A1 零新依赖）**：
  - 新增纯函数层 `UsageChartBuilder` 与 `AppDatabase.getModelUsageBreakdown()`（只读聚合兼容历史记录），设置累计按模型拆分 `modelUsageStats`。
  - 新增 `UsageStatsPage`（`CustomPainter` 绘制 Input/Output 构成条、各模型实际消耗堆叠水平条形图、5 款预设模型千张成本对比条形图），适配晴空浅/深空暗双主题与无障碍语义摘要。
- **移动端底部导航栏遮挡修复**：
  - `SettingsPage` 与 `RulesPage` 底部留白叠加 `MediaQuery.paddingOf(context).bottom`（`116.0 + bottomSafe`），解决三键导航栏机型最后一张卡片无法滚出悬浮胶囊底栏的问题。

## 2026-12-31（第六轮）— 双向样图复判、置信度校准、模型动态计价与脱敏诊断日志

- **模型动态单价与成本估算修正（ADR-011）**：
  - `AppDefaults.pricingForModel` 内置 5 款预设模型百炼参考单价（支持日期后缀快照），修正切换 `qwen3.8-flash` 等模型后估算费用仍按 `qwen3.5-flash` 计算的偏差；流水线首轮与复判分别按各自模型精确累加。
  - `SettingsPage` 模型预设说明同步最新输入/输出单价。
- **Prompt 置信度校准与角色命名增强**：
  - System Prompt 将 `reason` 置于 `confidence` 之前并给出分级标尺，抑制大模型置信度坍缩（全员输出 `0.95`）；明确引导优先辨认具体角色名与作品简称或规则指定称呼，严禁臆造。
  - `PromptBuilder.extractMeaningfulFileNameHint` 自动过滤 `IMG_`、`Screenshot_`、`mmexport`、`QQ图片`、纯数字与 UUID 等无意义名，仅将有效词根作为 `file_name_hint` 传入 User Prompt。
  - 视觉锚点提炼改用 `secondaryModel` + 768px 清晰度，提示词拆分为「核心不变特征」与「允许变化与边界」，提升跨换装识别稳定性。
- **双向参考样图二次复判与 Dry-Run 同步**：
  - 新增纯函数 `PromptBuilder.planReferenceVerification` 并抽取流水线公共方法 `_classifyAndMaybeVerify`：覆盖防误闯（`strict_ref_hit`）、次选召回（`secondary_ref_recall`）与非高密度文字防漏网（`higher_priority_ref_recall` / `uncategorized_ref_recall`），复判时目标图与参考样图均升至 768px。
  - `runDryRun` 同步接入双向复判，`DryRunPage` 新增「样图复判」标记与模型名展示。
- **开发者 AI 脱敏诊断日志**：
  - 新增 `AiTraceLogger`（`debug_logs/ai_trace.jsonl`，默认关闭，最多 300 条滚动保留，同 `rule_set_hash` 去重 `system_prompt`）；强制脱敏 `sk-...` 密钥与内联 Base64；隐私拦截仅记录命中类型，绝不写入 OCR 原文。
  - 「设置 → 高级识别偏好」新增默认关闭的开关及 `_AiDiagnosticLogSheet`（查看详情、复制全部 JSONL、清空）。
- **真机日志实测修复（ADR-011 迭代）**：
  - 短码 ID 映射：`PromptBuilder.buildRuleAliasMap` 生成 `r1`/`r2`… 替代 36 位 UUID 传入 Prompt，解析支持真实 UUID、短码、纯数字 `priority` 与精确中文名兜底，根治模型抄错输出 `"category_id": "4"` 误落「待归类」。
  - 平台噪声文件名过滤：补充 `bili_poster-*`、`bilibili_*`、`xhs_*`、`weibo_*` 等平台前缀 + 纯数字模式过滤（保留含中文/词根的有效文件名）。
  - 复判反确认偏误护栏：`verifyWithReferenceImages` 注入首轮初判摘要，严禁强行把首轮已认出的其他公域角色（如《蔚蓝档案》空崎日奈）改判为参考样图分类。
- **测试**：扩展 `prompt_builder_test.dart`、`bailian_models_test.dart`，新增 `ai_trace_logger_test.dart`。

## 2026-12-31（第五轮）— 根治大相册「整理新图」卡死闪退与提升样图上限

- **卡死与闪退根治（ADR-010）**：
  - `PerceptualHash` 移除 `BigInt`，改为 32-bit 双字 + SWAR popcount + 鸽巢原理 MIH 多索引分桶（4,000 张聚类由桌面 42s 降至毫秒级），并在 `MediaScanService.rebuildDuplicateClusters` 中通过 `Isolate.run` 后台执行。
  - `AppDatabase` 新增 `getPhotoScanIndex()` 预加载扫描索引、精简 `markMissingPhotosNotIn` 查询列、`applyDuplicateAssignments` 批量写入；扫描循环每 30 张让出事件循环。
  - `OcrService` 增加异步串行互斥锁并对 >600KB 原图降采样至 1024px 临时文件后识别与清理，避免多并发原图 OCR 引发 Native 堆 OOM。
  - `ClassificationPipelineNotifier._bumpDataRevision` 增加 800ms 节流（终态强制刷新）；`AssetThumbImageProvider` 补齐 `==`/`hashCode`。
- **样图上限提升**：
  - 新增统一常量：`maxDryRunSamples = 20`（原 5）、`maxReferenceImagesPerRule = 9`（原 3）、`maxVerifyRefImagesPerCandidate = 4`（原 2）；`DryRunPage` 实时展示 `试测中 (x/y)…`。
- **测试与文档**：新增 4,000 张聚类性能与边界回归测试（`perceptual_hash_test.dart`），补充参考样图上限断言（`responsive_layout_test.dart`），更新 `SPEC.md`、`PROMPT_AND_PIPELINE.md`、`DECISIONS.md`、`PROGRESS.md`。

## 2026-12-31（第四轮）— 原生相册体验全面升级（Phase 0–3 + QQ 风格选图器）

- **Phase 0**：将 `reference/` 加入 `.gitignore`，隔离本地外部参考资料。
- **Drift v3 与多维离线检索**：`categories` 新增 `pinned`、`cover_media_store_id`；新增 `getAllIndexedPhotos`、`getTopTags`、`searchPhotosAdvanced` 与纯 Dart `SearchQueryParser`（离线解析中文相对时间/年月/截图/GIF/横竖屏/含文字）；`SettingsRepository` 新增最近 10 条 `searchHistory`。
- **缩略图引擎与沉浸看图（Phase 1）**：`AssetThumbImageProvider` 接入 Flutter `imageCache`，实现 6 并发 LIFO 可视区优先调度与 260 条 LRU 字节缓存；Kotlin `FileOpsHandler` 新增 `sharePhoto` 原生 `Intent.ACTION_SEND`；`PhotoDetailPage` 升级为 `PageView.builder` 整相簿左右切图、双击/双指缩放自动锁翻页、下拉关闭、上滑液态玻璃 AI 详情抽屉（含重新 AI 分类与 OCR 复制）及底部 5 动作悬浮栏。
- **QQ 风格全屏选图器**：`GalleryPickerPage` 显式传入 `OrderOption(createDate DESC, updateDate DESC)` 保证最新照片置顶；顶部居中「最近照片 ⌄」下拉切相册（含封面与数量）；右上角编号勾选与点图/左下角「预览」全屏勾选分离。
- **时间轴、搜索与去重精修（Phase 2 & 3）**：首页新增「全部照片」入口与长按置顶、搜索维度胶囊与历史/高频标签面板；`CategoryPhotosPage` 升级按月分组、右侧快速滚动条（含月份气泡）、4 排序与 6 快捷筛选、全选/全选本月、底部批处理栏（改分类/物理整理/删除）与自定义封面；`DuplicatesPage` 新增预计释放空间统计与全屏清晰度对比页。
- **文档与测试**：更新 `AGENTS.md`、`docs/SPEC.md`、`docs/ARCHITECTURE.md`，追加 `ADR-009`；新增 `test/core/search_query_parser_test.dart`，扩展 `database_fts_test.dart` 与 `responsive_layout_test.dart`（42/42 全绿）。

## 2026-12-31（第三轮）— 百炼视觉模型升级与移除「待审」Tab

- **百炼模型核查与升级**：
  - 替换已于 2026-10-10 下线的 `qwen3-vl-flash`、`qwen-vl-plus`、`qwen-vl-max`（含 `-latest`），主力默认切换为 `qwen3.5-flash`（对齐 ≤128K 输出单价 ¥2.00/百万 Token），复判默认保留 `qwen3-vl-plus`，预设升级为 5 款在线多模态模型。
  - `SettingsRepository.load()` 新增百炼域名下已下线旧模型自动迁移写回逻辑，覆盖安装免手动重置；第三方自定义 Base URL 保持不变。
  - `BailianApiClient` 新增 `GET /models` 动态拉取能力（设置页模型选择弹窗支持「仅看多模态 / 全部」切换）；百炼 Qwen 请求默认传 `enable_thinking: false` 并对明确指向 `response_format` / `enable_thinking` 的 HTTP 400 做精确剥离降级重试；404 连接测试错误提示具体模型名称。
- **导航与架构精简**：
  - 全链路移除冗余「待审」模块（删除 `lib/features/inbox/`、精简 `AppShell` 为「相册 / 规则 / 设置」3 Tab、移除 `getInboxPhotos` 与 `LibraryStats.inboxCount`），同步修正相册首页 `onNavigateTab` 跳转索引；保持 Drift schema v2 不变。
- **文档与测试**：
  - 更新 `AGENTS.md`、`docs/SPEC.md`、`docs/ARCHITECTURE.md`、`docs/PROMPT_AND_PIPELINE.md`，追加 `ADR-008`。
  - 新增 `test/core/bailian_models_test.dart`，更新 `test/ui/responsive_layout_test.dart` 与 `test/data/database_fts_test.dart`。
- **验证结论**：`flutter analyze` 0 issues；`flutter test --no-pub` 37/37 通过；Debug APK 编译成功（35.4s）。

## 2026-12-31（第二轮）— 真机反馈精修、专属图标与稳定性/性能根治

- **品牌图标与启动页**：使用矢量抗锯齿渲染生成星匣相册全套 5 密度图标及 Android 8+ Adaptive Icon（`mipmap-anydpi-v26/ic_launcher.xml`、`ic_launcher_foreground.png`）；同步晴空浅/深空暗启动页背景色。
- **稳定性与性能根治**：
  - 消除 6 处嵌套 `Scaffold`；`_SensitiveKeywordsSheet` 独立管理 `TextEditingController` 生命周期，根治 `_dependents.isEmpty` 断言异常。
  - `RulesPage` 增加乐观开关状态与 `skipLoadingOnReload/Refresh: true`，彻底消除开关闪动。
  - `LiquidGlassBackground` 补齐状态栏深浅图标亮度适配（`AnnotatedRegion`）与光晕 `RepaintBoundary`；外层 `AppShell` 设 `resizeToAvoidBottomInset: false` 并引入 `KeyboardInsetSpacer` 消除软键盘弹出卡顿。
- **交互与功能补齐**：
  - 底部 4 Tab 支持上方内容区 `PageView` 滑动及底栏左右轻划切换（4 页 `AutomaticKeepAliveClientMixin` 保活）。
  - 扫描阶段去掉中部提示横幅，仅保留右上角加载动画；扫入「待归类」后自动衔接百炼 API 慢慢分类。
  - 分页相册选择器支持 3000+ 大相册懒加载；自定义分类页新增「+ 添加」手动移入照片，「待归类」页新增「AI 分类」入口；单张详情页补齐「物理整理」。
  - 设置页升级统一液态玻璃模型下拉框（主力/复判预设 + 自定义），补齐自定义命名模板输入框、自动物理整理方式 3 选 1、后台定时「同时自动 AI 分类」独立开关（每轮最多 20 张）。
- **验证结论**：`flutter analyze` 0 issues；`flutter test --no-pub` 32/32 通过；Debug APK 编译成功（跳过模拟器启动，待真机连接后覆盖安装）。

## 2026-12-31 — 双色液态玻璃 UX 重构、去重虚拟相册与 Milestone 2

- **文档与协作规范**：
  - 新增根目录 `AGENTS.md`（上下文指针路由、工程红线与常用验证命令）。
  - 新增 `docs/devlog/{PROGRESS,DECISIONS,CHANGELOG}.md`，并同步更新 `SPEC.md`、`ARCHITECTURE.md`、`PROMPT_AND_PIPELINE.md`、`README.md`。
- **数据库与去重（Drift v2）**：
  - `photos` 新增 `perceptual_hash`、`duplicate_group_id`、`duplicate_kind`、`duplicate_ignored`。
  - 扫描新图/变动图直入「待归类（`uncategorized`）」，自动 AI 分类从「待归类」取图上传。
  - 新增内置兜底相册「重复与相似（`duplicates`）」，结合快速 `fileHash` 与纯 Dart 64-bit dHash（修复 64 位有符号 `int` 转 hex 负数缺陷，改用 `BigInt`）聚类；新增 `DuplicatesPage` 支持预览、系统确认删除或忽略。
  - 同步刷新 v1 升级用户的系统兜底类名称（`待归类` / `重复与相似` / `隐私与排除`）。
- **Milestone 2 原生与后台能力**：
  - 新增 Kotlin `FileOpsHandler`（`com.starfolio.album/file_ops`）四步原子物理事务 + 按需 `MANAGE_EXTERNAL_STORAGE` + `DCIM/Camera` 风险保护 + `MoveLedgerPage` 一键撤销。
  - `BailianApiClient` 与流水线接入低置信度（`0.50 <= confidence < 0.80`）参考样图二次复判。
  - 接入 `workmanager`（`^0.10.11`）充电 + Wi-Fi 定期增量扫描（不自动消耗云端 Token）。
- **双色液态玻璃与 toC 体验重构**：
  - 新增 `StarfolioGlassTheme` 与 `LiquidGlassBackground` / `LiquidGlassSurface` / `GlassSurfaceCard`（晴空浅玻璃 / 深空暗玻璃 / 跟随系统）。
  - 重构悬浮玻璃胶囊底栏/侧边轨、首页 3 步引导与三格「其他相簿」、审阅单手确认浮板（含撤销）、规则页灵感标签与进阶折叠、精简设置页（渐进披露）。
  - 视觉复核修复手机竖屏底部提示被悬浮底栏遮挡问题（留白改为 `112 + 系统安全区`）。
- **验证结论**：`flutter analyze` 0 issues；`flutter test --no-pub` 27/27 通过；真机 `2710407a` 与模拟器 `emulator-5554` 同步装包冷启零异常。

## 2026-12-30 — Milestone 1 核心可用 MVP

- **Commits（分支 `main`）**：
  - `35a396e`：`docs: 落盘星匣相册规格书、架构与 Prompt 规范文档`
  - `d1d0af1`：`chore: 初始化 Flutter Android 工程并配置包名、ML Kit 中文离线模型与构建参数`
  - `11f0ce3`：`feat: 实现核心规则工具、隐私守卫、命名清洗与 Drift FTS5 数据库`
  - `f848a4b`：`feat: 实现百炼 API 客户端、离线 OCR、增量扫描与并发分类流水线`
  - `e60c341`：`feat: 实现四大 MVP 页面与自适应导航壳（含平板双列与安全区打磨）`
  - `8af39bf`：`test: 添加核心工具单测、FTS5 检索测试与四视口布局校验`
- **验证结论**：`flutter analyze` 0 issues；`flutter test --no-pub` 21/21 通过；`End_Pixel_Tablet_API35` 4 视口深浅双色验收 0 P0 / 0 P1。
