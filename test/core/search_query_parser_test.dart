import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/core/utils/search_query_parser.dart';

void main() {
  final fixedNow = DateTime(2026, 12, 31, 15, 0); // 周四

  test('parses relative Chinese time ranges and leaves keywords intact', () {
    final res = SearchQueryParser.parse('上周 发票', now: fixedNow);
    expect(res.query, '发票');
    expect(res.startTimeMs, isNotNull);
    expect(res.endTimeMs, isNotNull);
    final start = DateTime.fromMillisecondsSinceEpoch(res.startTimeMs!);
    final end = DateTime.fromMillisecondsSinceEpoch(res.endTimeMs!);
    expect(start, DateTime(2026, 12, 21));
    expect(end.year, 2026);
    expect(end.month, 12);
    expect(end.day, 27);
  });

  test('parses explicit year-month and year ranges', () {
    final ym = SearchQueryParser.parse('2026年11月 猫猫', now: fixedNow);
    expect(ym.query, '猫猫');
    expect(
      DateTime.fromMillisecondsSinceEpoch(ym.startTimeMs!),
      DateTime(2026, 11, 1),
    );
    expect(
      DateTime.fromMillisecondsSinceEpoch(ym.endTimeMs!).day,
      30,
    );

    final y = SearchQueryParser.parse('2025年 旅行', now: fixedNow);
    expect(y.query, '旅行');
    expect(
      DateTime.fromMillisecondsSinceEpoch(y.startTimeMs!),
      DateTime(2025, 1, 1),
    );
    expect(
      DateTime.fromMillisecondsSinceEpoch(y.endTimeMs!).month,
      12,
    );
  });

  test('parses media kind, orientation, and OCR flags in mixed query', () {
    final res = SearchQueryParser.parse(
      '本月 截图 竖屏 有文字 车票',
      now: fixedNow,
    );
    expect(res.query, '车票');
    expect(res.mediaKind, 'screenshot');
    expect(res.orientation, 'portrait');
    expect(res.hasOcrOnly, isTrue);
    expect(res.startTimeMs, isNotNull);

    final gif = SearchQueryParser.parse('横图 gif 表情包', now: fixedNow);
    expect(gif.query, '表情包');
    expect(gif.mediaKind, 'gif');
    expect(gif.orientation, 'landscape');
  });
}
