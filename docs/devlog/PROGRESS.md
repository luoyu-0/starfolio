# 开发进度与交接看板

> 本文档仅记录动态进度、验证基线与待办事项。产品规格见 [../SPEC.md](../SPEC.md)，架构设计见 [../ARCHITECTURE.md](../ARCHITECTURE.md)。

## 当前阶段

- **Milestone 1（核心可用 MVP）**：已完成。
- **Milestone 2 + 双色液态玻璃 UX 重构 + 去重虚拟相册**：已完成。
- **真机反馈精修（稳定性/性能根治 + 专属图标 + 缝隙补齐）**：已完成。
- **百炼模型升级与导航精简（移除「待审」Tab）**：已完成。
- **原生相册体验全面升级（Phase 0–3 + QQ 风格选图器）**：已完成。
- **大相册「整理新图」卡死闪退根治 + 样图上限提升**：已完成。
- **分类与角色识别精度优化 + 模型动态计价 + 脱敏 AI 诊断日志**：已完成。
- **可调复判上限（0.90）、常驻角色词典（看图提取）、用量对比图与底部遮挡修复**：已完成。
- **路径三层防护、去重截图置顶、滑选多选、仿原生菜单、液态水滴底栏与设置页分层重组**：已完成。
- **全仓审计 P0/P1 根治 + 7 项真机体验精修（图 1~6 + 键盘视频）**：已完成。
- **第 10 轮真机体验精修（9 项反馈 + `openFolder` 根因修复 + 详情 Tag 重设计）**：已完成代码与测试。
- **液态玻璃通透度升级 + 重复组排序与统一白边角标**：已完成。
- **Drift v4 回收站、虚拟视频相册、GIF 动图播放、文件夹选择器、网格密度升级与液态玻璃新图标**：已完成。
- **首页「扫描/AI整理」解耦、单图即时 AI 重分类、大图双指缩放修复与动漫目录防误拦**：已完成。
- **第 14 轮：UI 精简、非标准目录免误排、角色词典 3 图提取/绑定分类、排他置信度校准与极简新图标**：已完成。
- **第 15 轮：「用量与模型对比」多图型可折叠重构与零依赖应用内视频播放器**：已完成。
- **第 16 轮：外部选图能力（`ACTION_PICK`/`GET_CONTENT`）、多图批量分享与 SAF `DocumentsProvider` 挂载**：已完成。
- **第 17 轮：图片编辑（裁切旋转 + 6 项标记）、收藏功能、1.5s 统一提示、后台扫描解耦三档整理与视频性能优化**：已完成。
- **第 18 轮：编辑器恒定画布与双指缩放重构、首页「全部照片」通栏 3×2 布局及状态横幅 4 情景精简**：已完成。
- **第 19 轮：照片详情页底栏收口（「更多」悬浮磨砂菜单）、精简详情抽屉与「物理移动到」选文件夹**：已完成。
- **第 20 轮：编辑器液态玻璃选项菜单、文件定位真实应用图标与默认切换、非表单页防键盘顶起**：已完成。
- **第 21 轮：多选点图放大与角标热区分离、视频播放旋转校正、深色底栏对比度与精简播放条**：已完成。
- **第 22 轮：顶部搜索框点击热区扩大与用量页精简（移除两项柱状对比卡片）**：已完成。
- **第 23 轮：多选删除零闪白、带撤销 SnackBar 1.5s 准时关闭与全应用灵动微动效升级**：已完成。
- **第 24 轮：冷启动性能优化、AOT Release 正式包（含 ML Kit R8 修复）、无感自动增量同步、编辑器悬浮条形变与多选删除 FLIP 补位**：已完成。
- **第 25 轮：11 项 C 端体验全量优化（上手引导/规则包、分 ABI 瘦身构建、本机来源相册、回收站空间提醒、隐私相册本地锁、配置 JSON 备份恢复、调教入口整合、大批量费用确认、去重新图增量检测、OCR 分段复制/搜索命中高亮、视频截帧存图）**：已完成。
- **第 26 轮：开发者模式与首次使用预览、隐私锁安全区/生物识别优先/忘记 PIN 重置与恢复码、规则更新弹窗与整块 OCR 精修及独立可回滚架构重构**：已完成。
- **第 27 轮：Token 记账防丢修复、角色词典强骨架/允许浮动分层容错、OCR 装饰性外文降权与 0~4 张独立样图自动拼贴定向复判**：已完成。
- **第 27 轮补丁：修复排他置信度校准误杀（53% 踢回「待归类」）并全应用统一文案「置信度」**：已完成。
- **第 27 轮 UI 微调：角色词典卡片标签统一移至第二行**：已完成。
- **第 28 轮：回收站与弹窗精修、丝滑多选自动滚动、30天倒计时/静默清理与后台性能功耗专项优化**：已完成。
- **第 28 轮补丁：去重页底部按钮改为「删除」、设置页各大模块默认折叠与底部「关于我们」栏**：已完成。
- **v1.0.0 (1) 正式版发布**：**已完成正式 Release Keystore 签名配置、全量 224/224 测试、4 份正式签名 APK（分 ABI + 通用全量）与 `SHA256SUMS.txt` 验签归档，打 Tag `v1.0.0` 并发布 GitHub Release**。

