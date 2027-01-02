# 架构与设计决策日志（ADR）

> 本文档仅记录关键决策的“原因、取舍与放弃方案”，避免后续迭代无意回退或重复踩坑。

## ADR-001：FTS5 `trigram` 结合 1~2 字中文短词 `LIKE` 兜底

- **背景**：SQLite FTS5 `tokenize='trigram'` 以连续 3 字符建倒排索引，搜 1~2 字中文（如“报销”“猫猫”）无法命中。
- **决策**：检索词长度 `>= 3` 走 `photos_fts MATCH`；`< 3` 字走转义后的跨字段 `LIKE '%kw%'`（混合查询用 `AND` 组合）；同时依赖 `sqlite3_flutter_libs` 避开部分系统 SQLite 缺 FTS5。
- **状态**：已采纳并由 `test/data/database_fts_test.dart` 守护。

## ADR-002：Windows 跨盘符环境关闭 Kotlin 增量缓存

- **背景**：本机 Pub 缓存在 `C:` 盘、工程在 `D:` 盘，Kotlin 增量编译关闭缓存时触发 `this and base files have different roots` 报错。
- **决策**：在 `android/gradle.properties` 显式配置 `kotlin.incremental=false`；网络代理仅通过单次命令环境变量注入（`GRADLE_OPTS` / `JAVA_TOOL_OPTIONS`），不污染全局或受追踪配置。
- **状态**：已采纳。

## ADR-003：双色液态玻璃视觉体系与实时 Blur 性能红线

- **背景**：用户在原型对比后确认保留「晴空浅玻璃」与「深空暗玻璃」作为双色模式。Flutter Android 在长列表网格上叠加大量 `BackdropFilter` 会导致显存带宽开销激增与滚动掉帧。
- **决策**：实时 `BackdropFilter` 严格限定于悬浮 Chrome（悬浮底部胶囊导航/侧边胶囊轨、搜索胶囊、顶栏动作胶囊、待审确认浮板、弹窗/抽屉），单屏活跃 Blur ≤ 4 处；相册网格与列表卡片采用无 Blur 高透半透明表面 + 镜面高光描边；响应高对比度/降透明设置自动回退至更不透明表面。
- **状态**：已采纳。

## ADR-004：面向 toC 的设置页渐进式披露

- **背景**：初版设置页首屏直接平铺 Base URL、主力/复判模型、阈值、并发、预算、Tokens 与 M2 预告，对普通用户认知负担过重。
- **决策**：首屏仅保留 AI 服务连接（1 个 API Key + 测试保存）、隐私拦截总开关、命名 3 预设、外观双色切换与紧凑索引花费条；Base URL、模型名、阈值、并发、预算保护与 Token 明细收拢至二级折叠或子页。
- **状态**：已采纳。

## ADR-005：扫描直入「未分类」与零依赖 dHash 去重虚拟相册

- **背景**：用户希望扫描后的图片先统一进入「未分类（待归类）」兜底，自动分类再从未分类取图上传；同时需要专门的去重虚拟相册展示完全相同与极其相似的图片，由用户自主决定是否删除。
- **决策**：
  - 增量扫描新图直接写入 `classifications(category_id = 'uncategorized')` + `status = 'pending'`；流水线从 `uncategorized` 中筛选非隐私拦截照片上传。
  - 新增系统不可删除兜底相册 `duplicates`（「重复与相似」）。
  - 完全相同使用快速 `fileHash`（头尾 64KB + 文件大小 SHA-256）；极其接近使用纯 Dart 64-bit dHash（`dart:ui` 解码 64px 缩略图下采样为 `9×8` 灰度，汉明距离 `<= 5` 归组），零新增第三方图像库。
  - 删除必须经用户主动选择并调用系统 `PhotoManager.editor.deleteWithIds` 确认，严禁自动静默删图。
- **状态**：已采纳。

## ADR-006：Kotlin 四步原子物理事务与 `DCIM/Camera` 安全保护

- **背景**：Android 11+ 分区存储与云相册同步存在文件覆写、黑图残影、时间线错乱与误移相机目录同步删云端照片的风险。
- **决策**：物理操作统一收敛于 Kotlin `MethodChannel`（`com.starfolio.album/file_ops`），按“目标冲突自动后缀 → 复制并校验字节一致后删源 → 回写 `original_mtime` → `MediaScannerConnection.scanFile`”四步执行，并全量记录 `move_ledger` 支持逆向撤销。首次触发才申请 `MANAGE_EXTERNAL_STORAGE`；`DCIM/Camera` 默认启用「仅虚拟分类」保护并需首次风险确认。
- **状态**：已采纳。

## ADR-007：真机反馈根治（防 `_dependents.isEmpty`、防闪动、键盘性能隔离与扫描自动衔接）

- **背景**：真机实测暴露 4 类典型 Flutter 体验/稳定性问题：① 偶现 `_dependents.isEmpty` 断言红屏；② 规则卡片点击开关时整卡闪烁；③ 软键盘弹起略卡顿；④ 扫描时顶部横幅冗余且需多点一次才开始百炼分类。
- **决策**：
  - **消除断言红屏**：移除全部 6 处嵌套 `Scaffold`（改为单层 `LiquidGlassBackground(child: Scaffold(...))`）；将弹窗内的 `TextEditingController` 收敛进独立 `StatefulWidget` 确保关闭动画结束后再 `dispose()`；`PageView` 切页前强制 `unfocus()`。
  - **防闪动与丝滑动画**：列表开关引入本地乐观状态 `_optimisticEnabled`，所有 AsyncValue 监听显式开启 `skipLoadingOnReload: true` 与 `skipLoadingOnRefresh: true` 并包裹 `RepaintBoundary`。
  - **键盘性能隔离**：外层 `AppShell` 设置 `resizeToAvoidBottomInset: false` 避免悬浮玻璃底栏随键盘逐帧重算 Blur；背景环境光晕包裹 `RepaintBoundary`；表单底部避让抽离为独立叶子组件 `KeyboardInsetSpacer`，防止 `viewInsets.bottom` 动画触发整页重建。
  - **扫描与自动分类衔接**：大相册按页刷新避免高频刷屏，扫描阶段仅保留右上角胶囊动画，扫描完入库「待归类」后若已配 Key 且有启用规则则自动衔接百炼 API 慢慢分类。
- **状态**：已采纳并由新增 Widget 回归测试守护。

## ADR-008：百炼模型下线核查、关闭混合思考与移除冗余「待审」Tab

