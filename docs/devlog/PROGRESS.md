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
- **第 16 轮：外部选图能力（`ACTION_PICK`/`GET_CONTENT`）、多图批量分享与 SAF `DocumentsProvider` 挂载**：**已完成代码，准备真机验证与装包**。

## 本轮完成清单

- [x] 多图批量分享：`FileOpsHandler.kt` 新增 `shareMediaBatch`（`ACTION_SEND_MULTIPLE` + `ClipData` + `FLAG_GRANT_READ_URI_PERMISSION`），`CategoryPhotosPage` 普通/分类/全部/视频多选栏最左侧新增「分享」按钮
- [x] 机制 A 外部选图入口：新增 `ExternalPickerActivity`（独立任务栈不打乱主相册、无多余桌面图标）与 `ExternalPickerHandler`，直达 `ExternalMediaPickerPage`（虚拟相册 + 系统文件夹 + 离线搜索 + 单多选回传 URI）
- [x] 机制 B SAF 虚拟相册挂载：新增只读 `StarfolioDocumentsProvider`（`content://com.starfolio.album.documents`），暴露「全部照片」「视频」「已启用自定义分类」「待归类」，支持标准 SQLite `LIKE` 搜索、最近文档与缩略图管道，严格隔离 `excluded`/敏感项/回收站

## 最新验证基线

- `flutter analyze --no-pub`：`No issues found!`（3.7s）
- `flutter test --no-pub`：110/110 全部通过（含 `external_picker_and_share_test.dart`、`ExternalMediaPickerPage` 双视口搜图回传及 `CategoryPhotosPage` 多选批量分享回归）

## 下一步建议

- 真机接入后重新打包安装，在「设置 → 高级识别偏好」开启「开发者 AI 诊断日志」，用 `DryRun` 或实际分类跑一批容易混淆的角色图与日常图，导出 `ai_trace.jsonl` 做针对性 Prompt/规则调优。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
