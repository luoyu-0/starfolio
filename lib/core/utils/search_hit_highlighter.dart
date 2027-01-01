import 'package:flutter/material.dart';

import '../../data/models/domain_models.dart';
import 'search_query_parser.dart';

/// 搜索命中的字段来源。
enum SearchHitSource {
  title,
  tags,
  ocr,
  fileName;

  String get label {
    switch (this) {
      case SearchHitSource.title:
        return '标题';
      case SearchHitSource.tags:
        return '标签';
      case SearchHitSource.ocr:
        return '图内文字';
      case SearchHitSource.fileName:
        return '文件名';
    }
  }

  IconData get icon {
    switch (this) {
      case SearchHitSource.title:
        return Icons.title_rounded;
      case SearchHitSource.tags:
        return Icons.sell_outlined;
      case SearchHitSource.ocr:
        return Icons.document_scanner_outlined;
      case SearchHitSource.fileName:
        return Icons.insert_drive_file_outlined;
    }
  }
}

/// 单张照片在指定搜索词下的命中分析结果。
class SearchHitResult {
  const SearchHitResult({
    this.sources = const [],
    this.matchedKeywords = const [],
    this.primarySource,
    this.snippet = '',
    this.sourceSnippets = const {},
  });

  final List<SearchHitSource> sources;
  final List<String> matchedKeywords;
  final SearchHitSource? primarySource;
  final String snippet;
  final Map<SearchHitSource, String> sourceSnippets;

  bool get hasHit => sources.isNotEmpty;

  String get sourceSummary => sources.map((s) => s.label).join(' · ');
}

/// 离线搜索命中来源分析与 Unicode `.runes` 安全摘要提取工具。
abstract final class SearchHitHighlighter {
  /// 分析 [query] 在 [photo] 上的命中来源（标题 / 标签 / 图内文字 / 文件名）并提取关键摘要片段。
  static SearchHitResult analyze({
    required String query,
    required PhotoWithClassification photo,
    int maxSnippetRunes = 36,
  }) {
    final trimmedQuery = query.trim();
    if (trimmedQuery.isEmpty) return const SearchHitResult();

    // 先剥离时间/方向/媒体维度词，避免「上周」「截图」「含文字」干扰关键词高亮。
    final parsed = SearchQueryParser.parse(trimmedQuery);
    final effectiveQuery = parsed.query.trim();
    if (effectiveQuery.isEmpty) return const SearchHitResult();

    final keywords = _extractKeywords(effectiveQuery);
    if (keywords.isEmpty) return const SearchHitResult();

    final matchedSources = <SearchHitSource>[];
    final matchedKeywords = <String>{};
    final sourceSnippets = <SearchHitSource, String>{};

    // 1. 标题（仅当存在 AI/人工建议标题时归为「标题」，避免与文件名重复误报）
    final suggestedTitle = (photo.suggestedName ?? '').trim();
    if (suggestedTitle.isNotEmpty) {
      final hits = _findMatchedKeywords(suggestedTitle, keywords);
      if (hits.isNotEmpty) {
        matchedSources.add(SearchHitSource.title);
        matchedKeywords.addAll(hits);
        sourceSnippets[SearchHitSource.title] = extractSnippet(
          suggestedTitle,
          hits,
          maxRunes: maxSnippetRunes,
        );
      }
    }

    // 2. 标签
    if (photo.tags.isNotEmpty) {
      final matchedTags = <String>[];
      final tagHits = <String>{};
      for (final tag in photo.tags) {
        final trimmedTag = tag.trim();
        if (trimmedTag.isEmpty) continue;
        final hits = _findMatchedKeywords(trimmedTag, keywords);
        if (hits.isNotEmpty) {
          matchedTags.add('#$trimmedTag');
          tagHits.addAll(hits);
        }
      }
      if (matchedTags.isNotEmpty) {
        matchedSources.add(SearchHitSource.tags);
        matchedKeywords.addAll(tagHits);
        sourceSnippets[SearchHitSource.tags] = extractSnippet(
          matchedTags.join(' '),
          tagHits.toList(growable: false),
          maxRunes: maxSnippetRunes,
        );
      }
    }

    // 3. 图内文字（OCR）
    final ocr = photo.ocrText.trim();
    if (ocr.isNotEmpty) {
      final hits = _findMatchedKeywords(ocr, keywords);
      if (hits.isNotEmpty) {
        matchedSources.add(SearchHitSource.ocr);
        matchedKeywords.addAll(hits);
        sourceSnippets[SearchHitSource.ocr] = extractSnippet(
          ocr,
          hits,
          maxRunes: maxSnippetRunes,
        );
      }
    }

    // 4. 文件名
    final fileName = photo.displayName.trim();
    if (fileName.isNotEmpty) {
      final hits = _findMatchedKeywords(fileName, keywords);
      if (hits.isNotEmpty) {
        matchedSources.add(SearchHitSource.fileName);
        matchedKeywords.addAll(hits);
        sourceSnippets[SearchHitSource.fileName] = extractSnippet(
          fileName,
          hits,
          maxRunes: maxSnippetRunes,
        );
      }
    }

    if (matchedSources.isEmpty) {
      return const SearchHitResult();
    }

    // 摘要优先展示更具信息量的来源：若命中图内文字且未命中标题则展图内文字，否则取首位命中来源。
    final primary = matchedSources.first;
    final primarySnippet = sourceSnippets[primary] ?? '';

    return SearchHitResult(
      sources: List<SearchHitSource>.unmodifiable(matchedSources),
      matchedKeywords: List<String>.unmodifiable(matchedKeywords),
      primarySource: primary,
      snippet: primarySnippet,
      sourceSnippets: Map<SearchHitSource, String>.unmodifiable(sourceSnippets),
    );
  }

