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
- **第 10 轮真机体验精修（9 项反馈 + `openFolder` 根因修复 + 详情 Tag 重设计）**：**已完成代码与测试，待真机覆盖装包验证**。

## 本轮完成清单

- [x] 修复真机点击「所在文件夹」无反应：`FileOpsHandler.openFolder` 移除非法 `FLAG_GRANT_READ_URI_PERMISSION`，补充 `resource/folder` 兼容分支与单段目录名自动探查；`AndroidManifest.xml` `<queries>` 补全 `resource/folder`
- [x] 排除相册弹窗拆分交互：左侧点相册名/路径直接调默认文件管理器查看（`MediaScanService.fetchAlbums` 补 `relativePath`），右侧独立复选框勾选排除
- [x] 首页搜索下拉化：快捷维度（「近7天」「含文字」等）与「最近搜索 / 高频标签」收拢至搜索框聚焦下拉卡片，键盘收起自动失焦收拢
- [x] 修复「重复与相似」卡片头部窄屏溢出（`Wrap` + `Expanded` + 紧凑「忽略此组」）；收紧 `CategoryPhotosPage` 右侧滑条热区至滑块本体（日期气泡 `IgnorePointer`）
- [x] `RulesPage` 拖拽 `proxyDecorator` 改用完全透明 `Material` 去除方角白底遮挡；`PhotoDetailPage` 顶部栏去除与底部/抽屉重复的「记入角色词典」「详情」按钮，并将详情抽屉 Tag 重设计为呼应分类色的轻透微胶囊（带柔和 `#` 前缀）
- [x] 全链路移除「单次预算保护上限」；选图器升级支持「文件夹视图 / 虚拟相册视图」双视图统一样式切换与跨视图混选
- [x] `RuleEditorPage` 移除底部重复「保存分类规则」按钮（仅留右上角「保存」）；`openFolder` 新增 MT 管理器 `OpenFileActivity`「定位所在位置」优先直达（透传 `mediaStoreId`/`mimeType`），未安装或失败回退标准目录 Intent
- [x] 修复搜索下拉横滑标签误收键盘（下拉内改用 `Wrap` 平铺、结果态横向条阻断冒泡）；精简搜索框占位符并补齐组合示例提示；自定义命名模板 6 个占位符改为自动换行可点选插入微胶囊

## 最新验证基线

- `flutter analyze`：`No issues found!`（4.1s）
- `flutter test --no-pub`：70/70 全部通过（新增 `DuplicatesPage` 窄屏防溢出、`AlbumsPage` 搜索下拉、`RulesPage` 透明拖拽代理、`SettingsPage` 去预算上限与 `PhotoDetailPage` 顶栏精简校验）
- APK 构建：`build/app/outputs/flutter-apk/app-debug.apk` 成功（31.7s），已覆盖安装并冷启真机 `2710407a`

## 下一步建议

- 真机接入后重新打包安装，在「设置 → 高级识别偏好」开启「开发者 AI 诊断日志」，用 `DryRun` 或实际分类跑一批容易混淆的角色图与日常图，导出 `ai_trace.jsonl` 做针对性 Prompt/规则调优。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
