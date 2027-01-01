# Prompt 编排、去重策略、隐私防线与命名规范

## 1. OpenAI 兼容接口与两段式样图复判

- **默认 Endpoint**：`https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions`
- **主力模型**：`qwen3.5-flash`（日常单图分类，原生多模态低成本；自动迁移百炼域名下的已下线旧模型）
- **复判模型**：`qwen3-vl-plus`（样图对比复判与视觉锚点提炼）
- **模型动态计价**：内置百炼参考单价表（`AppDefaults.pricingForModel`，支持日期后缀快照前缀匹配），`qwen3.5-flash`（¥0.2/¥2.0）、`qwen3.8-flash`（¥0.8/¥2.7）、`qwen3-vl-plus`（¥1.0/¥10.0）、`qwen3.7-plus`（¥2.0/¥8.0）、`qwen4-max`（¥10.0/¥30.0）；流水线首轮与复判分别按各自实际模型累加估算费用。
- **模型列表拉取**：支持通过 `GET <baseUrl>/models` 动态拉取当前账号/网关实时可用模型列表（默认筛选多模态相关模型，可切换全部）。
- **容错与成本控制**：百炼 Qwen 系列请求默认传 `enable_thinking: false` 避免混合思考模式耗尽 `max_tokens` 或额外计费；`response_format: {"type": "json_object"}` 与 `enable_thinking` 遇明确对应的 HTTP 400 自动精确剥离重试；429 / 5xx 指数退避（最多 3 次，支持 `CancelToken` 中止）；API Key 仅存 `flutter_secure_storage`。

### 双向两段式样图策略

1. 规则配置时，可上传 0~9 张参考样图，并优先使用 `secondaryModel` 按 768px 清晰度提炼两段式 `visual_anchor_summary`：**核心不变特征**（跨换装/场景/画风稳定的身份特征）与 **允许变化与边界**（服饰/背景可变，画风相似非同一主体须排除）。
2. 日常首轮推理仅传文本规则与待分类缩略图（普通 512px / 高密度文字 768px），最大化命中上下文缓存并控制 Token 成本。
3. **双向自动复判（不再单纯依赖自报置信度）**：
   - **省流复判上限（可调，默认 `0.90`）**：仅作用于首轮已命中参考样图类的防误闯核验（`strict_ref_hit`）；设为 `1.00` 表示强制全核验。
   - **次选召回（`secondary_ref_recall`）**：次候选命中配有参考样图的分类时始终触发复核；
   - **防漏网（`higher_priority_ref_recall` / `uncategorized_ref_recall`）**：非高密度文字图（OCR 紧凑字符数 `< 80`）落入「待归类」或优先级更低的通用大类时，不受大类自报高分截断，自动携带前序最多 2 个参考样图类对比找回。
   - **多宫格参考拼图**：候选参考样图超过 4 张（最多 9 张）时，自动在本地合成 1~2 张 2×2 清晰拼图送检，兼顾多角色/多角度覆盖与 Token 控制。
   - **反确认偏误复判护栏**：复判请求附带首轮初判摘要（分类、置信度、标题、依据），并显式声明目标图大概率不属于参考样图分类；同一分类含多角色时严禁张冠李戴，若首轮已认出其他公域动漫/游戏角色则禁止强行改判。
   - 复判阶段将目标图提升至 768px，调用 `secondaryModel`（建议不弱于主力模型）严查核心身份不变特征。
4. 效果试测（Dry-Run）与正式流水线共用同一套分类与双向复判逻辑，支持单次选择 1~20 张样图预览分类、复判标记、模型名、标题与拦截效果，并实时回传进度。

### 开发者 AI 诊断日志（默认关闭，严格脱敏）

- **开发阶段诊断日志**：在「设置 → 开发者模式（连点版本号 5 次解锁）」中提供默认关闭的「开发者 AI 诊断日志」开关，及查看/复制 JSONL/清空弹窗。
- 仅写入 App 私有目录 `debug_logs/ai_trace.jsonl`，滚动保留最近 300 条；同 `rule_set_hash` 的 `system_prompt` 去重存储。
- 严格脱敏：强制打码 `sk-...` 密钥与 `data:image/...;base64,...`；本地隐私拦截照片仅记录 `hit_reason` 命中类型，严禁传入或落盘 OCR 正文与原图。

## 2. Dynamic Prompt 编排与 JSON 解析

