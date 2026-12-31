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
- **液态玻璃通透度升级 + 重复组排序与统一白边角标**：**已完成代码与测试**。

## 本轮完成清单

- [x] 提升浅色模式液态玻璃通透度与光学层次：`StarfolioGlassTheme.light.glassTint` 调整为 `0x5CFFFFFF`，`LiquidGlassSurface` 默认 `blurSigma` 提升至 `20.0` 并增加镜面渐变填充（无模糊弹窗保持高不透明度回退），底栏/侧边轨未选中文字与图标提升对比度
- [x] 新增统一圆形选择角标组件 `PhotoSelectionBadge`（`borderWidth: 1.8` 白色外描边贴合阴影最外边界；未选中为空心白边圆圈叠加半透明暗底，选中填充底色并居中白图标）
- [x] `DuplicatesPage` 组内「建议保留」照片固定排在最左侧（含对比页同步排序），移除左上角放大按钮（保留长按对比），右上角切换为统一白边角标
- [x] `CategoryPhotosPage` 多选角标切换为 `PhotoSelectionBadge`，统一白边外圈与选中勾标样式
- [x] 角色词典顶部补充复判模型提示小字；搜索下拉移除「高频标签」、改为紧凑无边框微胶囊（选中无勾勾实色底）并加变速弹出/收回动效；`AppShell` 三主视图切换升级变速曲线与无回弹阻尼物理
- [x] `AppDatabase.beforeOpen` 补充幂等自愈 SQL `healOrphanClassifications()` 并为 `getCategorySummaries` / `getPhotosByCategory` 的「待归类」分支补充 `LEFT JOIN` + `c.photo_id IS NULL` 兜底
- [x] 抽离 `CompactGlassPill` 统一相册筛选与搜索下拉胶囊（无边框、无勾勾）；命名模板 4 项去勾勾；「全部照片」移至「其他相簿」下方；`AlbumsPage` 改用 `WidgetsBindingObserver.didChangeMetrics()` 零重建监听键盘实现零延迟同步收回

## 最新验证基线

- `flutter analyze`：`No issues found!`（4.0s）
- `flutter test --no-pub`：74/74 全部通过
- APK 构建：`build/app/outputs/flutter-apk/app-debug.apk` 成功（33.4s），已覆盖安装并冷启真机 `2710407a`

## 下一步建议

- 真机接入后重新打包安装，在「设置 → 高级识别偏好」开启「开发者 AI 诊断日志」，用 `DryRun` 或实际分类跑一批容易混淆的角色图与日常图，导出 `ai_trace.jsonl` 做针对性 Prompt/规则调优。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