- **背景**：真机连接测试时默认模型 `qwen3-vl-flash` 返回 `HTTP 404: Model not exist.`（阿里云百炼已于 2026-10-10 正式下线 `qwen3-vl-flash`、`qwen-vl-plus`、`qwen-vl-max`）；同时产品上 AI 已自动分类且相册内支持手动移类，「待审」独立 Tab 冗余增加导航负担。
- **决策**：
  - **模型预设与自动迁移**：主力默认切换为 `qwen3.5-flash`（对齐 ≤128K 档输入 ¥0.2 / 输出 ¥2.0 每百万 Token），复判默认保留 `qwen3-vl-plus`，预设仅保留在线多模态模型（`qwen3.5-flash` / `qwen3.8-flash` / `qwen3-vl-plus` / `qwen3.7-plus` / `qwen4-max`）；在 `SettingsRepository.load()` 中仅对阿里云百炼域名自动迁移已下线模型并写回，保障覆盖安装免手动重置。
  - **动态拉取与思考控制**：`BailianApiClient` 新增 `GET /models` 动态拉取能力（`SettingsPage` 支持一键拉取并筛选多模态）；百炼 Qwen 请求默认传 `enable_thinking: false` 避免非流式混合思考耗尽 token 或拖慢速度，并对明确提及 `enable_thinking` / `response_format` 的 HTTP 400 做精确剥离降级重试。
  - **移除「待审」模块**：彻底删除 `lib/features/inbox/`、底栏/侧边轨「待审」入口、`getInboxPhotos` 与 `LibraryStats.inboxCount`；底栏精简为「相册 / 规则 / 设置」3 项并同步更新首页 `onNavigateTab` 索引；保持 Drift schema v2 不变以确保覆盖安装零数据破坏。
- **状态**：已采纳并由 `test/core/bailian_models_test.dart` 与 `test/ui/responsive_layout_test.dart` 守护。

## ADR-009：参考原生相册与 QQ 选图交互的零新依赖体验升级

- **背景**：参考本机原生相册（Flutter HyperGallery，静态分析仅提取设计思路，已将 `reference/` 加入 `.gitignore`）及 QQ 选图器交互，当前短板集中在缩略图缓存无并发控制、大图页无法左右滑切、大相册缺少时间轴与筛选、选图器无法切换相册且未显式按最新时间置顶。
- **决策**：
  - **缩略图引擎**：自研 `AssetThumbImageProvider` 接入 Flutter `imageCache`，内置 6 并发 LIFO 可视区优先队列、在途请求去重与 260 条 LRU 字节缓存。
  - **全屏沉浸看图 + 原生分享**：`PhotoDetailPage` 升级为 `PageView.builder` 整相簿切图 + `InteractiveViewer`（缩放态自动锁翻页）+ 下拉返回 + 上滑液态玻璃 AI 详情抽屉；系统分享通过 Kotlin `MediaStore` ContentUri + `Intent.ACTION_SEND` 实现，零新增三方库。
  - **QQ 风格全屏选图器**：显式传入 `OrderOption(createDate DESC, updateDate DESC)` 保证最新照片置顶；顶部居中「最近照片 ⌄」下拉面板支持封面/数量展示与无缝切相册；右上角编号勾选与左下角/点图大图预览分离。
  - **Drift v3 与离线多维检索**：`categories` 增加 `pinned` 与 `cover_media_store_id`（严格保持数据库仅 3 个系统兜底类，「全部照片」仅作虚拟视图标识 `__all__`）；新增纯 Dart `SearchQueryParser` 离线解析中文时间词与媒体/方向维度。
- **状态**：已采纳并由 `search_query_parser_test.dart`、`database_fts_test.dart`、`responsive_layout_test.dart` 守护。

## ADR-010：大相册去重聚类多索引分桶（MIH）、OCR 串行降采样与样图上限提升

- **背景**：真机 3,760 张相册点击「整理新图」后卡死并闪退。定位发现两处核心瓶颈：① `PerceptualHash.clusterDuplicates` 采用 O(n²) 双重循环 + `BigInt.tryParse` 与 64 轮移位（桌面单测 4,000 张耗时高达 **42 秒**，手机端直接触发 ANR/OOM）；② 扫描自动衔接分类时，3 个并发 worker 同时将原图直接送入同一个 ML Kit `TextRecognizer`，诱发 Native 堆峰值 OOM；此外存在逐张查库、`markMissingPhotosNotIn` 全列读 `ocr_text`、每完成 1 张即全局刷新 UI 及 `AssetThumbImageProvider` 缺 `==`/`hashCode` 问题。
- **决策**：
  - `PerceptualHash` 全程改用 32-bit 双字整数 + SWAR popcount（零 `BigInt` 分配），并对 `1 <= maxHamming <= 8` 使用鸽巢原理多索引分桶（`bands = maxHamming + 1`），且将聚类迁入 `Isolate.run` 后台执行。
  - `AppDatabase` 新增轻量 `getPhotoScanIndex()` 预加载索引、`markMissingPhotosNotIn` 仅查两列、`applyDuplicateAssignments` 改 `batch` 写入；扫描循环每 30 张让出事件循环。
  - `OcrService` 内置异步串行互斥锁，并对 >600KB 原图降采样至 1024px JPEG 临时文件供 ML Kit 识别（`finally` 清理）；`ClassificationPipelineNotifier._bumpDataRevision` 增加 800ms 节流（终态强制刷新）；`AssetThumbImageProvider` 补齐 `==`/`hashCode`。
  - 统一抽出上限常量：`maxDryRunSamples = 20`、`maxReferenceImagesPerRule = 9`、`maxVerifyRefImagesPerCandidate = 4`，并给 Dry-Run 补齐实时进度显示。
- **状态**：已采纳并由 `perceptual_hash_test.dart`（4,000 张 <500ms）与 `responsive_layout_test.dart` 守护。

## ADR-011：解耦置信度触发的双向样图复判、模型动态计价与脱敏 JSONL 诊断日志

