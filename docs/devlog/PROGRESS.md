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
- **全仓审计 P0/P1 根治 + 7 项真机体验精修（图 1~6 + 键盘视频）**：**已完成并待真机验证**。

## 本轮完成清单

- [x] 根治 3 项 P0：`FileOpsHandler` 单线程串行 + 原子占位 + 越界拦截 + `newMediaStoreId` 同步；`requeuePhotoForAi` 修复「重新 AI 分类」；`AndroidManifest` 补齐目录 `<queries>` 并移除 `Uri.fromFile`
- [x] 加固 P1/P2：`PrivacyGuard` 空格身份证 + OCR fail-closed；`SettingsNotifier` 串行队列 + `saveUsageOnly` + `isHydrated` 保护；首轮/复判分开计费 + `extractVisualAnchor` 计费 + `DryRun` 可取消 + `AiTraceLogger` 写锁；`BackgroundSyncService` Binding 初始化；`AssetThumbnail` 24MB 字节预算；`RuleEditorPage` 保留 `pinned`/`cover` + `cacheWidth`；`RulesPage` 哈希补传词典；`AlbumsPage` 搜索 `_searchSeq`
- [x] 修复图 1~6 与键盘视频：底栏恢复原版通透浅蓝/去波纹/恒定 `viewPadding.bottom`/防 `_positions.length == 1` 红屏；多选独立态与去描边；滚动自动弹出日期滑条（`ValueNotifier` 局部刷新）；渐变边界与右下角悬浮圆加号；精简首页「待归类」「重复与相似」重复副标题

## 最新验证基线

- `flutter analyze`：`No issues found!`（4.2s）
- `flutter test --no-pub`：68/68 全部通过（含新增空格/短横线身份证校验、`requeuePhotoForAi` 与 `mediaStoreId` 同步回归、悬浮圆加号与详情抽屉验证及全部 4 视口响应式布局测试）

## 下一步建议

- 真机接入后重新打包安装，在「设置 → 高级识别偏好」开启「开发者 AI 诊断日志」，用 `DryRun` 或实际分类跑一批容易混淆的角色图与日常图，导出 `ai_trace.jsonl` 做针对性 Prompt/规则调优。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
