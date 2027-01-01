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
- **第 16 轮：外部选图能力（`ACTION_PICK`/`GET_CONTENT`）、多图批量分享与 SAF `DocumentsProvider` 挂载**：已完成。
- **第 17 轮：图片编辑（裁切旋转 + 6 项标记）、收藏功能、1.5s 统一提示、后台扫描解耦三档整理与视频性能优化**：已完成。
- **第 18 轮：编辑器恒定画布与双指缩放重构、首页「全部照片」通栏 3×2 布局及状态横幅 4 情景精简**：已完成。
- **第 19 轮：照片详情页底栏收口（「更多」悬浮磨砂菜单）、精简详情抽屉与「物理移动到」选文件夹**：已完成。
- **第 20 轮：编辑器液态玻璃选项菜单、文件定位真实应用图标与默认切换、非表单页防键盘顶起**：已完成。
- **第 21 轮：多选点图放大与角标热区分离、视频播放旋转校正、深色底栏对比度与精简播放条**：已完成。
- **第 22 轮：顶部搜索框点击热区扩大与用量页精简（移除两项柱状对比卡片）**：已完成。
- **第 23 轮：多选删除零闪白、带撤销 SnackBar 1.5s 准时关闭与全应用灵动微动效升级**：已完成。
- **第 24 轮：冷启动性能优化、AOT Release 正式包（含 ML Kit R8 修复）、无感自动增量同步、编辑器悬浮条形变与多选删除 FLIP 补位**：**已完成代码、测试、真机冷启动 321ms/120Hz 满帧实测与提交**。

## 本轮完成清单

- [x] 根治冷启动及前几十秒交互迟滞（方案 C + ML Kit R8 修复）：
  - `main.dart` 将 `BackgroundSyncService.initialize()` 延后至首帧后异步执行，消除冷启首屏前主线程阻塞；
  - `AppDatabase.beforeOpen` 开启 `WAL + synchronous=NORMAL`、幂等创建 5 个高频复合二级索引、合并 v4/v5 列检查并仅在建库/升级执行、系统类与孤儿自愈改为只读先行探测（无缺项零写盘），并将 `getCategorySummaries()` 的 N+1 循环合并为 2 条单遍聚合 SQL；
  - `android/app/proguard-rules.pro` 全面保留 `com.google.mlkit.**`、`com.google.android.gms.internal.mlkit_**`、`com.google.firebase.components.**`（含 `ComponentRegistrar`）、`com.starfolio.album.**` 与 WorkManager，根治首次 Release 包 `MlKitInitProvider` 依赖被 R8 混淆导致的启动闪退
- [x] 纯本地无感自动增量同步（手动扫描转为兜底）：
  - `MediaScanService` 新增无弹窗 `hasPermissionSilently()` 与 `removedCount` 返回；`ClassificationPipelineNotifier` 新增 `silentSyncNewMedia()`（重入锁 + 8s 冷却 + 跳过 dHash 聚类 + 零 AI 扣费 + 仅在确有增删时刷新 UI）；
  - `AppShell` 在首帧后 600ms、切回前台（`resumed`）及前台运行期间常驻 `PhotoManager` 变更监听自动触发无感同步，体验贴近原生系统相册
- [x] 打磨图片编辑器标记模块悬浮参数条切换动效：`ImageEditorPage._buildFloatingPanel` 合并裁切与标记为同一底边锚定的 `AnimatedContainer` + `ClipRRect` + `AnimatedSize(alignment: Alignment.bottomCenter)` 容器，内部 `AnimatedSwitcher` 改为底部对齐与非对称快速淡出/柔和上浮，消除切换子工具时的高度跳变与居中叠影
- [x] 升级多选删除自动补位为同帧零闪跳 FLIP 二维滑行动画：`CategoryPhotosPage` 在移除项同帧基于当前视口与分组槽位预计算留存瓦片二维位移差，通过 `AnimationController`（280ms）+ GPU `Transform.translate` 平滑滑入新坑位，彻底消除 `SliverGrid` 删除后的瞬移闪跳感

## 最新验证基线

- `flutter analyze`：`No issues found!`（4.9s）
- `flutter test --no-pub`：138/138 全部通过（含 4 视口响应式布局、编辑器与多选删除回归测试）
- APK 构建：`build/app/outputs/flutter-apk/app-release.apk` 成功（94.6MB，AOT + R8 + 图标裁剪 98.9%）
- 真机实测（`2710407a`）：冷启动 `TotalTime` 从 `977ms` 降至 **`321ms`**，`Choreographer` 从 `Skipped 62 frames` 降至 **0 丢帧**，冷启后首次滑屏从 `405ms / moveCount: 4` 提升至连续 4 次稳定 **`220ms / moveCount: 26`**（120Hz 满帧，零崩溃）

## 下一步建议

- 真机接入后重新打包安装，在「设置 → 高级识别偏好」开启「开发者 AI 诊断日志」，用 `DryRun` 或实际分类跑一批容易混淆的角色图与日常图，导出 `ai_trace.jsonl` 做针对性 Prompt/规则调优。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
