# Prompt 编排、去重策略、隐私防线与命名规范

## 1. OpenAI 兼容接口与两段式样图复判

- **默认 Endpoint**：`https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions`
- **主力模型**：`qwen3.5-flash`（日常单图分类，原生多模态低成本；自动迁移百炼域名下的已下线旧模型）
- **复判模型**：`qwen3-vl-plus`（低置信度样图二次对比复判）
- **模型列表拉取**：支持通过 `GET <baseUrl>/models` 动态拉取当前账号/网关实时可用模型列表（默认筛选多模态相关模型，可切换全部）。
- **容错与成本控制**：百炼 Qwen 系列请求默认传 `enable_thinking: false` 避免混合思考模式耗尽 `max_tokens` 或额外计费；`response_format: {"type": "json_object"}` 与 `enable_thinking` 遇明确对应的 HTTP 400 自动精确剥离重试；429 / 5xx 指数退避（最多 3 次，支持 `CancelToken` 中止）；API Key 仅存 `flutter_secure_storage`。

### 两段式样图策略

1. 规则配置时，可上传 0~9 张参考样图并一键提炼 `visual_anchor_summary` 文本。
2. 日常首轮推理仅传文本规则与待分类缩略图（最大化命中上下文缓存，控制 Token 成本）。
3. 仅当首轮 `0.50 <= confidence < 0.80` 且主/次候选分类配有本地参考样图时，自动触发二次复判：仅附带对应 1~2 个候选类的参考样图（每类最多 4 张）与待分类图，调用 `secondaryModel` 做视觉对比判定。
4. 效果试测（Dry-Run）支持单次选择 1~20 张样图预览分类、标题与拦截效果，并实时回传进度。

## 2. Dynamic Prompt 编排与 JSON 解析

- **System Prompt（固定前缀）**：按 `priority` 升序拼入启用规则的 `id`、`name`、`description`、`negative_hint`、`visual_anchor_summary`，明确多标签冲突取 `priority` 最小者，不匹配返回 `uncategorized`。
- **User Prompt（单图上下文）**：压缩缩略图 + `source_album`、`has_camera_exif`、`aspect_ratio`、`is_gif` + 前 200 Unicode 字符的 OCR 摘要。
- **输出 Schema**：
  ```json
  {
    "category_id": "string",
    "confidence": 0.92,
    "secondary_category_id": "string | null",
    "suggested_name": "4~14字简洁有意义标题，不含日期与扩展名",
    "reason": "一句话说明归类依据",
    "tags": ["关键词1", "关键词2", "关键词3"]
  }
  ```
- **容错解析**：自动剥离 Markdown 围栏；非法 `category_id` 或 `confidence < threshold` 归入 `uncategorized` 并将原推荐保存至 `secondary_category_id` 供照片详情页参考。

## 3. 精准与感知去重算法

- **完全相同（`exact`）**：头 64KB + 尾 64KB + 文件字节数 SHA-256（`file_hash`）一致。
- **极其接近（`similar`）**：使用 `dart:ui` 解码 64px 缩略图下采样为 `9×8` 灰度矩阵计算 64-bit dHash，并通过并查集将汉明距离 `<= 5` 的照片归为一组。
- **用户控制**：重复分组统一呈现在「重复与相似」虚拟相册，默认预选副本（保留分辨率最高或时间最早的一张），删除动作必须经用户主动确认并调用系统相册删除接口，亦可一键忽略该组。

## 4. 隐私防线与安全命名清洗

- **隐私硬拦截**：排除目录跳过 OCR 与上传；本地离线中文 OCR 命中身份证号（GB 11643 校验位）、银行卡号（Luhn 校验）或自定义敏感词时，标为 `sensitive` 并阻断云端上传。
- **智能命名**：默认 `{YYYYMMDD}_{分类}_{AI标题}`，优先取 `date_taken`，缺省取 `date_modified`；清洗非法字符与控制字符，按 `.runes` 安全截断 UTF-8 字节长度（默认 120 bytes），强制保留原扩展名，冲突自动追加 `_01` / `_02`。
- **物理整理安全护栏**：自动物理整理默认要求 `confidence >= 0.85`；`DCIM/Camera` 默认启用「仅虚拟分类」保护并要求首次风险确认。
