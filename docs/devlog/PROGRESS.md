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
- **第 17 轮：图片编辑（裁切旋转 + 6 项标记）、收藏功能、1.5s 统一提示、后台扫描解耦三档整理与视频性能优化**：**已完成代码与测试，准备构建安装到真机 `2710407a`**。

## 本轮完成清单

- [x] 全局 1.5s 统一 SnackBar：新增 `lib/shared/widgets/app_toast.dart` 与 `AppDefaults.snackBarDuration`，统一迁移全仓 12 个功能文件共 70 处提示
- [x] 后台扫描解耦与三档自动整理：拆分 `starfolio_periodic_incremental_scan`（无充电/Wi-Fi 约束，支持 `15 分钟 / 1 小时 / 6 小时`）与 `starfolio_periodic_auto_classify`（三档 `SegmentedButton`：`关闭` / `充电+Wi-Fi` / `实时`），实时模式支持前台 `PhotoManager` 监听与恢复防抖
- [x] Drift v5 收藏功能全链路：`photos.is_favorite` 幂等迁移、单张/批量收藏接口、首页「我的收藏」卡片、相册「已收藏」筛选与左下角小红心角标、多选栏与大图页收藏切换、外部选图器虚拟收藏相簿
- [x] 视频播放性能优化：`InlineVideoPlayerHandler` 后台单线程准备 + `SurfaceProducer` 零拷贝优先 + 原生 `onCompleted` 回调；`InlineVideoController` 拆分 `positionMsNotifier` 局部刷新与按需轮询；播放态禁用实时 `BackdropFilter`、3s 自动收起控制栏
- [x] 图片编辑功能（零新增依赖）：支持比例锁定裁切（含 1:1 方形）、旋转/镜像，以及画笔/马赛克/橡皮/规则图形/文字/签名 6 项标记（不含贴纸），支持手写签名模板持久化与 Android 10+ `MediaStore` 免权限另存副本

## 最新验证基线

- `flutter analyze --no-pub`：`No issues found!`（4.6s）
- `flutter test --no-pub`：125/125 全部通过（含 `image_editor_models_test.dart`、`background_sync_test.dart`、Drift v5 收藏测试、`AlbumsPage`/`SettingsPage` 三档后台整理及 `ImageEditorPage` 4 视口零溢出测试）

## 下一步建议

- 真机接入后重新打包安装，在「设置 → 高级识别偏好」开启「开发者 AI 诊断日志」，用 `DryRun` 或实际分类跑一批容易混淆的角色图与日常图，导出 `ai_trace.jsonl` 做针对性 Prompt/规则调优。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
