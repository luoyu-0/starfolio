# 开发进度与交接看板

> 本文档仅记录动态进度、验证基线与待办事项。产品规格见 [../SPEC.md](../SPEC.md)，架构设计见 [../ARCHITECTURE.md](../ARCHITECTURE.md)。

## 当前阶段

- **Milestone 1（核心可用 MVP）**：已完成并验收通过。
- **Milestone 2 + 双色液态玻璃 UX 重构 + 去重虚拟相册**：**已完成并双端装包验收通过**。

## 本轮完成清单

- [x] 根目录 `AGENTS.md` 与 `docs/devlog/` 体系初始化
- [x] Android Kotlin `FileOpsHandler`（四步原子物理事务 + `move_ledger` 一键撤销 + 按需全盘权限）
- [x] Drift schema v2 迁移：扫描直入 `uncategorized`（「待归类」）、自动分类从「待归类」取图、内置 `duplicates`（「重复与相似」）兜底相册并同步刷新历史系统类名称
- [x] 零依赖 64-bit dHash 感知哈希去重（完全相同 `fileHash` + 极其接近汉明距离 `<= 5`）与 `DuplicatesPage`
- [x] 参考样图低置信度二次复判（`0.50 <= confidence < 0.80` 走 `secondaryModel`）
- [x] `workmanager` 充电 + Wi-Fi 后台增量扫描
- [x] 双色液态玻璃主题（晴空浅玻璃 / 深空暗玻璃 / 跟随系统）与悬浮玻璃胶囊导航壳
- [x] toC 化体验重构：精简设置页渐进披露、新手 3 步引导、单手审阅浮板、规则页去极客词与进阶折叠
- [x] 静态分析、27 项自动化测试、双色 4 视口模拟器复核与真机/模拟器同步装包

## 最新验证基线（M2 + 双色液态玻璃）

- `flutter analyze`：`No issues found!`
- `flutter test --no-pub`：27/27 全部通过（含 `perceptual_hash_test`、Drift v2 迁移/去重/账本、FTS5 中文检索与 4 视口双色布局校验）
- APK 构建：`build/app/outputs/flutter-apk/app-debug.apk` 成功
- 双端安装与运行：
  - 真机 `2710407a`：覆盖安装并冷启成功，启动日志零异常
  - 模拟器 `End_Pixel_Tablet_API35`（`emulator-5554`）：覆盖安装并冷启成功，双色 4 视口截图 0 P0 / 0 P1

## 已知限制与后续建议

- 物理移动/重命名、`MANAGE_EXTERNAL_STORAGE` 授权与 `workmanager` 定期任务触发需在真实相册素材与系统权限开启状态下做端到端人工抽检。
- 若后续计划分发 Release 包，需补充正式签名 Keystore 并实测 ProGuard 下 ML Kit 中文 OCR 与 `workmanager` 后台入口。
