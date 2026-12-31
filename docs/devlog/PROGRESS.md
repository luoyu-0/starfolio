# 开发进度与交接看板

> 本文档仅记录动态进度、验证基线与待办事项。产品规格见 [../SPEC.md](../SPEC.md)，架构设计见 [../ARCHITECTURE.md](../ARCHITECTURE.md)。

## 当前阶段

- **Milestone 1（核心可用 MVP）**：已完成。
- **Milestone 2 + 双色液态玻璃 UX 重构 + 去重虚拟相册**：已完成。
- **真机反馈精修（稳定性/性能根治 + 专属图标 + 缝隙补齐）**：**已完成并重新出包**（待真机接入后覆盖安装验收）。

## 本轮完成清单

- [x] 专属星匣液态玻璃图标（5 套密度 + Android 8+ Adaptive Icon）与深浅双色启动页背景
- [x] 根治图 4 `_dependents.isEmpty`（消除全部 6 处嵌套 `Scaffold`、独立 `_SensitiveKeywordsSheet` 安全释放 `TextEditingController`、切 Tab 自动 `unfocus`）
- [x] 修复图 3 规则卡片开关闪动（乐观状态 `_optimisticEnabled` + `skipLoadingOnReload/Refresh: true` + `RepaintBoundary`）
- [x] 修复浅色模式状态栏图标隐身（`AnnotatedRegion<SystemUiOverlayStyle>`）与键盘弹出卡顿（`resizeToAvoidBottomInset: false` + 光晕 `RepaintBoundary` + 独立 `KeyboardInsetSpacer`）
- [x] 底部 4 Tab 支持上方内容区 `PageView` 滑动与底部胶囊左右轻划切换（4 页均 `AutomaticKeepAliveClientMixin` 保活）
- [x] 图 1 扫描阶段移除提示横幅仅保留右上角加载动画；扫描落入「待归类」后若已连接 AI 且有启用规则则自动衔接百炼 API 分类
- [x] 支持用户手动移入照片（自定义分类页「+ 添加」+ 分页相册选择器支持 3000+ 大相册）与「待归类」快捷「AI 分类」入口
- [x] 图 2 模型选择升级为统一风格预设下拉框（主力/复判预设 + 自定义输入）
- [x] 补齐 Side Question 全部 4 项缝隙（自定义命名模板输入框、自动物理整理方式 3 选 1、单张照片详情页「物理整理」按钮、后台定时任务可选「自动 AI 分类」开关）

## 最新验证基线

- `flutter analyze`：`No issues found!`（4.5s）
- `flutter test --no-pub`：32/32 全部通过（含滑动切换、扫描态无横幅、乐观开关、模型下拉、手动加图、单张物理整理与 4 视口键盘态校验）
- APK 构建：`build/app/outputs/flutter-apk/app-debug.apk` 成功（44.3s）
- 验收说明：按当前约定跳过 Android Studio 模拟器启动，真机暂未接入 USB，连上后直接 `adb install -r` 覆盖安装即可。

## 下一步建议

- 真机接入后安装最新 Debug 包，验证真实相册（3746+ 张）增量扫描流畅度、键盘弹起手感、开关丝滑度、Tab 滑动切换、百炼自动分类及 `MANAGE_EXTERNAL_STORAGE` 物理整理闭环。
- 后续如转为长期自用，可补充 Release 签名 Keystore 打正式包进一步提升帧率并缩小包体。
