# 开发进度与交接看板

> 本文档仅记录动态进度、验证基线与待办事项。产品规格见 [../SPEC.md](../SPEC.md)，架构设计见 [../ARCHITECTURE.md](../ARCHITECTURE.md)。

## 当前阶段

- **Milestone 1（核心可用 MVP）**：已完成。
- **Milestone 2 + 双色液态玻璃 UX 重构 + 去重虚拟相册**：已完成。
- **真机反馈精修（稳定性/性能根治 + 专属图标 + 缝隙补齐）**：已完成。
- **百炼模型升级与导航精简（移除「待审」Tab）**：已完成。
- **原生相册体验全面升级（Phase 0–3 + QQ 风格选图器）**：已完成。
- **大相册「整理新图」卡死闪退根治 + 样图上限提升**：**已完成并重新出包**。

## 本轮完成清单

- [x] 根治 3,760 张相册「整理新图」主线程卡死：重写 `PerceptualHash`（32-bit SWAR popcount + 鸽巢原理 MIH 多索引分桶，零 `BigInt` 分配），桌面 4,000 张聚类从 **42s** 降至 `<500ms` 并迁入 `Isolate.run` 后台执行
- [x] 优化扫描与 UI 刷新性能：`AppDatabase.getPhotoScanIndex()` 单条 SQL 预加载、`markMissingPhotosNotIn` 精简列、`applyDuplicateAssignments` 批量写、每 30 张让出事件循环、流水线 `_bumpDataRevision` 800ms 节流、`AssetThumbImageProvider` 补齐 `==`/`hashCode`
- [x] 根治并发 OCR OOM：`OcrService` 内置异步串行互斥锁 + >600KB 原图降采样至 1024px 临时文件识别后清理
- [x] 提升试测与参考样图上限：效果试测 `5 → 20` 张（带实时进度），分类规则参考样图 `3 → 9` 张，低置信度二次复判每候选类 `2 → 4` 张

## 最新验证基线

- `flutter analyze`：`No issues found!`（4.9s）
- `flutter test --no-pub`：43/43 全部通过（4,000 张 dHash 聚类从 **42s** 降至 `<500ms` 绿灯通过）
- APK 构建：`build/app/outputs/flutter-apk/app-debug.apk` 成功（36.0s）

## 下一步建议

- 真机接入后安装最新 Debug 包，验证真实相册（3746+ 张）增量扫描流畅度、键盘弹起手感、开关丝滑度、Tab 滑动切换、百炼自动分类及 `MANAGE_EXTERNAL_STORAGE` 物理整理闭环。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