## 本轮完成清单

- [x] **统一确认弹窗与移入回收站二级确认**（`starfolio_confirm_dialog.dart`）：
  - 全量覆盖 `category_photos_page.dart`、`photo_detail_page.dart`、`duplicates_page.dart` 所有移入回收站入口，弹窗内统一说明「30 天内可恢复、到期自动清理」；
  - 重复与相似图清理弹窗升级为通栏主行动「移入回收站」+ 次行等宽「取消 / 彻底删除」双层结构；
  - 二级确认落地后移除移入回收站成功时的 SnackBar（保留彻底删除与异常提示）。
- [x] **回收站顶栏精简、30 天倒计时标识与到期静默自动清理**：
  - 移除回收站页重复的存储提醒卡片与「一键清空」按钮；顶栏副标题展示 `存储大小 · N 项`，右侧清空按钮简化为「清空」；
  - `AppFormatters.formatTrashCountdown` 驱动缩略图左上角倒计时徽章（≤3 天红底警示，其余暗底白字；隐私徽章自动下移避让）；
  - 新增 `FileOpsHandler.kt` `deleteFilesSilently` 与 `MediaScanService.purgeExpiredTrashSilently`（仅在已授全文件管理权限时静默物理删原文件+DB；未授权时仅清理外部已消失记录，严禁只删 DB 导致扫描复活，也绝不弹窗）。
- [x] **帧同步丝滑多选自动滚动引擎（全应用推广）**（`drag_select_auto_scroller.dart`）：
  - 使用单 `Ticker` + `dt` 真实帧间隔二次缓入加速曲线 + 仅追踪当前已挂载卡片的 `DragSelectItemRegistry`（O(可见数) 命中测试 + 45ms 触觉节流），彻底消除卡顿与扫隙断选；
  - 已接入 `category_photos_page.dart`、`gallery_picker_dialog.dart`、`external_media_picker_page.dart`（多选模式）。
- [x] **内存、后台占用、耗电与发热专项优化（ADR-027）**：
  - 收紧 `PaintingBinding.instance.imageCache`（400 项 / 56 MB）与 `AssetThumbnail` LRU（180 项 / 12 MB），`wasSynchronouslyLoaded` 免套 `AnimatedOpacity`；
  - `OcrService` 新增 `releaseIfIdle()`；`AppShell` 在 `paused`/`hidden` 与 `didHaveMemoryPressure` 时注销 MediaStore 监听、取消定时器、清图像缓存并释放闲置 OCR 原生堆；
  - `MediaScanService.hasLikelyMediaChanges()` 极速指纹探测避免切前台空扫全库；
  - `BackgroundSyncService` 增加 `requiresBatteryNotLow: true`、`realtime` 周期调至 30 分钟并在启动时对账取消历史无约束 15 分钟僵尸任务；
  - `AndroidManifest.xml` 禁用 ML Kit 传递依赖附带的 `JobInfoSchedulerService` 与 `AlarmManagerSchedulerBroadcastReceiver` 后台遥测调度服务。

## 最新验证基线

- `flutter analyze --no-pub`：`No issues found!`（4.3s）
- `flutter test --no-pub`：224/224 全部通过（含新增设置页默认折叠断言与 4 视口「关于我们」/隐私声明/反馈贡献弹窗测试）
- 分 ABI Release 正式签名构建（`scripts/build_release_split.ps1` + 通用全量构建，证书 `CN=Starfolio`）：
  - `Starfolio-v1.0.0-arm64-v8a.apk`：**36.05 MB**
  - `Starfolio-v1.0.0-armeabi-v7a.apk`：**29.74 MB**
  - `Starfolio-v1.0.0-x86_64.apk`：**38.14 MB**
  - `Starfolio-v1.0.0-universal.apk`：**96.04 MB**
- 全部 4 个 APK 经 `apksigner verify --print-certs` 验签通过，SHA-256 摘要归档至 `SHA256SUMS.txt`（仓库 `dist/` 与签名密钥均通过 `.gitignore` 严格隔离）。
- 真机实测与优化前后量化对比（`2710407a`，`arm64-v8a`）：
  - 冷启动：`Status: ok`、`LaunchState: COLD`、`TotalTime: 353ms`，进程存活（PID `28693`），本应用零崩溃（logcat crash 中 `13:32:23` 为历史微信崩溃记录）；
  - 后台 `TOTAL PSS`：**191.0 MB → 121.1 MB**（**-36.6%**，低于 MIUI 原生相册当前后台 `152.7 MB`）；
  - 后台 `Graphics`：**20.1 MB → 5.3 MB**（**-73.6%**）；`Bitmap (malloced)`：**24.8 MB → 2.4 MB**（**-90.4%**）；
  - `dumpsys jobscheduler`：历史无约束 15 分钟 `JOB #45` 与 ML Kit `JobInfoSchedulerService` 全部归零；
  - 线程数：**72 → 69**（MIUI 原生相册为 147）。

## 下一步建议

- 如持续使用后台「实时」模式，可在真实日常充电/亮息屏循环 24h 后再次抓取 `dumpsys batterystats --charged` 与 `dumpsys procstats --hours 24` 做长周期能耗趋势确认。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步优化性能。
