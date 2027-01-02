<div align="center">

<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="88" height="88" alt="Starfolio Icon" />

# 星匣相册 · Starfolio

**零自建后端的 Android AI 智能相册整理、命名与毫秒搜图客户端**

[![Release](https://img.shields.io/github/v/release/luoyu-0/starfolio?style=flat-square&color=3B5BFF)](https://github.com/luoyu-0/starfolio/releases/tag/v1.0.0)
[![Flutter](https://img.shields.io/badge/Flutter-3.47%2B-02569B?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev)
[![Android](https://img.shields.io/badge/Android-8.0%2B%20(API%2026%2B)-3DDC84?style=flat-square&logo=android&logoColor=white)](https://www.android.com)
[![Tests](https://img.shields.io/badge/Tests-224%20passed-16A34A?style=flat-square)](#本地构建与验证)
[![Architecture](https://img.shields.io/badge/Architecture-Local--First%20·%20Zero%20Backend-6366F1?style=flat-square)](#工作原理与隐私防线)

[界面预览](#界面预览) · [核心特性](#核心特性) · [下载安装](#下载安装v100) · [隐私与权限](#隐私与权限边界) · [本地构建](#本地构建与验证)

</div>

---

## 界面预览

| 首页相册（晴空浅玻璃） | 分类规则（深空暗玻璃） | 用量与模型对比 | 设置与关于我们 |
| :---: | :---: | :---: | :---: |
| <img src="docs/assets/screenshots/01_albums_light.png" width="210" alt="首页相册预览" /> | <img src="docs/assets/screenshots/02_rules_dark.png" width="210" alt="分类规则预览" /> | <img src="docs/assets/screenshots/03_usage_light.png" width="210" alt="用量与模型对比预览" /> | <img src="docs/assets/screenshots/04_settings_light.png" width="210" alt="设置与关于我们预览" /> |

> 以上界面预览均使用纯合成演示数据离线渲染生成，不包含任何真实个人照片或账号信息。

---

## 核心特性

| 模块 | 能力亮点 |
| --- | --- |
| **100% 自定义分类与角色词典** | 零硬编码业务分类；支持拖拽调整优先级、正/负向规则提示、模板规则包按需导入与效果试测（Dry-Run）。常驻角色词典支持「核心强骨架 + 允许浮动」二创多形态容错，以及 `0~4` 张独立样图自动拼贴定向复判。 |
| **离线中文 OCR 与隐私硬拦截** | 集成端侧 ML Kit 中文离线识别模型（无需 GMS）；命中排除目录、身份证/银行卡校验规则或自定义敏感词的照片本地硬拦截，严禁上传云端；装饰性外文与 `@` 水印自动降权避免误判。 |
| **毫秒级检索与精准去重** | SQLite + FTS5 `trigram` 与短词兜底检索，支持时间、文字、截图、GIF、横竖屏组合筛选；结合 `file_hash` 与 64-bit dHash 聚类「重复与相似」相册，截图/高文字信息组优先置顶核对。 |
| **双色液态玻璃与原生相册体验** | 提供「晴空浅玻璃 / 深空暗玻璃 / 跟随系统」，悬浮玻璃胶囊仅在 ≤ 4 处启用实时 `BackdropFilter`，网格卡片零 Blur 满帧滚动；支持帧同步（`Ticker`）多选边缘丝滑滑选、应用内视频播放与截帧存图、GIF 动图播放、图片编辑（裁切旋转 + 6 项标记）、外部选图（`ACTION_PICK` / `GET_CONTENT`）与 SAF 挂载。 |
| **可撤销物理整理与 30 天回收站** | 默认纯虚拟索引零改文件；首次物理移动/重命名才引导权限，全程写 `move_ledger` 账本支持一键撤销。移入回收站含二级确认与 30 天到期倒计时标识，已授全文件管理权限时支持到期静默自动清理。 |
| **低功耗后台与用量透明** | 退后台自动注销监听、清空图像缓存并释放闲置 OCR 原生堆；禁用 ML Kit 后台遥测调度，极速指纹探测杜绝切前台空扫；支持前后台 Token 增量防丢记账、多维可视化图表、百炼官方控制台直达链接与不含 API Key 的 `SFBK1:` 压缩备份短码。 |

---

## 工作原理与隐私防线

```mermaid
flowchart LR
  Scan["本地增量扫描 (MediaStore)"] --> OCR["端侧离线 OCR (ML Kit 中文)"]
  OCR --> Guard{"隐私硬拦截\n(排除目录 / 身份证 / 银行卡 / 敏感词)"}
  Guard -- "命中" --> LocalOnly["本地隔离「隐私与排除」\n严禁上传云端"]
  Guard -- "未命中" --> AI["用户自配 API 直连\n(百炼 / OpenAI 兼容视觉模型)"]
  AI --> DB["本地 SQLite + FTS5 毫秒检索\n(默认纯虚拟分类，零改原文件)"]
  DB -. "可选：用户主动开启" .-> Move["Kotlin 原子移动/重命名\nmove_ledger 一键撤销"]
```

---

## 下载安装（v1.0.0）

前往 [**GitHub Releases · v1.0.0**](https://github.com/luoyu-0/starfolio/releases/tag/v1.0.0) 下载正式签名安装包（签发者 `CN=Starfolio`），可配合 `SHA256SUMS.txt` 校验文件完整性：

| 安装包 | 体积 | 适用设备 |
| --- | :---: | --- |
| `Starfolio-v1.0.0-arm64-v8a.apk` | 36.05 MB | **推荐**：绝大多数现代 64 位 Android 手机/平板 |
| `Starfolio-v1.0.0-armeabi-v7a.apk` | 29.74 MB | 老旧 32 位 ARM Android 设备 |
| `Starfolio-v1.0.0-x86_64.apk` | 38.14 MB | x86_64 模拟器 / 平板 |
| `Starfolio-v1.0.0-universal.apk` | 96.04 MB | 不确定设备架构时的通用全量包 |

### 三步快速上手

1. 安装 APK 并授予相册读取权限（默认不改动任何系统文件）。
2. 在「设置 → AI 服务连接」填入你自己的阿里云百炼 API Key（附 3 步获取指引与报错速查）并测试连接。
3. 在「规则」页创建自定义分类或按需导入灵感规则包，回到首页点击「扫描」→「AI 整理」。

> **从早期 Debug 测试包升级提示**：`v1.0.0` 启用了独立正式签名证书，无法直接覆盖早期 Debug 签名包。请先在旧版「设置 → 整理、命名与角色词典 → 配置备份与恢复」导出 `SFBK1:` 备份码，卸载旧包后安装正式版并导入即可（此后正式版均可直接覆盖无缝升级）。

---

## 隐私与权限边界

| 权限 | 用途 | 安全边界 |
| --- | --- | --- |
| `READ_MEDIA_IMAGES` / `READ_MEDIA_VIDEO` | 扫描与展示本机图片、视频 | 索引、OCR 文本与规则仅存本机 SQLite，零自建后端 |
| `INTERNET` | 直连用户自配的 AI 视觉模型 API | 仅传输压缩后的非敏感缩略图，密钥仅存系统安全加密区，备份严禁导出 |
| `USE_BIOMETRIC` | 「隐私与排除」相册本地锁快捷解锁 | 辅以 16B 随机盐 + 4096 轮 SHA-256 PIN 与一次性恢复码 |
| `MANAGE_EXTERNAL_STORAGE` | 物理移动/重命名原文件与到期静默清理 | **按需引导**：首次使用不申请；默认纯虚拟相册零改文件 |

本应用已显式禁用 ML Kit 传递依赖附带的 `JobInfoSchedulerService` 与 `AlarmManagerSchedulerBroadcastReceiver` 后台遥测调度，消除息屏无意义唤醒与流量消耗。

---

## 本地构建与验证

环境要求：Flutter `3.47+` · Dart `3.13+` · JDK `17` · Android SDK `API 36`（`minSdk 26`）。

```powershell
# 1. 拉取依赖与生成 Drift 代码
flutter pub get
dart run build_runner build

# 2. 静态检查与全量测试
flutter analyze --no-pub
flutter test --no-pub

# 3. 构建分 ABI Release 安装包
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_release_split.ps1

# 4. 可选：构建通用全量 Release 安装包
flutter build apk --release --no-pub
```

**正式签名说明**：在 `android/key.properties`（已被 `.gitignore` 忽略，切勿提交）中配置 `storePassword`、`keyPassword`、`keyAlias` 与 `storeFile` 后，Gradle 将自动启用 Release 签名；未配置时自动回退至 Debug 签名以便开源克隆直接构建。

---

## 文档索引

- **AI 开发协作入口**：[AGENTS.md](AGENTS.md)
- **蓝图与规范**：[SPEC.md](docs/SPEC.md) · [ARCHITECTURE.md](docs/ARCHITECTURE.md) · [PROMPT_AND_PIPELINE.md](docs/PROMPT_AND_PIPELINE.md)
- **动态开发记录**：[PROGRESS.md](docs/devlog/PROGRESS.md) · [DECISIONS.md](docs/devlog/DECISIONS.md) · [CHANGELOG.md](docs/devlog/CHANGELOG.md)

## 反馈与贡献

欢迎在 [Issues](https://github.com/luoyu-0/starfolio/issues) 反馈问题或建议，也欢迎提交 Pull Request。反馈识别误差时，可在「设置 → 关于我们 → 当前版本」连点 5 次进入开发者选项并导出脱敏诊断日志（不含 API Key 与原图）。
