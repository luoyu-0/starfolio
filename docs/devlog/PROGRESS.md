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
- **可调复判上限（0.90）、常驻角色词典（看图提取）、用量对比图与底部遮挡修复**：**已完成并待真机验证**。

## 本轮完成清单

- [x] 可调省流复判上限：`SettingsPage` 补齐「判定把握度」说明并新增「样图复判上限」滑块（`0.60~1.00`，默认 `0.90`，`1.00` 强制全核验）
- [x] 常驻角色词典 + 看图一键提取：`CharacterProfile` 存 `SharedPreferences` 并注入 `System Prompt`（弱化服饰权重、作品选填/未知），`SettingsPage` 与 `PhotoDetailPage` 双入口打通
- [x] Token 用量与模型对比可视化页：遵循 `diagram-craft` A1 零新依赖规范，新建 `UsageChartBuilder` 与 `UsageStatsPage`（总览构成条、各模型实际消耗对比、5 款预设模型千张成本对比）
- [x] 底部悬浮导航栏遮挡修复：`SettingsPage` 与 `RulesPage` 底部留白叠加 `MediaQuery.paddingOf(context).bottom`（`116.0 + bottomSafe`）

## 最新验证基线

- `flutter analyze`：`No issues found!`（4.3s）
- `flutter test --no-pub`：62/62 全部通过（含新增复判上限、角色词典注入、`UsageChartBuilder`、`UsageStatsPage` 双主题渲染及全部 4 视口响应式布局测试）

## 下一步建议

- 真机接入后重新打包安装，在「设置 → 高级识别偏好」开启「开发者 AI 诊断日志」，用 `DryRun` 或实际分类跑一批容易混淆的角色图与日常图，导出 `ai_trace.jsonl` 做针对性 Prompt/规则调优。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
