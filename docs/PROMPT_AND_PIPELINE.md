# Prompt 编排、隐私防线与命名规范

## 1. OpenAI 兼容接口约定

- **接口路径**：`{baseUrl}/chat/completions`（自动兼容末尾是否带 `/`）
- **默认 Base URL**：`https://dashscope.aliyuncs.com/compatible-mode/v1`
- **默认主力模型**：`qwen3-vl-flash`
- **默认复判模型**：`qwen3-vl-plus`（M2 低置信度参考样图二次复判使用）
- **请求控制**：
  - 使用 `response_format: {"type": "json_object"}`；若兼容端点返回 HTTP 400 表明不支持该字段，自动移除该参数降级重试一次。
  - 对 HTTP 429 与 5xx 采用指数退避重试（最多 3 次，等待期间可被 `CancelToken` 立即中断）。
  - API Key 仅存放于 `flutter_secure_storage`（Android Keystore），不写入日志与 `SharedPreferences`。

## 2. Dynamic Prompt 编排

### 2.1 System Prompt（固定前缀，最大化命中上下文缓存）

固定前缀包含角色说明、多标签冲突规则、兜底规则与严格 JSON Schema；其后按 `priority` 升序稳定拼接所有已启用的自定义分类规则：

- `id`（UUID）
- `name`
- `description`
- `negative_hint`（如有）
- `visual_anchor_summary`（如有）

`rule_set_hash` 基于上述启用规则的稳定 JSON 序列化计算 SHA-256。只要规则未改动，System Prompt 前缀完全一致，利于百炼上下文缓存命中。

### 2.2 User Prompt（单图独立请求）

附带压缩缩略图（Base64 JPEG Data URL）与结构化文本上下文：

- `source_album`：来源相册/目录名
- `has_camera_exif`：是否包含拍摄时间/相机属性
- `aspect_ratio`：宽高比（如 `0.75`）
- `is_gif`：是否为动图/GIF
- `ocr_summary`：离线 OCR 提取的 `ocr_text` 前 200 个 Unicode 字符摘要

### 2.3 Structured Outputs JSON 格式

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

### 2.4 容错解析策略

1. 自动剥离可能的 Markdown 代码块围栏（```` ```json ... ``` ````）及前后多余说明文本。
2. 校验 `confidence` 合法范围并 clamp 至 `[0.0, 1.0]`。
3. 若返回 `category_id` 不在当前启用规则集合内，或 `confidence < confidenceThreshold`（默认 `0.65`），则主分类落入 `uncategorized`，同时将模型原推荐保留在 `secondary_category_id` 供审阅队列一键采纳。
4. 建议标题与标签均做长度清洗（Unicode 标量 `.runes` 安全截断），不因异常长文本破坏 UI 或索引。

## 3. 本地预处理与隐私防线

1. **排除目录**：扫描阶段命中用户勾选排除目录的照片直接标为 `excluded`，跳过 OCR 与上传。
2. **离线中文 OCR**：通过 `google_mlkit_text_recognition` 提取 `ocr_text`，单图异常捕获并记录空文本，不阻断批次。
3. **敏感信息拦截（默认开启）**：
   - **身份证号**：18 位中国大陆身份证正则 + GB 11643 加权校验码核验，减少普通长数字误报。
   - **银行卡号**：16~19 位数字（允许空格或连字符）+ Luhn 校验。
   - **自定义敏感词**：大小写不敏感子串匹配。
   - 命中任一规则即标记 `status = 'sensitive'`、`privacy_flag = true`、记录命中原因并写入 `photos_fts`，**严禁上传云端**，进入审阅队列等待人工确认。
4. **缩略图压缩**：普通照片长边压至 `512px`（JPEG Q75）；OCR 文本字数 `>= 60` 的高密度文字截图放宽至 `768px`；坏图捕获异常单独标记并跳过。

## 4. 智能命名模板与安全清洗

- **默认模板**：`{YYYYMMDD}_{分类}_{AI标题}`
- **支持占位符**：`{YYYYMMDD}`、`{YYYY}`、`{MM}`、`{DD}`、`{分类}`、`{AI标题}`
- **日期优先级**：EXIF `date_taken` 优先，缺省回退 `date_modified`。
- **安全清洗**：移除 `/ \ : * ? " < > |`、换行与 ASCII 控制字符；合并多余下划线并裁剪首尾空白与点号；按 UTF-8 字节上限（默认 120 bytes）基于 `.runes` 安全截断，绝不劈断中文字符或 Emoji 代理对；强制保留原文件扩展名。
- **防重名后缀**：同目录冲突时自动追加 `_01`、`_02` 等递增序号。
