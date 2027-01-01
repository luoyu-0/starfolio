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
- **第 26 轮：开发者模式与首次使用预览、隐私锁安全区/生物识别优先/忘记 PIN 重置与恢复码、规则更新弹窗与整块 OCR 精修及独立可回滚架构重构**：**已完成三路合入、功能基线固化、独立可回滚重构、全量单测、分 ABI Release 构建与真机冷启实测**。

## 本轮完成清单

- [x] 设置页开发者模式、首次使用预览、后台自动化精简与压缩配置备份升级（`5e53717`）：
  - `SettingsPage` 底部版本号（`v1.0.0 (1)`）支持 2s 内连点 5 次解锁开发者模式，收拢「首次使用预览」「开发者 AI 诊断日志」与退出入口；`previewFirstLaunchProvider` 采用纯内存视图投影，零删改 API Key、规则与相册数据，顶部提供一键退出轻条；
  - 移除「后台定时自动扫描」UI 选项与对应死常量，后台自动整理独立于旧 `backgroundScanEnabled` 正常调度并自动取消历史定时扫描任务；自动物理整理移除 `>=85%` 门槛（保留 `DCIM/Camera` 与 `move_ledger` 保护）且三档模式改为单行 `SegmentedButton`；
  - `ConfigBackupCodec` 升级单行压缩短码 `SFBK1:`（gzip + base64Url，向后兼容明文 JSON），`ConfigBackupSheet` 支持剪贴板完整读取与本机 `backups/*.json` 列表一键加载恢复，严守不导出 API Key 红线。
- [x] 隐私相册本地锁安全区、生物识别优先与忘记 PIN 重置/恢复码兜底（`74aece6`）：
  - `PrivacyLockGate`、解锁弹窗与重置面板统一采用 `_computeModalBottomGap` + `SafeArea` 避让系统导航栏与软键盘；开启生物识别且设备可用时直调原生验证，不再提前露出 PIN 卡片，失败/取消平滑降级无死循环；
  - `MainActivity.kt` 新增 `authenticateWithDeviceCredential` 兼容 API 28/29/30+，`PrivacyLockService` 新增机主认证强制重设/关闭（`resetPinWithDeviceAuth` / `disablePinWithDeviceAuth`）与一次性恢复码 `SF-XXXX-XXXX`（`Random.secure()`，16B 盐 + 4096 轮 SHA-256 常量时间比对 + 防暴力冷却，重设轮换、关闭全清）。
- [x] 规则更新弹窗、详情页整块 OCR 与统一「修改文件名」文案（`042ae5d`、`a89be7a`）：
  - `RulesPage` 移除「重跑待确认图」，重构为双色液态玻璃 `RuleRerunPromptDialog`（单层 `LiquidGlassSurface` 符合 Blur 上限）；
  - `PhotoDetailPage` 恢复整块简洁 `SelectableText` OCR 展示（无逐段卡片），并与 `CategoryPhotosPage` 统一磁盘改名文案为「修改文件名」「确认修改」；同步更新 `responsive_layout_test.dart` 中「高级识别偏好（阈值 / 并发）」折叠文案断言。
- [x] 独立可回滚架构重构与生命周期加固（`7f4e837`，可一键 `git revert 7f4e837` 不影响功能基线）：
  - 新增 `lib/core/utils/formatters.dart`（`AppFormatters`）统一 7 处页面中重复的字节体积、存储占用、视频时长与分钟级日期时间格式化，并补齐 `test/core/formatters_test.dart`；
  - 将 `settings_page.dart`（3418 → 1677 行）中 5 个独立重型弹窗抽至 `lib/features/settings/widgets/`（`settings_page.dart` re-export `ConfigBackupSheet` 保持兼容）；将 `photo_detail_page.dart`（4474 → 2744 行）中 `CollapsibleOcrSection`、`PhotoMetaSheet`、`FolderOpenerPickerSheet` 及详情弹窗/按钮组件抽至 `lib/features/albums/widgets/`；
  - 系统排查并加固 `SettingsPage`、`AlbumsPage`、`PhotoDetailPage`、`CategoryPhotosPage`、`RulesPage`、`MoveLedgerPage` 中 `await` 后调用 `ref.read`/`setState`/`context` 的 `mounted` 生命周期守卫，清理废弃常量 `backgroundScanIntervalOptionsMinutes`。

## 最新验证基线

- `flutter analyze --no-pub`：`No issues found!`（5.0s）
- `flutter test --no-pub`：204/204 全部通过（含 4 视口响应式布局、`settings_devmode_test`、`config_backup_codec_test`、`privacy_lock_and_search_hit_test`、`formatters_test`）
- 分 ABI Release 构建（`scripts/build_release_split.ps1`）：
  - `app-arm64-v8a-release.apk`：**35.92 MB**
  - `app-armeabi-v7a-release.apk`：**29.63 MB**
  - `app-x86_64-release.apk`：**38.01 MB**
- 真机实测（`2710407a`，`arm64-v8a`）：`adb install -r` 覆盖安装 `app-arm64-v8a-release.apk` 成功，冷启动 `Status: ok`、`LaunchState: COLD`、`TotalTime: 226ms`，进程持续存活且 `logcat -b crash` 零报错

## 下一步建议

- 真机接入后重新打包安装，在「设置 → 高级识别偏好」开启「开发者 AI 诊断日志」，用 `DryRun` 或实际分类跑一批容易混淆的角色图与日常图，导出 `ai_trace.jsonl` 做针对性 Prompt/规则调优。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