- **背景**：真机实测发现三类问题：① 缺少打分标尺时视觉模型普遍置信度坍缩在 `0.95`，导致旧逻辑（`0.50 <= confidence < 0.80`）几乎从未触发参考样图复判，出现同画风角色误闯「AI形象」与换装角色漏入「二次元图片」；② `estimateCostCny` 写死 `qwen3.5-flash` 单价，切换 `qwen3.8-flash` 后费用预估失真；③ 缺少可控的脱敏 AI 输入输出日志，难以用真实数据定位误判根因。
- **决策**：
  - **置信度校准 + 双向复判解耦**：System Prompt 将 `reason` 前置到 `confidence` 之前并定义分级标尺；同时不再依赖自报置信度决定是否复判，改由 `PromptBuilder.planReferenceVerification` 按规则结构触发（命中参考样图类必复核防误闯、次选命中复核、非高密度文字图落入待归类或更低优先级通用大类时召回前序参考样图类对比防漏网）；复判与锚点提炼统一提升至 768px 清晰度，且 `runDryRun` 与正式流水线共用同一套逻辑。
  - **跨换装锚点与文件名线索**：视觉锚点提炼改用 `secondaryModel` 并显式拆分「核心不变特征」与「允许变化与边界」；User Prompt 仅注入过滤流水号/UUID 后的有效 `file_name_hint`。
  - **按模型动态计价**：在 `AppDefaults.pricingForModel` 内置 5 款预设模型参考单价（支持快照后缀前缀匹配），流水线首轮与复判分开核算。
  - **零数据库变更的脱敏诊断日志**：新增默认关闭的 `AiTraceLogger`（App 私有目录 `debug_logs/ai_trace.jsonl`，滚动 300 条，同 `rule_set_hash` 去重 `system_prompt`），强制脱敏密钥与内联 Base64，隐私拦截绝不接收或记录 OCR 原文。
- **状态**：已采纳并由 `prompt_builder_test.dart`、`bailian_models_test.dart`、`ai_trace_logger_test.dart` 守护。
- **实测补充（2026-12-31 真机 `ai_trace.jsonl` 分析）**：
  - 暴露 3 个代码级问题并立即修复：① 36 位 UUID 导致复判输出 `"category_id": "4"` 误入 `uncategorized` → 改为稳定短码 `r1`/`r2`… 并在解析时依次兼容 UUID / 短码 / 纯数字 `priority` / 规则中文名；② `bili_poster-1798709715865` 干扰模型臆测 → 补全平台自动前缀 + 纯数字噪声过滤；③ 复判未携带首轮初判导致强行往参考样图凑（且真机当时复判模型配成更弱的 `qwen3.5-flash`） → 复判注入首轮初判摘要与反确认偏误护栏，并提示复判模型应不弱于主力模型。

## ADR-012：可调省流复判上限、常驻角色词典（看图提取）与零依赖用量可视化

- **背景**：第二轮真机日志验证 8/8 命中后进一步暴露 3 项体验需求：① 大批量扫库希望跳过高置信度图（`>= 0.90`）的重复复判以节省 60%+ 费用；② 边缘角色/OC 命名偶有保守波动，需要低门槛的角色词典（支持看图提取、作品选填/未知、弱化易换衣物权重）并在大图浏览页一键收录；③ 需要简洁直观地查看总 Token 消耗与各模型实际/预估成本对比。此外真机小米三键导航栏下设置页末尾卡片会被悬浮胶囊底栏遮挡且滑不到底。
- **决策**：
  - **可调复判上限**：默认 `0.90`，在 `0.60~1.00` 可调（`1.00` 强制全核验），兼顾精度与批量成本。
  - **零 DB 迁移角色词典**：存 `SharedPreferences`，拼入固定前缀 `System Prompt` 并参与 `ruleSetHash`；Prompt 明确弱化服饰/背景权重且「未知」作品不拼入标题；AI 提取接口与 `PhotoDetailPage` 一键入口打通。
  - **遵循 `diagram-craft` A1 零新依赖可视化**：采用纯 Dart `UsageChartBuilder` + `CustomPainter` 绘制 2D 水平堆叠/对比条形图（Okabe-Ito 衍生克制色板、等宽数字、空态引导、双主题兼容），合并设置累计与数据库历史只读聚合，不引入重型图表三方库。
  - **底部留白叠加系统安全区**：`SettingsPage` 与 `RulesPage` 统一改为 `116.0 + MediaQuery.paddingOf(context).bottom`。
- **状态**：已采纳并由 `prompt_builder_test.dart`、`bailian_models_test.dart`、`usage_chart_data_test.dart`、`responsive_layout_test.dart` 守护。

## ADR-013：应用资源三层路径防护、去重风险置顶与原生级交互打磨

- **背景**：真机深度体验发现 4 类核心改进点：① 角色词典提取易混入「笑脸」等高可变表情导致误匹配；② 「重复与相似」未优先暴露误删成本高的截图/文字组；③ Android `MediaStore` 可能扫入未放 `.nomedia` 的小众游戏/应用内置图，一旦物理移动/删除可能破坏其他应用；④ 需补齐短长按滑选、仿原生毛玻璃相簿菜单、直跳系统文件管理器、液态水滴底栏动效与更分层的设置结构。
- **决策**：
  - **路径三层防护**：`MediaPathGuard` 提供默认开启的常用用户目录白名单（`DCIM`/`Pictures`/`Download`/`Documents` 等）与高危路径黑名单（`Android/data`、`obb`、隐藏目录、缓存词、包名形态），并在物理整理服务做最后一道强制跳过护栏。
  - **去重截图/文字置顶 + 时间降序**：`DuplicateGroup` 计算 `hasScreenshotOrText` 与 `latestPhotoTime`，默认保留预选副本但显式标注「含截图/文字 · 请核对」及来源相册名。
  - **表情与动作零入典**：在提取与分类双端 Prompt 中明文禁止将表情/情绪、姿势、服装、背景作为角色匹配依据。
  - **零新增依赖原生与动效升级**：Kotlin `FileOpsHandler` 增加 `openFolder`（`DocumentsContract` 多级兼容降级）；`AppShell` 实现 `PageController` 驱动的液态水滴拉伸指示器与首帧后数据预热。
- **状态**：已采纳并由 `media_path_guard_test.dart`、`database_fts_test.dart`、`responsive_layout_test.dart` 守护。

## ADR-014：全仓审计 P0 根治、底栏恒定 `viewPadding` 定位与原生级滑条/多选态

