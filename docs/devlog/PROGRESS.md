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
- **第 25 轮：11 项 C 端体验全量优化（上手引导/规则包、分 ABI 瘦身构建、本机来源相册、回收站空间提醒、隐私相册本地锁、配置 JSON 备份恢复、调教入口整合、大批量费用确认、去重新图增量检测、OCR 分段复制/搜索命中高亮、视频截帧存图）**：**已完成三路合入、跨模块集成接线、全量测试、分 ABI Release 构建与真机覆盖冷启实测**。

## 本轮完成清单

- [x] 上手引导、灵感规则包、调教入口整合、配置 JSON 备份与分 ABI 瘦身脚本（#1/#2/#6/#7-A）：
  - 新增 `api_key_guide_sheet.dart`（3 步获取百炼 Key 指引与 401/402/403/404/429 报错速查），`BailianApiClient` 翻译高频 HTTP/网络报错为中文排查建议；
  - 新增 `rule_template_packs.dart`（3 套可选灵感规则包，仅用户主动点击入库，严守零硬编码预置红线），`RulesPage` 顶部直挂「常驻角色词典」入口；
  - 新增 `config_backup_codec.dart`（`schema_version=1` + 规范键序 SHA-256 校验，100% 禁止读取/导出 API Key 并剥离本机绝对路径，支持合并跳过/合并覆盖/覆盖恢复），`SettingsPage` 接入备份与恢复面板；
  - 新增 `scripts/build_release_split.ps1` 封装 `--split-per-abi` Release 构建与包体汇总，不改默认 Gradle 配置。
- [x] 本机来源相册、回收站空间提醒、大批量费用确认与去重新图增量检测（#3/#4/#8/#9）：
  - `AppDatabase` 新增 `getSourceAlbumSummaries()` 单遍聚合 SQL、`getPhotosBySourceAlbum()`、`getTrashStorageSummary(expireDays: 30)` 及 `countPhotosMissingPerceptualHash()`；
  - 新增 `source_albums_page.dart` 并由首页直达，复用 `CategoryPhotosPage` 时间轴/筛选/多选/看图；回收站非空顶部展示本地空间占用与 30 天过期提示，提供二次确认后的「清理 30 天前」与「一键清空」；
  - `ClassificationPipelineNotifier.startOrResumeClassification({int? maxPhotos})` 支持限量分批，`AlbumsPage` 待归类 > 30 张时弹出预估费用区间确认卡（支持「先整理最新 50 张」）；`DuplicatesPage` 顶部新增缺失 dHash 新图轻条与「快速检测」增量聚类（保留已忽略分组）。
- [x] 隐私相册本地锁、现场纠偏教 AI、OCR 分段复制/搜索命中高亮与视频截帧存图（#5/#7-B/#10/#11）：
  - 新增 `privacy_lock_service.dart`（16B 随机盐 + 4096 轮 SHA-256 常量时间比对存 `flutter_secure_storage`、5 次起递增持久化冷却、内存会话解锁、异步写 `state` 前 `mounted` 守卫）与 `privacy_lock_gate.dart`；`MainActivity.kt` 桥接原生 `BiometricPrompt`/`KeyguardManager` 回退 PIN，`AndroidManifest.xml` 补齐 `USE_BIOMETRIC`；
  - 完成 5 处跨模块集成接线：`AlbumsPage` 进入 `excluded` 前门控 + `_buildSearchResults` 文字流内挂入 `SearchHitReasonBadge`；`CategoryPhotosPage` 对 `excluded` 外包 `PrivacyLockGate` 并增顶栏「隐私锁设置」按钮；`SettingsPage` 隐私区增「隐私相册本地锁」状态入口；
  - `PhotoDetailPage` 改自定义分类/编辑智能标题后提供非阻塞液态玻璃浮条一键加样图/提取角色词典；OCR 区块升级分段 `SelectableText` + 单段复制；`InlineVideoPlayerHandler.kt` 新增后台 `MediaMetadataRetriever` 提帧经 `MediaStore` 存 `Pictures/Starfolio/Frames/`（`finally` 必释资源并回收 `Bitmap`），播放器控制栏新增「截帧存图」。

## 最新验证基线

- `flutter analyze --no-pub`：`No issues found!`（5.3s）
- `flutter test --no-pub`：176/176 全部通过（含 4 视口响应式布局、`config_backup_codec_test`、`album_space_queries_test`、`privacy_lock_and_search_hit_test`）
- 分 ABI Release 构建（`scripts/build_release_split.ps1`）：
  - `app-arm64-v8a-release.apk`：**35.86 MB**（较原全量 ABI 94.6 MB 瘦身 **62.1%**）
  - `app-armeabi-v7a-release.apk`：**29.55 MB**
  - `app-x86_64-release.apk`：**37.95 MB**
- 真机实测（`2710407a`，`arm64-v8a`）：`adb install -r` 覆盖安装 `app-arm64-v8a-release.apk` 成功，冷启动 `Status: ok`、`TotalTime: 568ms`，进程持续存活且 crash 日志零报错

## 下一步建议

- 真机接入后重新打包安装，在「设置 → 高级识别偏好」开启「开发者 AI 诊断日志」，用 `DryRun` 或实际分类跑一批容易混淆的角色图与日常图，导出 `ai_trace.jsonl` 做针对性 Prompt/规则调优。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
