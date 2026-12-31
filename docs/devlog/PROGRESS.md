# 开发进度与交接看板

> 本文档仅记录动态进度、验证基线与待办事项。产品规格见 [../SPEC.md](../SPEC.md)，架构设计见 [../ARCHITECTURE.md](../ARCHITECTURE.md)。

## 当前阶段

- **Milestone 1（核心可用 MVP）**：已完成。
- **Milestone 2 + 双色液态玻璃 UX 重构 + 去重虚拟相册**：已完成。
- **真机反馈精修（稳定性/性能根治 + 专属图标 + 缝隙补齐）**：已完成。
- **百炼模型升级与导航精简（移除「待审」Tab）**：已完成。
- **原生相册体验全面升级（Phase 0–3 + QQ 风格选图器）**：**已完成并覆盖安装真机**。

## 本轮完成清单

- [x] Phase 0：将 `reference/` 加入 `.gitignore`，隔离外部参考资料
- [x] Drift v2 → v3 平滑升级：`categories` 新增 `pinned` / `cover_media_store_id`；新增 `getAllIndexedPhotos`、`getTopTags`、`searchPhotosAdvanced`（保留仅 3 个系统兜底类红线，「全部照片」仅作虚拟视图 `__all__`）
- [x] Phase 1：`AssetThumbImageProvider` 接入 Flutter `imageCache`（6 并发 LIFO 可视区优先 + LRU 260 条字节缓存）；Kotlin 新增 `sharePhoto` 原生 `Intent.ACTION_SEND`；`PhotoDetailPage` 升级为全屏沉浸式大图浏览器（`PageView` 左右切图、双击/双指缩放自动锁翻页、下拉返回、上滑液态玻璃 AI 详情抽屉、分享/改分类/物理整理/重跑 AI/删除）
- [x] QQ 风格全屏选图器（`GalleryPickerPage`）：`FilterOptionGroup` 显式最新时间置顶、顶部居中「最近照片 ⌄」相册下拉切换（含封面与数量）、右上角编号勾选与全屏大图预览勾选
- [x] Phase 2：首页新增「全部照片」入口与长按置顶相册；`CategoryPhotosPage` 升级按月时间轴分组、右侧快速滚动条（含月份气泡）、排序与快捷筛选胶囊、全选/全选本月、底部悬浮批处理栏（改分类/物理整理/删除）与自定义封面选择
- [x] Phase 3：新增 `SearchQueryParser` 离线解析中文时间词与媒体/方向维度、搜索历史（最多 10 条）与高频标签联想；`DuplicatesPage` 新增底部预计释放空间汇总与全屏清晰度对比页

## 最新验证基线

- `dart run build_runner build`：通过（Drift v3 生成成功）
- `flutter analyze`：`No issues found!`（8.0s）
- `flutter test --no-pub`：42/42 全部通过（含 `search_query_parser_test.dart`、Drift v3 测试、3 Tab/沉浸看图/时间轴 4 视口测试）
- APK 构建：`build/app/outputs/flutter-apk/app-debug.apk` 成功（43.7s），已覆盖安装真机并验证进程存活

## 下一步建议

- 真机接入后安装最新 Debug 包，验证真实相册（3746+ 张）增量扫描流畅度、键盘弹起手感、开关丝滑度、Tab 滑动切换、百炼自动分类及 `MANAGE_EXTERNAL_STORAGE` 物理整理闭环。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