- **背景**：真机深度体验与 `/code-reviewer` 全仓模式 D 审计发现 3 项 P0 缺陷（物理整理/撤销未同步新 `mediaStoreId`、并发物理整理同名文件竞态误删、「重新 AI 分类」未置回 `pending`）及多项 P1/体验问题（`ScrollController` `_positions.length == 1` 红屏、键盘弹收底栏随 `SafeArea` 移位掉帧、导航滑块过浓遮字、取消最后一张退出多选、隐私身份证带空格漏检等）。
- **决策**：
  - **原生串行 + ID 同步**：`FileOpsHandler.kt` 统一使用单线程 `Executor` + `createNewFile()` 原子占位 + `canonicalPath` 边界校验，并同步解析回传 `newMediaStoreId`。
  - **底栏恒定位置与原版通透感**：`AppShell` 底栏放弃随键盘归零的 `SafeArea`，直接按 `MediaQuery.viewPaddingOf(context).bottom` 固定定位；滑块恢复原版 `g.navActiveBg` 通透质感并去除点击波纹，严格校验 `controller.positions.length == 1`。
  - **相册内页独立多选态与局部刷新滑条**：`_inSelectionMode` 与 `_selectedIds.isNotEmpty` 解耦；右侧日期滑条改用 `ValueNotifier` 局部刷新并自动淡入淡隐；增加上下羽化渐变边界与自定义分类右下角悬浮圆加号。
  - **隐私 fail-closed 与轻量落盘**：身份证正则兼容空格/短横线分隔；开启隐私拦截时 OCR 失败保守跳过；Token 统计走 `saveUsageOnly` 串行队列避免高频写 Keystore。
- **状态**：已采纳并由 `privacy_guard_test.dart`、`database_fts_test.dart`、`responsive_layout_test.dart` 守护。

## ADR-015：移除外部文档 URI 授权标志修复 `openFolder`、选图器双视图与去预算上限

- **背景**：真机（Xiaomi 15 / HyperOS）实测点击「所在文件夹」无反应；同时反馈 8 项体验问题（首页搜索快捷标签常态占位、去重卡片头部窄屏溢出、时间滑条热区过宽、规则拖拽方角遮挡、单次预算上限无需求、选图器缺少应用内虚拟相册视图、排除相册需拆分勾选与跳文件夹、大图顶栏按钮重复）。
- **决策**：
  - **外部目录跳转**：经 `adb` 与 `resolve-activity` 实测确认，不能对非本应用持有的 `com.android.externalstorage.documents` URI 附加 `FLAG_GRANT_READ_URI_PERMISSION`，否则触发 `SecurityException`；同时补充 `resource/folder` `<queries>` 与 Intent 降级候选。
  - **搜索下拉与滑条热区**：快捷维度与高频标签仅在搜索框聚焦时以下拉卡片展现；滑条手势严格收敛在右侧滑块胶囊本身，避免吞没上下网格滚动与点击。
  - **规则透明拖拽与选图器双视图**：拖拽 `proxyDecorator` 采用 `MaterialType.transparency`；选图器保持文件夹视图默认入口，增加同构「虚拟相册」视图并共享勾选列表。
  - **精简死需求**：全链路移除「单次预算保护上限」。
  - **MT 管理器定位优先策略**：MT 管理器（`bin.mt.plus` / `bin.mt.plus.canary`）未注册目录查看 Intent，但导出接收单张媒体 `content://` URI 的 `OpenFileActivity`（「定位所在位置」）；因此 `openFolder` 在具备 `mediaStoreId` 时优先显式唤起该组件，未安装或失败时无缝回退标准目录 Intent（不针对小米文件管理加私有直达分支）。
- **状态**：已采纳并由 `responsive_layout_test.dart` 与真机装包实测守护。

## ADR-016：Drift v4 回收站与虚拟视频相册、GIF 动图渲染、文件夹应用选择器与高密度网格升级

- **背景**：深度实测暴露多项高频相册能力缺口与交互优化需求：① 删除照片/重复副本缺乏回收站缓冲；② 本地视频需要统一浏览、原生播放、重命名与定向移至应用视频目录，同时不可混入 AI 分类流水线；③ GIF 动图走缩略图静态转码导致丢帧或裂图；④ 文件夹打开不应硬编码强制跳转 MT 管理器，应让用户从已安装文件管理器中自主选择并保留 MT 管理器高亮定位优势；⑤ 首页分类与相册内页需提高信息密度，规则参考样图区需精简去冗，去重页需支持全量全局重算，并焕新液态玻璃桌面图标。
- **决策**：
  - **Drift v4 零破坏扩展与虚拟视图边界**：`photos` 表新增 `media_type`、`duration_ms`、`trashed_at`，数据库严格保持仅预置 3 个不可删除系统类（`uncategorized`、`duplicates`、`excluded`）；「回收站（`__trash__`）」与「视频（`__videos__`）」为纯虚拟视图。普通相簿、大图详情与去重页删除默认软删至回收站并提供撤销/恢复，仅「彻底删除」与「清空回收站」触发系统不可逆删文件；视频不入 `classifications` 与 AI 队列，物理整理仅允许移入 `Movies/Starfolio` 并全量写入 `move_ledger`。
  - **GIF 多帧原字节播放与视频关键帧隔离**：`AssetThumbnail` 支持 `isGif` / `animateGif` 参数，GIF 大图走原字节多帧解码；视频详情页固定以 `size: 1080, fullResolution: false` 渲染关键帧封面，避免读取数百 MB 视频原文件造成 OOM，播放交由原生 `openVideo` 拉起外部视频播放器。
  - **用户自选文件夹打开器 + MT 官方适配**：Kotlin `FileOpsHandler` 提供 `queryFolderOpeners` / `openFolderWithOption`，动态列出已安装文件管理器与系统选择器兜底；仅当设备已安装 MT 管理器时将其纳入列表并标注「官方适配 · 直达高亮定位」，不再硬编码自动跳转。
  - **高密度布局、规则精简与全局重算**：首页「我的分类」调整为响应 3/4/5 列，「其他相簿」调整为 3 行对称双列（含回收站与视频）并移除底部说明文案；相册网格升级为 4/6/8 列；规则编辑页移除冗余「启用此分类」开关并重构样图区；去重页新增「全局重算」以重置忽略标记并全量重聚；同步更新 Android 自适应与传统液态玻璃图标。
- **状态**：已采纳并由 `database_fts_test.dart` 与 `responsive_layout_test.dart`（含 4 视口 + 软键盘回归）守护。

## ADR-017：极简星匣图标、非标准目录免误排、排他置信度校准与 9 图多宫格复判

