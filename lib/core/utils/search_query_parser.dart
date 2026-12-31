import '../../data/models/domain_models.dart';

/// 本地离线自然时间词与多维度检索解析器（零 Token 消耗）。
abstract final class SearchQueryParser {
  static PhotoSearchFilter parse(String raw, {DateTime? now}) {
    final refNow = now ?? DateTime.now();
    var text = raw.trim();
    if (text.isEmpty) return const PhotoSearchFilter();

    int? startMs;
    int? endMs;
    bool hasOcrOnly = false;
    String? orientation;
    String? mediaKind;

    DateTime startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);
    DateTime endOfDay(DateTime d) =>
        DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

    void setRange(DateTime start, DateTime end) {
      startMs = start.millisecondsSinceEpoch;
      endMs = end.millisecondsSinceEpoch;
    }

    // 1. 明确年月：如 2026年12月
    final ymMatch = RegExp(r'(20\d{2})\s*年\s*(1[0-2]|0?[1-9])\s*月').firstMatch(text);
    if (ymMatch != null) {
      final year = int.parse(ymMatch.group(1)!);
      final month = int.parse(ymMatch.group(2)!);
      final start = DateTime(year, month, 1);
      final end = DateTime(year, month + 1, 0, 23, 59, 59, 999);
      setRange(start, end);
      text = text.replaceRange(ymMatch.start, ymMatch.end, ' ');
    } else {
      // 2. 明确年份：如 2026年
      final yMatch = RegExp(r'(20\d{2})\s*年').firstMatch(text);
      if (yMatch != null) {
        final year = int.parse(yMatch.group(1)!);
        setRange(
          DateTime(year, 1, 1),
          DateTime(year, 12, 31, 23, 59, 59, 999),
        );
        text = text.replaceRange(yMatch.start, yMatch.end, ' ');
      }
    }

    // 3. 相对时间词（仅在未匹配明确年月时生效）
    if (startMs == null) {
      final todayStart = startOfDay(refNow);
      final todayEnd = endOfDay(refNow);
      final relativeRules = <(RegExp, void Function())>[
        (
          RegExp(r'最近7天|近7天|这周|本周'),
          () {
            if (text.contains('7天')) {
              setRange(todayStart.subtract(const Duration(days: 6)), todayEnd);
            } else {
              final mondayOffset = refNow.weekday - DateTime.monday;
              setRange(
                todayStart.subtract(Duration(days: mondayOffset)),
                todayEnd,
              );
            }
          }
        ),
        (
          RegExp(r'上周|上星期'),
          () {
            final thisMonday =
                todayStart.subtract(Duration(days: refNow.weekday - 1));
            final lastMonday = thisMonday.subtract(const Duration(days: 7));
            final lastSunday = endOfDay(thisMonday.subtract(const Duration(days: 1)));
            setRange(lastMonday, lastSunday);
          }
        ),
        (
          RegExp(r'今天|今日'),
          () => setRange(todayStart, todayEnd),
        ),
        (
          RegExp(r'昨天|昨日'),
          () {
            final y = todayStart.subtract(const Duration(days: 1));
            setRange(y, endOfDay(y));
          }
        ),
        (
          RegExp(r'这个月|本月'),
          () => setRange(
                DateTime(refNow.year, refNow.month, 1),
                DateTime(refNow.year, refNow.month + 1, 0, 23, 59, 59, 999),
              ),
        ),
        (
          RegExp(r'上个月|上月'),
          () {
            final prevMonthStart = DateTime(refNow.year, refNow.month - 1, 1);
            final prevMonthEnd =
                DateTime(refNow.year, refNow.month, 0, 23, 59, 59, 999);
            setRange(prevMonthStart, prevMonthEnd);
          }
        ),
        (
          RegExp(r'今年'),
          () => setRange(
                DateTime(refNow.year, 1, 1),
                DateTime(refNow.year, 12, 31, 23, 59, 59, 999),
              ),
        ),
        (
          RegExp(r'去年'),
          () => setRange(
                DateTime(refNow.year - 1, 1, 1),
                DateTime(refNow.year - 1, 12, 31, 23, 59, 59, 999),
              ),
        ),
      ];

      for (final (pattern, apply) in relativeRules) {
        if (pattern.hasMatch(text)) {
          apply();
          text = text.replaceAll(pattern, ' ');
          break;
        }
      }
    }

    // 4. 媒体类型 / 方向 / OCR 维度词
    final screenshotPattern = RegExp(r'截图|截屏');
    if (screenshotPattern.hasMatch(text)) {
      mediaKind = 'screenshot';
      text = text.replaceAll(screenshotPattern, ' ');
    }
    final gifPattern = RegExp(r'\bgif\b|动图', caseSensitive: false);
    if (mediaKind == null && gifPattern.hasMatch(text)) {
      mediaKind = 'gif';
      text = text.replaceAll(gifPattern, ' ');
    }
    final portraitPattern = RegExp(r'竖屏|竖图');
    if (portraitPattern.hasMatch(text)) {
      orientation = 'portrait';
      text = text.replaceAll(portraitPattern, ' ');
    }
    final landscapePattern = RegExp(r'横屏|横图');
    if (orientation == null && landscapePattern.hasMatch(text)) {
      orientation = 'landscape';
      text = text.replaceAll(landscapePattern, ' ');
    }
    final ocrPattern = RegExp(r'含文字|有文字');
    if (ocrPattern.hasMatch(text)) {
      hasOcrOnly = true;
      text = text.replaceAll(ocrPattern, ' ');
    }

    final remaining = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return PhotoSearchFilter(
      query: remaining,
      startTimeMs: startMs,
      endTimeMs: endMs,
      hasOcrOnly: hasOcrOnly,
      orientation: orientation,
      mediaKind: mediaKind,
    );
  }
}
