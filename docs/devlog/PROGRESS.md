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
- **第 27 轮补丁：修复排他置信度校准误杀（53% 踢回「待归类」）并全应用统一文案「置信度」**：**已完成代码、210 项测试、分 ABI Release 构建与真机冷启实测（`334ms` 零崩溃）**。

## 本轮完成清单

- [x] 根治前后台 Token 记账丢失（ADR-026）：
  - `SettingsRepository.save()` 不再覆写 6 个用量统计键，新增 `recordTokenUsageDelta`（`prefs.reload()` 后增量累加落盘）与 `reloadUsageOnly`；
  - `ClassificationPipelineNotifier._classifyAndMaybeVerify` 与 `background_sync_service.dart` 在拿到 HTTP 200 响应第一时间（`shouldAbort` 与 JSON 解析之前）立即记账；`AppShell` 回前台与 `UsageStatsPage` 打开时自动同步磁盘最新用量。
- [x] 角色词典分层容错与 OCR 装饰性外文降权：
  - `CharacterProfile` 新增 `flexibleTraits` 与 `referenceImages`（0~4 张本地绝对路径）；`ConfigBackupCodec` 导出保留 `flexible_traits` 并严禁泄露本地样图绝对路径，合并覆盖同名角色保留本机样图；
  - `PromptBuilder` 新增 `isLikelyDecorativeOcr`（短纯拉丁词/`@` 水印改标低权重 `ocr_decorative_hint`）并在 System Prompt 写入反装饰字劫持原则与「核心强骨架 + 允许浮动」二创容错规则。
- [x] 修复排他置信度校准误杀（`1.0 - 0.55 * 0.85 = 0.53` 误踢回「待归类」）：主选优先级高于次选时（如「AI形象」胜过「二次元图片」）跳过暴力惩罚并温和封顶 `0.92`；否则对达标且胜过次选的判定设防误杀底线 `max(threshold, 0.68)`；全应用文案「把握度」统一改为「置信度」
- [x] 0~4 张独立角色样图管理与单图拼贴（Contact Sheet）定向复判：
  - `ImageCompressor.composeSingleContactSheet` 支持 1 张原样、2~4 张自动拼贴为 1 张图；`BailianApiClient.verifyWithReferenceImages` 支持规则样图与角色拼贴图合并单次调用；
  - `CharacterGlossarySheet` 按独立缩略图选择和展示 0~4 张样图（不强求填满），新增「允许浮动与多形态」输入框，AI 提取支持 1~4 张并自动回填；删除角色时安全清理无引用样图文件。

## 最新验证基线

- `flutter analyze --no-pub`：`No issues found!`（4.6s）
- `flutter test --no-pub`：210/210 全部通过（含新增 `token_accounting_test.dart`、`prompt_builder_test.dart` 装饰字降权与角色定向复判、`config_backup_codec_test.dart` 角色样图隐私红线与 `bailian_models_test.dart` 4 图提取）
- 分 ABI Release 构建（`scripts/build_release_split.ps1`）：
  - `app-arm64-v8a-release.apk`：**35.99 MB**
  - `app-armeabi-v7a-release.apk`：**29.67 MB**
  - `app-x86_64-release.apk`：**38.01 MB**
- 真机实测（`2710407a`，`arm64-v8a`）：`adb install -r` 覆盖安装成功，冷启动 `Status: ok`、`LaunchState: COLD`、`TotalTime: 303ms`，进程存活（PID `15470`），`logcat -b crash` 零报错

## 下一步建议

- 真机接入后重新打包安装，在「设置 → 高级识别偏好」开启「开发者 AI 诊断日志」，用 `DryRun` 或实际分类跑一批容易混淆的角色图与日常图，导出 `ai_trace.jsonl` 做针对性 Prompt/规则调优。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