- **背景**：真机实测暴露 5 类改进点：① 旧液态玻璃图标光晕细节过多不够简洁有记忆点；② 选图器顶栏按钮与下拉切换重复、首页「其他相簿」副标题冗余、角色词典外层与弹窗重复出现「选图 AI 提取」；③ 默认开启「仅扫描常用用户目录」导致 `1.game中转站/美图` 等合法用户目录被批量误排进「隐私与排除」；④ 首轮模型对通用大类（如「二次元图片」）自报 `92%~100%` 触发 `0.90` 省流上限，锁死了跨类防漏网复判，且多 AI 娘同处一类时单靠前 4 张样图覆盖不全；⑤ 角色词典单图提取容易残留偶然特征且未绑定归属分类。
- **决策**：
  - **极简图标视觉识别**：回归 Star + Folio 单一强记忆点符号（晴空星匣靛蓝渐变底 + 双层白卡 + 柔和四芒星 + 克制微星），采用 2048px 矢量超采样生成全套 5 密度 PNG 与 Adaptive Icon。
  - **目录排除交还用户**：保留应用缓存/系统资源黑名单保护（`excludeAppResourceDirs = true`），将 `scanUserDirsOnly` 默认改为 `false` 并执行一次性迁移，同时在新手引导中加入可选「排除无需整理的文件夹」入口。
  - **排他校准 + 解耦跨类防漏网 + 多宫格拼图**：Prompt 要求落入低优先级大类前先做反向排除并输出 `has_rule_overlap` / `runner_up_confidence`，代码层执行确定性排他折扣；省流跳过上限仅作用于 `strict_ref_hit`，不再截断跨类防漏网与次选召回；参考样图超 4 张时本地合成为 2×2 多宫格拼图以覆盖全部 9 张样图。
  - **角色词典 3 图提取与分类绑定**：支持 1~3 张图交叉提炼核心不变特征，增加可选 `preferredCategoryId` 打通「认出角色 → 优先归属分类」。
- **状态**：已采纳并由 `prompt_builder_test.dart`、`bailian_models_test.dart` 与 `responsive_layout_test.dart` 守护。

## ADR-018：用量统计多图型可折叠重构与零依赖 `TextureRegistry + MediaPlayer` 内置视频播放

- **背景**：用户实测提出两项体验改进：①「用量与模型对比」页全部使用横向长条过于同质化，且缺少每日趋势、渠道归因与模块化折叠；② 视频详情页点击播放按钮直接唤起系统分享/外部播放器选择面板，打断浏览体验。
- **决策**：
  - **多图型与渠道/日趋势持久化（零新依赖）**：纯 Flutter `CustomPainter` 组合环形图（总输入输出占比、各模型输入输出占比、各渠道占比）、竖向柱状图（各模型实际消耗、预设模型千张成本）与折线面积图（每日消耗趋势 7/14/30 天），全部模块独立可折叠并支持「全部展开/收起」；按模型/渠道/自然日三维度存入 `SharedPreferences`（日统计上限 90 天）并与 Drift 历史只读聚合取大值兼容老数据。
  - **零依赖原生应用内视频播放**：不引入 `video_player` 第三方包，直接通过 `MethodChannel("com.starfolio.album/video_player")` 桥接 Android 原生 `TextureRegistry` + `Surface` + `MediaPlayer`（`InlineVideoPlayerHandler.kt`），优先使用 `MediaStore` content URI 播放并按 `MediaMetadataRetriever` 旋转角校正宽高比；`PhotoDetailPage` 原地渲染 `Texture` 并提供播放/暂停/进度条/静音/重播控制条，切页/退后台自动暂停释放，保留「外部打开」图标作为特殊编码视频的手动兜底。
- **状态**：已采纳并由 `usage_chart_data_test.dart`、`bailian_models_test.dart`、`database_fts_test.dart` 与 `responsive_layout_test.dart` 守护。

## ADR-019：外部选图能力（`ACTION_PICK` / `GET_CONTENT`）、多图批量分享与 `StarfolioDocumentsProvider`

- **背景**：用户希望其他 App 选择图片/视频时能直接调用星匣按 AI 分类或中文搜图挑图，同时覆盖微信/QQ 等自研内置相册的高频发图场景，以及系统文件选择器（SAF）挂载需求。
- **决策**：
  - **独立任务栈外部选图入口（机制 A）**：新增继承 `MainActivity` 的 `ExternalPickerActivity`（`taskAffinity="com.starfolio.album.picker"`, `excludeFromRecents="true"`），注册 `ACTION_PICK` / `ACTION_GET_CONTENT`（含 `CATEGORY_OPENABLE`、`image/*`、`video/*`）；通过 `ExternalPickerHandler` 解析单多选与 MIME 限制，由 `ExternalMediaPickerPage` 提供「虚拟相册 + 系统文件夹 + 离线搜图」，回传时同时写入 `data`、`clipData` 与 `FLAG_GRANT_READ_URI_PERMISSION`。
  - **只读 SAF 虚拟相册挂载（机制 B）**：新增 `StarfolioDocumentsProvider`（`content://com.starfolio.album.documents`），以 `SQLiteDatabase.OPEN_READONLY` 短连接读取 `app_flutter/starfolio_db.sqlite`，使用标准 SQLite `LIKE` 搜索（规避部分 Android 系统 SQLite 缺 FTS5 trigram），并严格过滤 `excluded` 分类、敏感拦截项与回收站。
  - **反向多图分享互补**：在 `FileOpsHandler` 与 `CategoryPhotosPage` 多选栏补齐 `ACTION_SEND_MULTIPLE` 批量分享，服务微信/QQ/小红书等无法被外部选图接管的自研相册 App。
- **状态**：已采纳并由 `external_picker_and_share_test.dart`、`responsive_layout_test.dart` 及真机 `query-activities` / `content query` 验证守护。

## ADR-020：零新增依赖图片编辑、Drift v5 收藏、后台任务解耦与视频零 Blur 渲染

