import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/core/utils/naming_formatter.dart';

void main() {
  group('NamingFormatter', () {
    test('prefers dateTaken and keeps original extension', () {
      final name = NamingFormatter.formatFileName(
        template: '{YYYYMMDD}_{分类}_{AI标题}',
        categoryName: '旅行风景',
        suggestedTitle: '海边日落剪影',
        originalFileName: 'IMG_001.JPG',
        dateTaken: DateTime(2026, 8, 15),
        dateModified: DateTime(2026, 12, 30),
      );
      expect(name, '20260815_旅行风景_海边日落剪影.jpg');
    });

    test('sanitizes illegal path characters and control chars', () {
      final name = NamingFormatter.formatFileName(
        template: '{YYYYMMDD}_{分类}_{AI标题}',
        categoryName: '工作/文档:重要',
        suggestedTitle: '项目*计划?\n"终稿"|<v1>',
        originalFileName: 'shot.png',
        dateModified: DateTime(2026, 12, 30),
      );
      expect(name, isNot(contains(RegExp(r'[\\/:*?"<>|\n]'))));
      expect(name.endsWith('.png'), isTrue);
    });

    test('truncates safely by UTF-8 bytes without splitting multibyte chars', () {
      final longTitle = '猫猫🐱' * 30;
      final truncated = NamingFormatter.truncateByUtf8Bytes(longTitle, 31);
      expect(utf8.encode(truncated).length, lessThanOrEqualTo(31));
      // 验证可重新编码为合法 UTF-8（无半个代理对）。
      expect(utf8.decode(utf8.encode(truncated)), truncated);
    });

    test('resolves name conflicts with _01 / _02 suffix', () {
      final existing = {
        '20261230_日常_橘猫.jpg',
        '20261230_日常_橘猫_01.jpg',
      };
      final resolved = NamingFormatter.resolveConflictName(
        '20261230_日常_橘猫.jpg',
        existing,
      );
      expect(resolved, '20261230_日常_橘猫_02.jpg');
    });
  });
}
