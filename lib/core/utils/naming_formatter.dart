import 'dart:convert';

import 'package:path/path.dart' as p;

/// 文件名模板渲染、非法字符清洗、UTF-8 字节安全截断与冲突避让工具。
abstract final class NamingFormatter {
  static final RegExp _illegalChars = RegExp(r'[\\/:*?"<>|\r\n\t\x00-\x1F]');
  static final RegExp _multiUnderscore = RegExp(r'_+');
  static final RegExp _multiSpace = RegExp(r'\s+');

  /// 根据模板生成带扩展名的安全文件名。
  static String formatFileName({
    required String template,
    required String categoryName,
    required String suggestedTitle,
    required String originalFileName,
    DateTime? dateTaken,
    required DateTime dateModified,
    int maxUtf8Bytes = 120,
  }) {
    final ext = _extractSafeExtension(originalFileName);
    final effectiveDate = dateTaken ?? dateModified;
    final yyyy = effectiveDate.year.toString().padLeft(4, '0');
    final mm = effectiveDate.month.toString().padLeft(2, '0');
    final dd = effectiveDate.day.toString().padLeft(2, '0');
    final yyyymmdd = '$yyyy$mm$dd';

    final safeCategory = sanitizeSegment(categoryName, fallback: '未分类');
    final safeTitle = sanitizeSegment(
      suggestedTitle,
      fallback: sanitizeSegment(p.basenameWithoutExtension(originalFileName)),
    );

    final activeTemplate = template.trim().isEmpty
        ? '{YYYYMMDD}_{分类}_{AI标题}'
        : template.trim();

    final rendered = activeTemplate
        .replaceAll('{YYYYMMDD}', yyyymmdd)
        .replaceAll('{YYYY}', yyyy)
        .replaceAll('{MM}', mm)
        .replaceAll('{DD}', dd)
        .replaceAll('{分类}', safeCategory)
        .replaceAll('{AI标题}', safeTitle);

    final cleanedStem = sanitizeSegment(rendered, fallback: yyyymmdd);
    final maxStemBytes = (maxUtf8Bytes - utf8.encode(ext).length).clamp(12, 240);
    final truncatedStem = truncateByUtf8Bytes(cleanedStem, maxStemBytes);
    final finalStem = truncatedStem.isEmpty ? yyyymmdd : truncatedStem;
    return '$finalStem$ext';
  }

  /// 清洗文件名片段中的非法字符、控制字符与多余分隔符。
  static String sanitizeSegment(String input, {String fallback = 'photo'}) {
    var s = input.replaceAll(_illegalChars, '_');
    s = s.replaceAll(_multiSpace, ' ').trim();
    s = s.replaceAll(_multiUnderscore, '_');
    s = s.replaceAll(RegExp(r'^[\s._]+|[\s._]+$'), '');
    if (s.isEmpty) return fallback;
    return s;
  }

  /// 按 Unicode 标量迭代进行 UTF-8 字节上限截断，避免劈断多字节字符或 Emoji 代理对。
  static String truncateByUtf8Bytes(String input, int maxBytes) {
    if (maxBytes <= 0) return '';
    if (utf8.encode(input).length <= maxBytes) return input;
    final buffer = StringBuffer();
    var used = 0;
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      final bytes = utf8.encode(ch).length;
      if (used + bytes > maxBytes) break;
      buffer.write(ch);
      used += bytes;
    }
    return buffer.toString().replaceAll(RegExp(r'[\s._]+$'), '');
  }

  /// 若目标目录已存在同名文件，自动追加 `_01` / `_02` 后缀防止覆盖。
  static String resolveConflictName(
    String desiredFileName,
    Set<String> existingNamesLowerCase,
  ) {
    if (!existingNamesLowerCase.contains(desiredFileName.toLowerCase())) {
      return desiredFileName;
    }
    final ext = _extractSafeExtension(desiredFileName);
    final stem = desiredFileName.substring(0, desiredFileName.length - ext.length);
    for (var index = 1; index <= 999; index++) {
      final suffix = '_${index.toString().padLeft(2, '0')}';
      final candidate = '$stem$suffix$ext';
      if (!existingNamesLowerCase.contains(candidate.toLowerCase())) {
        return candidate;
      }
    }
    return '${stem}_${DateTime.now().millisecondsSinceEpoch}$ext';
  }

  static String _extractSafeExtension(String originalFileName) {
    final rawExt = p.extension(originalFileName).trim().toLowerCase();
    if (rawExt.isEmpty || rawExt.length > 10) return '';
    final cleaned = rawExt.replaceAll(RegExp(r'[^.a-z0-9]'), '');
    if (!cleaned.startsWith('.') || cleaned.length < 2) return '';
    return cleaned;
  }
}