- **背景**：真机反馈提出 5 项高频需求：① 学习原生相册增加方形裁切/旋转、6 项标记（画笔/马赛克/橡皮/规则图形/文字/签名，不含贴纸）与收藏功能；② 统一应用内 SnackBar/Toast 停留时长至 1.5s；③ 本地自动扫描无需充电与 Wi-Fi 约束，后台自动 AI 整理需独立三档控制（关闭/充电+Wi-Fi/实时）；④ 视频播放存在轻微卡顿需做性能优化。
- **决策**：
  - **统一 1.5s 提示**：新增 `AppDefaults.snackBarDuration`（1500ms）与 `showAppSnackBar` / `showAppSnackBarWithMessenger`，避免各页面硬编码不一致，且新提示自动顶替前一条。
  - **后台调度双任务解耦**：将本地扫描（无约束，15m/1h/6h 三档周期）与自动 AI 整理（`off` / `charging_wifi` 1h / `realtime` 15m 兜底 + 前台 `PhotoManager` 变更防抖）拆为两个独立 WorkManager 任务，确保用户无需开启充电+Wi-Fi 即可保持索引新鲜。
  - **Drift v5 收藏跨媒体统一**：在 `photos` 表新增幂等 `is_favorite` 列，虚拟相簿 `__favorites__` 同时汇聚收藏的图片与视频（排除回收站与缺失文件），不占用自定义分类。
  - **视频播放三级优化**：原生层使用后台单线程 `prepExecutor` 消除起播主线程 I/O，优先 `SurfaceProducer` 零拷贝通道并主动回调 `onCompleted`；Dart 控制器通过 `positionMsNotifier` 局部刷新进度且隐藏控制栏时停轮询；Flutter UI 层对 `Texture` 包裹 `RepaintBoundary` 并在播放期禁用叠层实时 `BackdropFilter`。
  - **零依赖图片编辑与免权限另存**：基于 `CustomPainter` + `Canvas.saveLayer`（马赛克 `BlendMode.srcIn`、橡皮 `BlendMode.clear` 不伤底图）与 `PictureRecorder` 离屏合成导出 JPEG，手写签名矢量化存 `SharedPreferences`；默认通过 Android 10+ `MediaStore` `IS_PENDING` 另存新图，免除 `MANAGE_EXTERNAL_STORAGE`。
- **状态**：已采纳并由 `image_editor_models_test.dart`、`background_sync_test.dart`、`database_fts_test.dart`、`responsive_layout_test.dart`（125/125）守护。

## ADR-021：编辑器恒定画布悬浮叠层与双指缩放、首页 1+6 对称卡片及状态横幅全情景精简

- **背景**：第十七轮真机实测暴露 6 项体验问题：① 编辑器切换裁切/标记或展开参数区时挤压主画布导致图片忽大忽小；② 浮板展开时点击图片区直接落笔误画；③ 自定义色盘入口冗余且选中色不够醒目；④ 标记细节时缺少双指缩放与平移；⑤ 首页「其他相簿」7 项双列出现孤立半行卡片；⑥ 搜索条下方 `_PipelineBanner` 在无操作按钮时底部出现大片留白且扫描/整理状态文案冗余。
- **决策**：
  - **编辑器固定基座 + `Positioned` 悬浮面板 + 防误画门控**：固定顶栏高度（`52.0`）与裁切/标记等高的底部工具基座，将标记参数卡与裁切比例条置于画布 `Stack` 的 `Positioned` 悬浮层，从布局结构上保证画布展示尺寸恒定；浮板展开态首次触摸画布由手势拦截状态（`_MarkupGestureMode.suppressedByPanel` / `_cropSuppressGesture`）消费并仅收起浮板，避免误落笔或误拖裁切框。
  - **10 色 2×5 强选中色板与 `EditorViewportTransform` 双指缩放**：去除彩虹色盘与自定义色弹窗，采用精选 10 色 2 行 × 5 列等距对齐 + 双环高亮描边与自适应对比度勾选图标；以纯数学 `EditorViewportTransform`（1.0x~4.0x + 偏移限幅 + 逆变换映射到 `0..1` 归一化坐标）驱动标记画布双指捏合缩放与平移，确保缩放态绘制与离屏导出像素精确对齐，单指落笔后若第二指立即按下则撤销草稿无缝转入缩放。
  - **首页 1 通栏 + 3×2 对称网格与零冗余状态横幅**：将最高频的「全部照片」提升为通栏横排卡片 `_AllPhotosCard`，其余 6 个系统相簿按 3 行 × 2 列对称排布；重构 `_PipelineBanner` 按 `running` / `paused` / `completed` / `error` 四种状态分治渲染，剔除无按钮时的空 `Wrap` 与多余间距，并精简 `ClassificationPipelineNotifier` 状态文案与隐藏全零指标。
- **状态**：已采纳并由 `image_editor_models_test.dart` 与 `responsive_layout_test.dart`（130/130）守护。

## ADR-022：详情页「更多」悬浮菜单收口与单图「物理移动到」指定相册文件夹

- **背景**：照片详情页顶栏、底栏与详情抽屉存在重复与分散的操作入口（顶栏右上角有「重命名」「详情」，详情抽屉顶部又堆叠 5 个操作按钮），且原「物理整理」只能按规则预设目标目录执行，用户无法在浏览单张照片时直接选择目标相册文件夹。
- **决策**：
  - **底栏高频 5 键 + 右下角「更多」浮层菜单**：顶栏仅保留返回与标题（及识别中状态胶囊）；照片底栏严格按序固定为高频 5 键「分享、编辑、收藏、删除、更多」（视频同步提供「更多」），选中「更多」时按钮呈柔和胶囊高亮并在底部操作栏正上方弹出深浅色自适应高透磨砂卡片，将 `详情 / 改分类 / 重新 AI 分类 / 记入角色词典` 与 `重命名 / 物理移动到 / 定位文件所在位置` 分组收口；`_PhotoMetaSheet` 回归纯信息展示（视频保留「播放视频」），避免重复按钮堆积。
  - **「物理移动到」显式选目录**：新增 `PhysicalOrganizerService.movePhotoToFolder` 与 `sanitizeTargetRelativeFolder`，复用 Kotlin 四步原子事务、`MediaPathGuard` 缓存目录拦截、`DCIM/Camera` 风险提示及 `move_ledger` 撤销账本；候选列表合并系统相册与自定义分类目标目录，并支持「新建文件夹」（纯名称默认创建于 `Pictures/` 下）。
- **状态**：已采纳并由 `physical_move_to_folder_test.dart` 与 `responsive_layout_test.dart`（133/133）守护。

## ADR-023：冷启动 JIT 根治（AOT Release + SQLite 索引/WAL）、编辑器底部锚定形变与多选删除 FLIP 补位

