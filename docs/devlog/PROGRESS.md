# 开发进度与交接看板

> 本文档仅记录动态进度、验证基线与待办事项。产品规格见 [../SPEC.md](../SPEC.md)，架构设计见 [../ARCHITECTURE.md](../ARCHITECTURE.md)。

## 当前阶段

- **Milestone 1（核心可用 MVP）**：已完成。
- **Milestone 2 + 双色液态玻璃 UX 重构 + 去重虚拟相册**：已完成。
- **真机反馈精修（稳定性/性能根治 + 专属图标 + 缝隙补齐）**：已完成。
- **百炼模型升级与导航精简（移除「待审」Tab）**：已完成。
- **原生相册体验全面升级（Phase 0–3 + QQ 风格选图器）**：已完成。
- **大相册「整理新图」卡死闪退根治 + 样图上限提升**：已完成。
- **分类与角色识别精度优化 + 模型动态计价 + 脱敏 AI 诊断日志**：**已完成，待真机实测采集日志分析**。

## 本轮完成清单

- [x] 模型动态单价表：`AppDefaults.pricingForModel` 覆盖 5 款预设模型及日期后缀快照，修正 `qwen3.8-flash` 等模型费用估算偏低问题；`SettingsPage` 模型描述同步最新参考单价
- [x] Prompt 置信度校准与角色命名引导：JSON 字段将 `reason` 置于 `confidence` 之前，补充分级打分标尺抑制习惯性输出 `0.95`；新增过滤流水号/UUID 的 `file_name_hint` 线索；结构化两段式视觉锚点提炼（核心不变特征 vs 允许变化与边界）
- [x] 双向参考样图二次复判与 Dry-Run 同步：抽取 `PromptBuilder.planReferenceVerification` 与流水线公共方法 `_classifyAndMaybeVerify`，覆盖防误闯（`strict_ref_hit`）、次选召回（`secondary_ref_recall`）与非高密度文字防漏网找回（`higher_priority_ref_recall` / `uncategorized_ref_recall`）；复判及锚点提炼提升至 768px，`DryRunPage` 同步支持复判并展示标记与模型名
- [x] 隐私安全的开发者 AI 诊断日志：新增 `AiTraceLogger`（`debug_logs/ai_trace.jsonl`，默认关闭，最多滚动 300 条，同 hash 去重 `system_prompt`，强制脱敏密钥与 Base64，隐私拦截绝不记录 OCR 正文），在「设置 → 高级识别偏好」提供开关及查看/复制/清空弹窗
- [x] 基于真机 `ai_trace.jsonl` 实测日志修复 3 个问题：短码 ID 映射（`r1`/`r2`… + UUID/数字/中文名兜底）、平台噪声文件名过滤（`bili_poster-*`/`xhs_*`/`weibo_*` 等）、复判注入首轮初判摘要与反确认偏误护栏

## 最新验证基线

- `flutter analyze`：`No issues found!`（4.2s）
- `flutter test --no-pub`：54/54 全部通过（含新增短码回译、平台文件名过滤及全部 4 视口响应式布局测试）

## 下一步建议

- 真机接入后重新打包安装，在「设置 → 高级识别偏好」开启「开发者 AI 诊断日志」，用 `DryRun` 或实际分类跑一批容易混淆的角色图与日常图，导出 `ai_trace.jsonl` 做针对性 Prompt/规则调优。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
