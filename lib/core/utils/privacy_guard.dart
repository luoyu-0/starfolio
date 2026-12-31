class PrivacyCheckResult {
  const PrivacyCheckResult({
    required this.isSensitive,
    this.reasons = const [],
  });

  final bool isSensitive;
  final List<String> reasons;

  String get joinedReason => reasons.join('、');
}

/// 本地隐私拦截守卫：在上传云端视觉模型前对 OCR 文本执行离线正则与校验位检测。
abstract final class PrivacyGuard {
  static final RegExp _idCardRegex = RegExp(
    r'(?<!\d)(?:\d[ \-]?){17}[\dXx](?!\d)',
  );

  static final RegExp _bankCardCandidateRegex = RegExp(
    r'(?<!\d)(?:\d[ \-]?){15,18}\d(?!\d)',
  );

  static const List<int> _idWeights = [
    7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2,
  ];
  static const String _idCheckCodes = '10X98765432';

  static PrivacyCheckResult inspect(
    String text, {
    List<String> customKeywords = const [],
  }) {
    if (text.trim().isEmpty) {
      return const PrivacyCheckResult(isSensitive: false);
    }

    final reasons = <String>{};

    // 1. 中国大陆 18 位身份证号（兼容 OCR 空格/短横线分隔 + GB 11643 加权校验）
    for (final match in _idCardRegex.allMatches(text)) {
      final candidate =
          match.group(0)!.replaceAll(RegExp(r'[\s\-]'), '').toUpperCase();
      if (_isValidChineseIdCard(candidate)) {
        reasons.add('疑似身份证号');
        break;
      }
    }

    // 2. 银行卡号（16~19 位数字 + Luhn 校验）
    for (final match in _bankCardCandidateRegex.allMatches(text)) {
      final digits = match.group(0)!.replaceAll(RegExp(r'[\s\-]'), '');
      if (digits.length >= 16 && digits.length <= 19 && _passesLuhn(digits)) {
        reasons.add('疑似银行卡号');
        break;
      }
    }

    // 3. 用户自定义敏感词（大小写不敏感）
    final lowerText = text.toLowerCase();
    for (final rawKeyword in customKeywords) {
      final keyword = rawKeyword.trim();
      if (keyword.isEmpty) continue;
      if (lowerText.contains(keyword.toLowerCase())) {
        reasons.add('命中敏感词：$keyword');
      }
    }

    return PrivacyCheckResult(
      isSensitive: reasons.isNotEmpty,
      reasons: reasons.toList(growable: false),
    );
  }

  static bool _isValidChineseIdCard(String id) {
    if (id.length != 18) return false;
    final birthYear = int.tryParse(id.substring(6, 10));
    final birthMonth = int.tryParse(id.substring(10, 12));
    final birthDay = int.tryParse(id.substring(12, 14));
    if (birthYear == null || birthMonth == null || birthDay == null) {
      return false;
    }
    if (birthYear < 1900 ||
        birthYear > 2100 ||
        birthMonth < 1 ||
        birthMonth > 12 ||
        birthDay < 1 ||
        birthDay > 31) {
      return false;
    }
    var sum = 0;
    for (var i = 0; i < 17; i++) {
      final digit = int.tryParse(id[i]);
      if (digit == null) return false;
      sum += digit * _idWeights[i];
    }
    final expected = _idCheckCodes[sum % 11];
    return id[17] == expected;
  }

  static bool _passesLuhn(String digits) {
    // 排除全是同一重复数字的误匹配
    if (digits.split('').toSet().length == 1) return false;
    var sum = 0;
    var alternate = false;
    for (var i = digits.length - 1; i >= 0; i--) {
      var n = digits.codeUnitAt(i) - 48;
      if (n < 0 || n > 9) return false;
      if (alternate) {
        n *= 2;
        if (n > 9) n -= 9;
      }
      sum += n;
      alternate = !alternate;
    }
    return sum % 10 == 0;
  }
}
