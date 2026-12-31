import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/core/utils/privacy_guard.dart';

void main() {
  group('PrivacyGuard', () {
    test('detects valid Chinese 18-digit ID card number', () {
      // GB 11643 校验位合法测试样本：11010519491231002X
      final res = PrivacyGuard.inspect('姓名：张三 身份证号 11010519491231002X 签发机关');
      expect(res.isSensitive, isTrue);
      expect(res.reasons, contains('疑似身份证号'));
    });

    test('detects spaced or hyphenated Chinese ID card number from OCR', () {
      final spaced = PrivacyGuard.inspect('公民身份号码 110105 19491231 002X');
      expect(spaced.isSensitive, isTrue);
      expect(spaced.reasons, contains('疑似身份证号'));

      final hyphen = PrivacyGuard.inspect('ID: 110105-19491231-002x');
      expect(hyphen.isSensitive, isTrue);
      expect(hyphen.reasons, contains('疑似身份证号'));
    });

    test('ignores invalid checksum 18-digit number', () {
      final res = PrivacyGuard.inspect('订单编号 110105194912310021 已完成');
      expect(res.isSensitive, isFalse);
    });

    test('detects valid bank card with Luhn checksum and spaces', () {
      // 合法 Luhn 测试卡号：6222 0210 0111 2345 670
      final res = PrivacyGuard.inspect('付款卡号 6222 0210 0111 2345 670 余额');
      expect(res.isSensitive, isTrue);
      expect(res.reasons, contains('疑似银行卡号'));
    });

    test('ignores non-Luhn long digit sequence', () {
      final res = PrivacyGuard.inspect('物流单号 1234567890123456');
      expect(res.isSensitive, isFalse);
    });

    test('detects custom sensitive keywords case-insensitively', () {
      final res = PrivacyGuard.inspect(
        'Internal Secret Contract Draft',
        customKeywords: ['secret', '病历'],
      );
      expect(res.isSensitive, isTrue);
      expect(res.reasons, contains('命中敏感词：secret'));
    });
  });
}