  /// Unicode `.runes` 安全截断，确保中文、全角符号与 Emoji 代理对不被劈断。
  static String truncateRunes(
    String text,
    int maxRunes, {
    String ellipsis = '…',
  }) {
    if (maxRunes <= 0) return '';
    final runes = text.runes.toList(growable: false);
    if (runes.length <= maxRunes) return text;
    final ellipsisLen = ellipsis.runes.length;
    if (maxRunes <= ellipsisLen) {
      return String.fromCharCodes(runes.take(maxRunes));
    }
    final keep = maxRunes - ellipsisLen;
    return '${String.fromCharCodes(runes.take(keep))}$ellipsis';
  }

  /// 提取包含命中关键字的简短单行摘要，按 `.runes` 安全计算窗口与省略号。
  static String extractSnippet(
    String text,
    List<String> keywords, {
    int maxRunes = 36,
    int leadingContextRunes = 10,
  }) {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty || maxRunes <= 0) return '';

    final textRunes = normalized.runes.toList(growable: false);
    if (textRunes.length <= maxRunes) return normalized;

    final match = _findFirstMatchRuneRange(textRunes, keywords);
    if (match == null) {
      return truncateRunes(normalized, maxRunes);
    }

    final matchStart = match.start;
    final matchEnd = match.end;
    final matchLen = matchEnd - matchStart;

    // 预留前后省略号额度，保证最终字符数严格不超过 maxRunes。
    final contextBefore = leadingContextRunes.clamp(0, maxRunes ~/ 2);
    var start = (matchStart - contextBefore).clamp(0, textRunes.length);
    var available = maxRunes;
    if (start > 0) available -= 1; // 左侧 '…'

    var end = (start + available).clamp(start, textRunes.length);
    if (end < textRunes.length) {
      end = (end - 1).clamp(start, textRunes.length); // 右侧 '…'
    } else if (start > 0) {
      // 已经贴近尾部时，把剩余配额往前补足上下文。
      final targetLen = maxRunes - 1;
      start = (textRunes.length - targetLen).clamp(0, matchStart);
      end = textRunes.length;
    }

    // 极端长关键词场景下确保至少从关键词起始处展示。
    if (matchLen > 0 && end <= matchStart) {
      start = matchStart;
      final hasLeft = start > 0 ? 1 : 0;
      final hasRight =
          (start + (maxRunes - hasLeft)) < textRunes.length ? 1 : 0;
      final bodyLen = (maxRunes - hasLeft - hasRight).clamp(1, textRunes.length - start);
      end = (start + bodyLen).clamp(start, textRunes.length);
    }