- **背景**：真机实测定位到三项体验瓶颈：① 安装 215MB Debug 包（76.4MB `kernel_blob.bin` + JIT + `-Xcheck:jni` + 全量 `assert`）导致冷启主线程烧满 4 秒 CPU、`Choreographer Skipped 62 frames`、首滑 220ms 拖至 405ms 且 `moveCount` 跌至 4，叠加首帧前同步 `WorkManager` 初始化与数据库冷启全表写事务/N+1 查询；② 图片编辑器切换标记子工具时 `AnimatedSwitcher` 缺 `AnimatedSize` 且居中对齐导致悬浮条先撑大再塌陷、新旧控件叠影；③ `SliverGrid.builder` 原生无重排位移动画，多选删除退场后其余照片 1 帧瞬移补位带来“闪过去”的割裂感。
- **决策**：
  - **AOT Release + 冷启轻量化**：延后 `BackgroundSyncService.initialize()` 至首帧后；SQLite 开启 `WAL + NORMAL`、补齐 5 个复合二级索引、将冷启系统类/孤儿检查改为只读先行探测、将 `getCategorySummaries` 合并为 2 条聚合 SQL；完善 `proguard-rules.pro` 产出全 ABI AOT Release APK（94.5MB）无损覆盖真机。
  - **底边锚定液态形变悬浮条**：`ImageEditorPage._buildFloatingPanel` 统一为 `AnimatedContainer` + `ClipRRect` + `AnimatedSize(alignment: Alignment.bottomCenter)`，内部采用底部对齐非对称淡出/上浮淡入，保证底边稳贴工具栏、顶边丝滑伸缩。
  - **同帧零闪跳 FLIP 二维滑行补位**：`CategoryPhotosPage` 在列表移除同帧预计算留存可见瓦片的二维槽位偏移（涵盖同行左移、跨行折行与前序分组行数变化上移），首帧即带 `Transform.translate` 停在原坐标，随后由 280ms GPU 合成层动画平滑滑入新坑位。
  - **无感自动增量同步**：`AppShell` 在首帧后 600ms、切回前台及前台 `PhotoManager` 变更时自动触发纯本地 `silentSyncNewMedia`（无权限窗、跳过 dHash 聚类、零 AI 扣费、无变动不刷新 UI），将手动扫描定位为全量兜底与去重聚类入口；同步在 `proguard-rules.pro` 完整保留 `com.google.mlkit.**` 与 `com.google.firebase.components.**` 避免 Release R8 误裁 `MlKitInitProvider` 依赖。
- **状态**：已采纳并由 `flutter analyze`、`flutter test`（138/138）及 Release 真机冷启 `321ms / 120Hz` 实测守护。

## ADR-024：11 项 C 端体验全量升级的零新依赖/零 Schema 变更实现与隐私安全边界

- **背景**：完成基础稳定性与性能治理后，面向实际 C 端使用场景仍存在 11 项体验痛点：首次配置百炼 Key 与空规则门槛高、全量 ABI Release 包体 94.6MB 偏大、缺少手机本机目录视图、回收站空间占用不透明、隐私相册缺少本地二次保护、规则/词典换机无备份恢复、角色词典与规则页割裂且看图纠偏无法顺手教 AI、大批量整理缺乏费用预期、去重页缺少新图增量提示、OCR 仅整段复制且搜索命中原因不直观、内嵌视频缺少当前帧存图。
- **决策**：
  - **严格零新第三方依赖与零 Drift Schema 变更**：全部 11 项能力复用既有依赖（`flutter_secure_storage`、`crypto`、`photo_manager`、`drift`）与 Android 原生能力（`BiometricPrompt`/`KeyguardManager`、`MediaMetadataRetriever`、`MediaStore.Images.Media`），所有数据聚合通过只读 SQL 扩展完成，确保覆盖安装零迁移风险。
  - **严守零硬编码分类与 API Key 永不导出红线**：3 套灵感规则包以纯常量模板呈现，仅在用户显式点击「一键导入」时批量入库；`ConfigBackupCodec` 在编解码层彻底隔离 `apiKey`（导出不读取、不写入任何密钥字段，剥离本机绝对路径仅留参考图文件名提示，并以规范键序 SHA-256 `checksum` 防篡改，3 种导入模式始终保留本机 API Key）。
  - **隐私锁多层防线与状态安全**：采用 16 字节加密随机盐 + 4096 轮 SHA-256 常量时间校验存 `flutter_secure_storage`（零明文落盘），连续输错 5 次起持久化递增冷却（30s→60s→120s→300s），内存级会话解锁；同时在入口（`PrivacyLockHelper.guardOpenExcludedAlbum`）与页面层（`PrivacyLockGate`）双重门控，Android 端声明 `USE_BIOMETRIC` 启用原生生物识别并平滑回退 `KeyguardManager` / PIN；`PrivacyLockNotifier` 异步回调写 `state` 前统一检查 `mounted`。
  - **分 ABI 瘦身脚本不污染默认构建配置**：通过独立脚本 `scripts/build_release_split.ps1` 封装 `--split-per-abi` 构建与可选代理注入，保持 `android/app/build.gradle.kts` 默认配置兼容通用打包；实测主流 `arm64-v8a` 包体由 `94.6 MB` 降至 `35.86 MB`（瘦身 62.1%）。
  - **视频截帧免权限落盘与零泄漏**：`InlineVideoPlayerHandler.kt` 在后台单线程通过 `MediaMetadataRetriever` 提帧并经 `MediaStore.Images.Media` 写入 `Pictures/Starfolio/Frames/`（JPEG 92%，Android 10+ 免额外存储权限且自动入库），在 `finally` 块强制释放 `retriever` 与 `Bitmap.recycle()`；回收站清理与大批量 AI 整理均坚持前置二次确认。
- **状态**：已采纳并由 `flutter analyze`（0 issues）、`flutter test --no-pub`（176/176，含 4 视口与多端回归）、分 ABI Release 构建与 `arm64-v8a` 真机覆盖冷启实测守护。

## ADR-025：开发者模式/压缩备份码、隐私锁机主认证与恢复码、以及独立可回滚的模块化重构策略

- **背景**：第 25 轮上线后实测暴露四类进阶改进点：① 普通设置页暴露开发者诊断日志且缺少无破坏测试「首次使用引导」的途径，同时明文 JSON 备份在部分手机剪贴板易遭截断；② 隐私相册本地锁在开启生物识别时先闪现 PIN 面板、部分三键导航栏下贴底且忘记 PIN 后缺乏安全自救路径；③ 详情页 OCR 逐段卡片化后不利于跨段自由划词，规则更新弹窗的「重跑待确认图」心智冗余；④ `settings_page.dart`（3418 行）与 `photo_detail_page.dart`（4474 行）持续膨胀，且跨页面存在 8 处重复的体积/时长/日期格式化实现及部分 `await` 后未守卫 `mounted` 直接访问 `WidgetRef` 的隐患。
- **决策**：
  - **纯内存态首次使用预览与 `SFBK1:` 压缩短码**：开发者模式通过版本号 2s 内连点 5 次解锁；首次使用预览采用 `previewFirstLaunchProvider` 内存投影实现零写盘、零数据删除；配置备份升级 `SFBK1:`（gzip + base64Url）防剪贴板截断并兼容明文 JSON 与本机 `backups/*.json` 列表一键加载，继续严守绝不导出 API Key 红线。
  - **隐私锁无后门自救链路**：原生层通过 `authenticateWithDeviceCredential` 兼容 API 28/29/30+ 机主锁屏认证作为忘记 PIN 的首要重置/关闭凭据，辅以 `Random.secure()` 生成的 `SF-XXXX-XXXX` 一次性恢复码（仅存 16B 随机盐 + 4096 轮 SHA-256 哈希与防暴力冷却，重设即轮换、关闭全清）；生物识别可用时直接触发原生验证不先露出 PIN 卡片。
  - **功能基线与架构重构严格分 Commit 隔离**：将 Phase 1 三分支功能合入与测试断言同步固化为干净功能基线（`5e53717` / `74aece6` / `042ae5d` / `a89be7a`），再将纯重构优化（`AppFormatters` 去重、拆分 `settings/widgets/` 与 `albums/widgets/`、`mounted` 生命周期守卫加固）独立打包为单笔 Commit `7f4e837`，确保如需回滚架构调整可直接 `git revert 7f4e837` 而不回退任何功能修复；`settings_page.dart` re-export `ConfigBackupSheet` 保持外部调用零破坏。