- **System Prompt（固定前缀）**：按 `priority` 升序拼入启用规则的短码 `id`（`r1`, `r2`…，本地自动映射回真实 UUID 并兼容纯数字 `priority`/中文名兜底）、`name`、`description`、`negative_hint`、`visual_anchor_summary` 与 `含参考样图=是` 标记；末尾按需拼入「常驻角色参考词典」，采用 **核心强骨架特征（跨形态不变）+ 允许浮动项（二创/Q版/换装/瞳色冷暖偏移）** 两层容错，并支持每个角色独立管理 0~4 张样图（调用核验时自动本地拼贴为 1 张 Contact Sheet，省流覆盖多形态）；显式声明反装饰字劫持原则（二次元插画中的孤立英文艺术字/画师水印严禁用于否定视觉匹配的词典角色）；明确多标签冲突取 `priority` 最小者，不匹配返回 `uncategorized`。
- **Token 记账防丢机制**：前后台用量统计通过 `SettingsRepository.recordTokenUsageDelta` 与 `reloadUsageOnly` 与普通配置 `save()` 彻底隔离（`save()` 严禁覆写 6 个用量键），所有 API 响应在 `shouldAbort` 与 JSON 解析之前第一时间记账，回前台与打开用量页自动从磁盘同步后台 Isolate 增量。
- **置信度校准与角色命名引导**：JSON Schema 将 `reason` 置于 `confidence` 之前，强制落入通用大类前先做反向排除并输出 `has_rule_overlap` 与 `runner_up_confidence`；解析器侧执行分层排他校准：若主选优先级高于次选（如特化类「AI形象」胜过通用大类「二次元图片」），跳过暴力惩罚仅对 `has_rule_overlap` 温和封顶 `0.92`；否则执行 `min(raw, max(1.0 - 0.55 * runner_up, max(threshold, 0.68)))`（当模型认为主选达标且胜过次选时设防误杀底线）并封顶 `0.78`，避免把按优先级正常胜出的角色误杀回「待归类」。应用内统一使用术语「置信度」（替换原「把握度」）。`suggested_name` 优先识别具体角色名与作品简称或规则/词典指定称呼，命中绑定 `preferredCategoryId` 的词典角色时优先归入指定分类。
- **User Prompt（单图上下文）**：压缩缩略图 + `source_album`、`has_camera_exif`、`aspect_ratio`、`is_gif` + 过滤相机/截图/微信/QQ/B站/小红书/微博等流水号及 UUID 后的有效 `file_name_hint`（若有）+ OCR 摘要（经 `PromptBuilder.isLikelyDecorativeOcr` 判定为低信息量短外文艺术字/画师水印时，改用降权标签 `ocr_decorative_hint` 避免劫持视觉角色识别；其余保持 `ocr_summary`）。
- **输出 Schema**：
  ```json
  {
    "category_id": "r1",
    "reason": "一句话说明归类依据与潜在歧义",
    "confidence": 0.78,
    "has_rule_overlap": false,
    "runner_up_confidence": 0.12,
    "secondary_category_id": null,
    "suggested_name": "4~14字简洁有意义标题，不含日期与扩展名",
    "tags": ["关键词1", "关键词2", "关键词3"]
  }
  ```
- **容错解析**：自动剥离 Markdown 围栏；非法 `category_id` 或 `confidence < threshold` 归入 `uncategorized` 并将原推荐保存至 `secondary_category_id` 供照片详情页参考。

## 3. 精准与感知去重算法

- **完全相同（`exact`）**：头 64KB + 尾 64KB + 文件字节数 SHA-256（`file_hash`）一致。
- **极其接近（`similar`）**：使用 `dart:ui` 解码 64px 缩略图下采样为 `9×8` 灰度矩阵计算 64-bit dHash，并通过并查集将汉明距离 `<= 5` 的照片归为一组。
- **用户控制**：重复分组统一呈现在「重复与相似」虚拟相册，默认将含截图/文字的重复组置顶（附「含截图/文字 · 请核对」标签并展示来源相册），其次按组内最新时间降序排列；照常默认预选副本（保留分辨率最高或时间最早的一张），删除动作必须经用户主动确认并调用系统相册删除接口，亦可一键忽略该组。

## 4. 隐私防线与安全命名清洗

- **两层路径防护（防误动应用/游戏资源）**：`MediaPathGuard` 默认开启「自动排除应用缓存与资源」（`Android/data`、`Android/obb`、隐藏目录 `.xxx`、缓存词与包名形态路径），物理整理强制跳过高危路径；「仅扫描常用用户目录」改为默认关闭（一次性迁移旧默认），非标准用户目录（如 `1.game中转站/美图`）正常扫入「待归类」，无需整理的文件夹由用户在设置或新手引导中按需勾选排除。

- **隐私硬拦截**：排除目录跳过 OCR 与上传；本地离线中文 OCR 命中身份证号（GB 11643 校验位）、银行卡号（Luhn 校验）或自定义敏感词时，标为 `sensitive` 并阻断云端上传。
- **智能命名**：默认 `{YYYYMMDD}_{分类}_{AI标题}`，优先取 `date_taken`，缺省取 `date_modified`；清洗非法字符与控制字符，按 `.runes` 安全截断 UTF-8 字节长度（默认 120 bytes），强制保留原扩展名，冲突自动追加 `_01` / `_02`。
- **物理整理安全护栏**：自动物理整理默认要求 `confidence >= 0.85`；`DCIM/Camera` 默认启用「仅虚拟分类」保护并要求首次风险确认。
