# 开发进度与交接看板

> 本文档仅记录动态进度、验证基线与待办事项。产品规格见 [../SPEC.md](../SPEC.md)，架构设计见 [../ARCHITECTURE.md](../ARCHITECTURE.md)。

## 当前阶段

- **Milestone 1（核心可用 MVP）**：已完成。
- **Milestone 2 + 双色液态玻璃 UX 重构 + 去重虚拟相册**：已完成。
- **真机反馈精修（稳定性/性能根治 + 专属图标 + 缝隙补齐）**：已完成。
- **百炼模型升级与导航精简（移除「待审」Tab）**：**已完成并覆盖安装真机**。

## 本轮完成清单

- [x] 核查阿里云百炼在线视觉模型，默认主力切换为 `qwen3.5-flash`（对齐 ≤128K 输出单价 ¥2.00/百万 Token），复判保留 `qwen3-vl-plus`，预设升级为在线多模态模型（`qwen3.5-flash` / `qwen3.8-flash` / `qwen3-vl-plus` / `qwen3.7-plus` / `qwen4-max`）
- [x] `SettingsRepository.load()` 在百炼域名下自动迁移已下线旧模型（`qwen3-vl-flash` / `qwen-vl-plus` / `qwen-vl-max` 及 `-latest`），保障覆盖安装免手动重置
- [x] `BailianApiClient` 新增 `GET /models` 动态拉取能力并在模型选择弹窗支持「仅看多模态 / 全部」筛选；百炼 Qwen 请求默认附带 `enable_thinking: false`，并对明确指向 `response_format` / `enable_thinking` 的 HTTP 400 做精确剥离重试，404 错误提示具体模型名
- [x] 全链路移除冗余「待审」模块（`lib/features/inbox/`、底栏/侧边轨入口、`getInboxPhotos`、`LibraryStats.inboxCount`），精简为「相册 / 规则 / 设置」3 项并同步更新首页 `onNavigateTab` 索引（保持 Drift schema v2 不变）
- [x] 新增 `test/core/bailian_models_test.dart`，更新 `test/ui/responsive_layout_test.dart` 与 `test/data/database_fts_test.dart`

## 最新验证基线

- `flutter analyze`：`No issues found!`（4.3s）
- `flutter test --no-pub`：37/37 全部通过（含模型迁移、`/models` 解析、`enable_thinking` 降级、404 提示、3 Tab 4 视口布局及引导卡跳转校验）
- APK 构建：`build/app/outputs/flutter-apk/app-debug.apk` 成功（35.4s）

## 下一步建议

- 真机接入后安装最新 Debug 包，验证真实相册（3746+ 张）增量扫描流畅度、键盘弹起手感、开关丝滑度、Tab 滑动切换、百炼自动分类及 `MANAGE_EXTERNAL_STORAGE` 物理整理闭环。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