    final buffer = StringBuffer();
    if (start > 0) buffer.write('…');
    buffer.write(String.fromCharCodes(textRunes.sublist(start, end)));
    if (end < textRunes.length) buffer.write('…');
    return buffer.toString();
  }

  /// 生成带关键词高亮样式的 [TextSpan] 列表（基于 `.runes` 安全切片）。
  static List<TextSpan> buildHighlightedSpans({
    required String text,
    required List<String> keywords,
    TextStyle? normalStyle,
    TextStyle? highlightStyle,
  }) {
    if (text.isEmpty || keywords.isEmpty) {
      return <TextSpan>[TextSpan(text: text, style: normalStyle)];
    }
    final textRunes = text.runes.toList(growable: false);
    final lowerChars = textRunes
        .map((r) => String.fromCharCode(r).toLowerCase())
        .toList(growable: false);
    final keywordCharsList = keywords
        .where((k) => k.isNotEmpty)
        .map(
          (k) => k.runes
              .map((r) => String.fromCharCode(r).toLowerCase())
              .toList(growable: false),
        )
        .toList(growable: false)
      ..sort((a, b) => b.length.compareTo(a.length));

    if (keywordCharsList.isEmpty) {
      return <TextSpan>[TextSpan(text: text, style: normalStyle)];
    }

    final spans = <TextSpan>[];
    var cursor = 0;
    var plainStart = 0;

    while (cursor < textRunes.length) {
      var matchedLen = 0;
      for (final kwChars in keywordCharsList) {
        if (kwChars.isEmpty || cursor + kwChars.length > textRunes.length) {
          continue;
        }
        var ok = true;
        for (var j = 0; j < kwChars.length; j++) {
          if (lowerChars[cursor + j] != kwChars[j]) {
            ok = false;
            break;
          }
        }
        if (ok) {
          matchedLen = kwChars.length;
          break;
        }
      }

      if (matchedLen > 0) {
        if (cursor > plainStart) {
          spans.add(
            TextSpan(
              text: String.fromCharCodes(textRunes.sublist(plainStart, cursor)),
              style: normalStyle,
            ),
          );
        }
        spans.add(
          TextSpan(
            text: String.fromCharCodes(
              textRunes.sublist(cursor, cursor + matchedLen),
            ),
            style: highlightStyle,
          ),
        );
        cursor += matchedLen;
        plainStart = cursor;
      } else {
        cursor += 1;
      }
    }

    if (plainStart < textRunes.length) {
      spans.add(
        TextSpan(
          text: String.fromCharCodes(textRunes.sublist(plainStart)),
          style: normalStyle,
        ),
      );
    }
    return spans;
  }

  static List<String> _extractKeywords(String query) {
    final parts = query
        .split(RegExp(r'\s+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);
    final seen = <String>{};
    final result = <String>[];
    for (final part in parts) {
      final lower = part.toLowerCase();
      if (seen.add(lower)) {
        result.add(part);
      }
    }
    return result;
  }

  static List<String> _findMatchedKeywords(String source, List<String> keywords) {
    final lowerSource = source.toLowerCase();
    final matched = <String>[];
    for (final kw in keywords) {
      if (lowerSource.contains(kw.toLowerCase())) {
        matched.add(kw);
      }
    }
    return matched;
  }

  static ({int start, int end})? _findFirstMatchRuneRange(
    List<int> textRunes,
    List<String> keywords,
  ) {
    if (textRunes.isEmpty || keywords.isEmpty) return null;
    final lowerChars = textRunes
        .map((r) => String.fromCharCode(r).toLowerCase())
        .toList(growable: false);

    ({int start, int end})? earliest;
    for (final kw in keywords) {
      final kwChars = kw.runes
          .map((r) => String.fromCharCode(r).toLowerCase())
          .toList(growable: false);
      if (kwChars.isEmpty || kwChars.length > textRunes.length) continue;

      for (var i = 0; i <= textRunes.length - kwChars.length; i++) {
        var ok = true;
        for (var j = 0; j < kwChars.length; j++) {
          if (lowerChars[i + j] != kwChars[j]) {
            ok = false;
            break;
          }
        }
        if (ok) {
          if (earliest == null || i < earliest.start) {
            earliest = (start: i, end: i + kwChars.length);
          }
          break;
        }
      }
    }
    return earliest;
  }
}

/// 轻量无实时 Blur 的搜索命中来源与关键字摘要胶囊组件（可直接挂入搜索结果网格/列表卡片）。
class SearchHitReasonBadge extends StatelessWidget {
  const SearchHitReasonBadge({
    super.key,
    required this.query,
    required this.photo,
    this.compact = false,
    this.maxSnippetRunes = 28,
    this.onDarkBackground = false,
  });

  final String query;
  final PhotoWithClassification photo;
  final bool compact;
  final int maxSnippetRunes;
  final bool onDarkBackground;

  @override
  Widget build(BuildContext context) {
    final result = SearchHitHighlighter.analyze(
      query: query,
      photo: photo,
      maxSnippetRunes: maxSnippetRunes,
    );
    if (!result.hasHit) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primarySource = result.primarySource ?? result.sources.first;

    final bgColor = onDarkBackground
        ? Colors.black.withValues(alpha: 0.56)
        : scheme.primary.withValues(alpha: isDark ? 0.18 : 0.10);
    final borderColor = onDarkBackground
        ? Colors.white.withValues(alpha: 0.22)
        : scheme.primary.withValues(alpha: isDark ? 0.34 : 0.22);
    final labelColor = onDarkBackground
        ? Colors.white.withValues(alpha: 0.94)
        : scheme.primary;
    final snippetNormalStyle = TextStyle(
      fontSize: 10.5,
      height: 1.25,
      color: onDarkBackground
          ? Colors.white.withValues(alpha: 0.82)
          : scheme.onSurfaceVariant,
    );
    final snippetHighlightStyle = snippetNormalStyle.copyWith(
      fontWeight: FontWeight.w700,
      color: onDarkBackground ? const Color(0xFFFFE082) : scheme.primary,
      backgroundColor: onDarkBackground
          ? Colors.amber.withValues(alpha: 0.22)
          : scheme.primary.withValues(alpha: 0.14),
    );

    if (compact) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: borderColor, width: 0.7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(primarySource.icon, size: 11, color: labelColor),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                result.sourceSummary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: labelColor,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(primarySource.icon, size: 12, color: labelColor),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '命中：${result.sourceSummary}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: labelColor,
                  ),
                ),
              ),
            ],
          ),
          if (result.snippet.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(
                children: SearchHitHighlighter.buildHighlightedSpans(
                  text: result.snippet,
                  keywords: result.matchedKeywords,
                  normalStyle: snippetNormalStyle,
                  highlightStyle: snippetHighlightStyle,
                ),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}