- **状态**：已采纳并由 `flutter analyze --no-pub`（0 issues）、`flutter test --no-pub`（204/204）、分 ABI Release 构建（`arm64-v8a` 35.92 MB）与真机 `2710407a` 冷启 `226ms` 零崩溃实测守护。

## ADR-026：前后台 Token 记账彻底解耦、OCR 装饰字降权与角色 0~4 张独立样图自动拼贴

- **背景**：真机使用中暴露三类问题：① API 控制台累计消耗与 App 显示相差约 100K tokens（前台 `SettingsRepository.save()` 旧内存缓存覆盖后台 Isolate 写入，且 `shouldAbort`/JSON 解析异常跳过 `addTokenUsage`）；② 二创多形态角色（少女/Q版/换装/瞳色浮动）因 Prompt 过于严苛容易漏认；③ 画面中醒目的陌生英文艺术字（如 `"Aurelis"`）通过 `ocr_summary` 触发大模型文本锚定劫持，覆盖视觉特征导致误判。
- **决策**：
  - **记账隔离与响应即记账**：`SettingsRepository.save()` 不再触碰 6 个用量键，所有增量记账统一走 `recordTokenUsageDelta()`（先 `prefs.reload()` 再基于磁盘值累加），且在 HTTP 200 返回后、`shouldAbort` 与 JSON 解析之前第一时间落盘；前台恢复与用量页打开时自动调用 `refreshUsageFromDisk()`。
  - **分层角色容错与装饰字降权**：`CharacterProfile` 增加 `flexibleTraits` 与 0~4 张 `referenceImages`；Prompt 将特征拆为「核心强骨架 + 允许浮动」并在 `isLikelyDecorativeOcr` 命中短拉丁艺术字/`@` 水印时改标低权重 `ocr_decorative_hint`，配合反装饰字劫持指令保护视觉角色判定。
  - **用户独立管理 + 模型拼贴省流**：UI 坚持按单独图片选择/展示 0~4 张角色样图（不强制填满 4 张）；仅在定向复判命中时，通过 `ImageCompressor.composeSingleContactSheet` 在本地将 2~4 张图合成为 1 张图，并与规则参考图合并为单次 `verifyWithReferenceImages` 请求；配置备份严禁泄露本地样图绝对路径。
- **状态**：已采纳并由 `token_accounting_test.dart`、`prompt_builder_test.dart`、`config_backup_codec_test.dart`、`bailian_models_test.dart`（210/210 全绿）守护。

## ADR-027：回收站 30 天静默清理防复活边界、帧同步多选自动滚动与后台功耗/内存瘦身策略

- **背景**：真机量化采集（`2710407a`，对比 `com.miui.gallery` v5.4.3.6）暴露三类体验与资源问题：① 回收站缺少每张图到期倒计时且仅停留在提醒卡片，缺少静默到期清理与二级确认；② 旧版多选边缘自动滚动在 `onLongPressMoveUpdate` 中单次固定步长 `jumpTo` 且遍历全量 `GlobalKey`，静止贴边无法连续滚动且易卡顿；③ Starfolio 后台 `TOTAL PSS` 达 **191.0 MB**（Bitmap 24.8 MB、Graphics 20.1 MB），存在历史遗留无约束 15 分钟 `JOB #45` 及 ML Kit `JobInfoSchedulerService` 息屏偷跑网络/WakeLock，切前台无变更探测直接全库扫图。
- **决策**：
  - **30 天静默清理严守防复活原则**：新增原生 `deleteFilesSilently`（仅 `hasAllFilesAccess() == true` 时物理删除并同步移除 MediaStore 条目）与 `MediaScanService.purgeExpiredTrashSilently`；未授全文件管理权限时仅清理外部已消失的到期 DB 记录，严禁只删 SQLite 行导致下次扫描复活原图，也绝不弹出系统删除授权窗。
  - **帧同步自动滚动与可见项注册表**：抽离 `DragSelectAutoScroller`（单 `Ticker` 按真实 `dt` 与二次缓入曲线驱动，离开热区或抵达边界即 `stop()` 零空转）与 `DragSelectItemRegistry`（仅注册屏幕已挂载卡片，`O(可见数)` 命中与 45ms 触觉节流），统一复用至分类网格、内部选图器与外部选图器。
  - **多层内存与后台功耗收口**：收紧 `imageCache`（400 项 / 56 MB）与缩略图字节 LRU（180 项 / 12 MB）；`OcrService` 支持 `releaseIfIdle()`；`AppShell` 在 `paused`/`hidden`/低内存回调中立即注销 MediaStore 监听、清空图像缓存并释放闲置 OCR 原生堆；切前台与后台 worker 统一先跑 `hasLikelyMediaChanges()` 轻量指纹探测；`BackgroundSyncService` 补充 `requiresBatteryNotLow: true`、`realtime` 周期放宽至 30 分钟并启动时对账取消历史僵尸任务；`AndroidManifest.xml` 禁用 ML Kit 传递依赖附带的 `JobInfoSchedulerService` 与 `AlarmManagerSchedulerBroadcastReceiver`。
- **状态**：已采纳并由 `flutter analyze --no-pub`（0 issues）、`flutter test --no-pub`（219/219）、分 ABI Release 构建与真机复测（后台 PSS `191.0 → 121.1 MB`、Bitmap `24.8 → 2.4 MB`、Graphics `20.1 → 5.3 MB`、僵尸 Job 归零）守护。
