import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 隐私锁底层键值存储抽象（生产环境使用 [SecurePrivacyLockStorage]，单测可注入内存实现）。
abstract class PrivacyLockStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// 基于 `flutter_secure_storage` 的默认安全存储实现。
class SecurePrivacyLockStorage implements PrivacyLockStorage {
  const SecurePrivacyLockStorage({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } on MissingPluginException {
      // 测试环境未注册原生通道时静默忽略
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } on MissingPluginException {
      // 测试环境未注册原生通道时静默忽略
    }
  }
}

/// 纯内存存储实现，供单元测试隔离验证。
class MemoryPrivacyLockStorage implements PrivacyLockStorage {
  final Map<String, String> _store = <String, String>{};

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async {
    _store[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _store.remove(key);
  }

  Map<String, String> get debugSnapshot => Map<String, String>.unmodifiable(_store);
}

/// 生物识别 / 系统设备凭据验证结果。
enum BiometricAuthStatus {
  authenticated,
  cancelled,
  unavailable,
  failed,
}

class BiometricAuthOutcome {
  const BiometricAuthOutcome({
    required this.status,
    this.message = '',
  });

  final BiometricAuthStatus status;
  final String message;

  bool get isAuthenticated => status == BiometricAuthStatus.authenticated;
  bool get isCancelled => status == BiometricAuthStatus.cancelled;
  bool get isUnavailable => status == BiometricAuthStatus.unavailable;
}

/// 原生生物识别 / 系统解锁凭据桥接抽象。
abstract class BiometricAuthBridge {
  Future<bool> isAvailable();
  Future<BiometricAuthOutcome> authenticate({
    required String title,
    required String subtitle,
    required String negativeButtonText,
  });
  Future<BiometricAuthOutcome> authenticateWithDeviceCredential({
    required String title,
    required String subtitle,
  });
}

/// 通过 `com.starfolio.album/privacy_lock` 通道调用 Android 原生 `BiometricPrompt` / `KeyguardManager`。
class MethodChannelBiometricAuthBridge implements BiometricAuthBridge {
  const MethodChannelBiometricAuthBridge({MethodChannel? channel})
      : _channel = channel ?? _defaultChannel;

  static const MethodChannel _defaultChannel =
      MethodChannel('com.starfolio.album/privacy_lock');

  final MethodChannel _channel;

  @override
  Future<bool> isAvailable() async {
    try {
      final result = await _channel.invokeMethod<bool>('canAuthenticate');
      return result == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<BiometricAuthOutcome> authenticate({
    required String title,
    required String subtitle,
    required String negativeButtonText,
  }) async {
    return _invokeAuthMethod(
      method: 'authenticate',
      args: <String, dynamic>{
        'title': title,
        'subtitle': subtitle,
        'negativeButtonText': negativeButtonText,
      },
      fallbackHint: '请使用 PIN 码解锁',
    );
  }

  @override
  Future<BiometricAuthOutcome> authenticateWithDeviceCredential({
    required String title,
    required String subtitle,
  }) async {
    return _invokeAuthMethod(
      method: 'authenticateWithDeviceCredential',
      args: <String, dynamic>{
        'title': title,
        'subtitle': subtitle,
      },
      fallbackHint: '请改用恢复码重置',
    );
  }

  Future<BiometricAuthOutcome> _invokeAuthMethod({
    required String method,
    required Map<String, dynamic> args,
    required String fallbackHint,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        method,
        args,
      );
      if (raw == null) {
        return BiometricAuthOutcome(
          status: BiometricAuthStatus.unavailable,
          message: '当前设备暂不支持系统安全验证，$fallbackHint',
        );
      }
      if (raw['ok'] == true) {
        return const BiometricAuthOutcome(
          status: BiometricAuthStatus.authenticated,
        );
      }
      if (raw['cancelled'] == true) {
        return const BiometricAuthOutcome(
          status: BiometricAuthStatus.cancelled,
          message: '已取消系统验证',
        );
      }
      if (raw['unavailable'] == true) {
        return BiometricAuthOutcome(
          status: BiometricAuthStatus.unavailable,
          message: (raw['error'] as String?)?.trim().isNotEmpty == true
              ? (raw['error'] as String).trim()
              : '设备未启用生物识别或锁屏密码，$fallbackHint',
        );
      }
      return BiometricAuthOutcome(
        status: BiometricAuthStatus.failed,
        message: (raw['error'] as String?)?.trim().isNotEmpty == true
            ? (raw['error'] as String).trim()
            : '验证未通过，$fallbackHint',
      );
    } on MissingPluginException {
      return BiometricAuthOutcome(
        status: BiometricAuthStatus.unavailable,
        message: '当前平台暂不支持系统安全验证，$fallbackHint',
      );
    } on PlatformException catch (e) {
      return BiometricAuthOutcome(
        status: BiometricAuthStatus.failed,
        message: e.message?.trim().isNotEmpty == true
            ? e.message!.trim()
            : '系统验证失败，$fallbackHint',
      );
    } catch (_) {
      return BiometricAuthOutcome(
        status: BiometricAuthStatus.failed,
        message: '系统验证异常，$fallbackHint',
      );
    }
  }
}

/// PIN 码校验与操作结果状态。
enum PinVerifyStatus {
  success,
  notConfigured,
  invalidFormat,
  wrongPin,
  wrongRecoveryCode,
  lockedOut,
  deviceAuthCancelled,
  deviceAuthUnavailable,
  deviceAuthFailed,
}

class PinVerifyResult {
  const PinVerifyResult({
    required this.status,
    this.remainingCooldown = Duration.zero,
    this.remainingAttemptsBeforeLockout = 0,
    this.message = '',
    this.recoveryCode,
  });

  final PinVerifyStatus status;
  final Duration remainingCooldown;
  final int remainingAttemptsBeforeLockout;
  final String message;

  /// 仅在首次设置 PIN 或重置 PIN 成功时一次性返回新生成的明文恢复码，永不落盘明文。
  final String? recoveryCode;

  bool get isSuccess => status == PinVerifyStatus.success;
  bool get isLockedOut => status == PinVerifyStatus.lockedOut;
}

/// 隐私相册本地锁服务：
/// - 4~6 位数字 PIN，使用 16 字节加密随机盐 + 多轮 SHA-256 哈希落盘至安全存储；
/// - 内存级会话解锁态（应用进程退出或主动上锁后重新要求验证）；
/// - 连续输错 5 次起触发递增冷却（30s -> 60s -> 120s -> 300s），持久化防重启绕过；
/// - 支持可选 Android 原生生物识别/设备凭据快捷解锁，取消或不支持时平滑回退 PIN。
class PrivacyLockService {
  PrivacyLockService({
    PrivacyLockStorage? storage,
    BiometricAuthBridge? biometricBridge,
    DateTime Function()? clock,
  })  : _storage = storage ?? const SecurePrivacyLockStorage(),
        _biometricBridge =
            biometricBridge ?? const MethodChannelBiometricAuthBridge(),
        _clock = clock ?? DateTime.now;

  static const int minPinLength = 4;
  static const int maxPinLength = 6;
  static const int maxAttemptsBeforeCooldown = 5;
  static const int _hashIterations = 4096;

  /// 避开易混淆字符 `0/O/1/I` 的 32 字符集（8 位 = 40 bit 加密随机熵）。
  static const String _recoveryAlphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';

  static const String resetDeviceAuthTitle = '验证机主身份以重置隐私锁';
  static const String resetDeviceAuthSubtitle =
      '验证手机指纹、面容或锁屏密码后即可重置或关闭隐私锁';

  static const String _kPinHash = 'starfolio_privacy_pin_hash_v1';
  static const String _kPinSalt = 'starfolio_privacy_pin_salt_v1';
  static const String _kRecoveryHash = 'starfolio_privacy_recovery_hash_v1';
  static const String _kRecoverySalt = 'starfolio_privacy_recovery_salt_v1';
  static const String _kFailedAttempts = 'starfolio_privacy_failed_attempts_v1';
  static const String _kLockoutUntilMs = 'starfolio_privacy_lockout_until_v1';
  static const String _kBiometricEnabled =
      'starfolio_privacy_biometric_enabled_v1';

  final PrivacyLockStorage _storage;
  final BiometricAuthBridge _biometricBridge;
  final DateTime Function() _clock;

  bool _initialized = false;
  bool _isLockEnabled = false;
  bool _isSessionUnlocked = false;
  bool _biometricAvailable = false;
  bool _biometricEnabled = false;
  bool _hasRecoveryCode = false;
  int _failedAttempts = 0;
  DateTime? _lockoutUntil;

  bool get isInitialized => _initialized;
  bool get isLockEnabled => _isLockEnabled;
  bool get isSessionUnlocked => _isSessionUnlocked;
  bool get biometricAvailable => _biometricAvailable;
  bool get canUseBiometrics => _biometricAvailable;
  bool get biometricEnabled => _biometricEnabled;
  bool get hasRecoveryCode => _hasRecoveryCode;
  int get failedAttempts => _failedAttempts;
  DateTime? get lockoutUntil => _lockoutUntil;

  /// 当前是否仍处于防暴力试错冷却期。
  Duration get remainingCooldown {
    final until = _lockoutUntil;
    if (until == null) return Duration.zero;
    final diff = until.difference(_clock());
    if (diff <= Duration.zero) return Duration.zero;
    return diff;
  }

  bool get isInCooldown => remainingCooldown > Duration.zero;

  /// 校验 PIN 格式是否为 4~6 位纯数字。
  static bool isValidPinFormat(String pin) {
    if (pin.length < minPinLength || pin.length > maxPinLength) return false;
    for (var i = 0; i < pin.length; i++) {
      final code = pin.codeUnitAt(i);
      if (code < 0x30 || code > 0x39) return false;
    }
    return true;
  }

  /// 生成 16 字节加密安全随机盐值（Base64Url 编码）。
  static String generateSalt() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes);
  }

  /// 使用多轮加盐 SHA-256 计算 PIN 摘要，避免明文或弱哈希暴露。
  static String hashPin(String pin, String salt) {
    final saltBytes = utf8.encode('starfolio_privacy_lock_v1:$salt:');
    final pinBytes = utf8.encode(pin);
    var digest = sha256.convert(<int>[...saltBytes, ...pinBytes]).bytes;
    for (var i = 1; i < _hashIterations; i++) {
      digest = sha256.convert(<int>[...digest, ...saltBytes]).bytes;
    }
    return base64UrlEncode(digest);
  }

  /// 常量时间比对摘要，防止计时侧信道。
  static bool verifyPinHash({
    required String pin,
    required String salt,
    required String expectedHash,
  }) {
    if (salt.isEmpty || expectedHash.isEmpty) return false;
    final actual = hashPin(pin, salt);
    return _constantTimeEquals(actual, expectedHash);
  }

  /// 生成一次性高熵恢复码（格式 `SF-XXXX-XXXX`，避开易混淆字符 `0/O/1/I`）。
  static String generateRecoveryCode() {
    final rng = Random.secure();
    final chars = List<String>.generate(
      8,
      (_) => _recoveryAlphabet[rng.nextInt(_recoveryAlphabet.length)],
    );
    return 'SF-${chars.sublist(0, 4).join()}-${chars.sublist(4, 8).join()}';
  }

  /// 规范化恢复码输入（忽略大小写、空格与横杠差异）。
  static String normalizeRecoveryCode(String raw) {
    final cleaned = raw
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[\s\-—–_]+'), '');
    if (cleaned.length == 10 && cleaned.startsWith('SF')) {
      return 'SF-${cleaned.substring(2, 6)}-${cleaned.substring(6, 10)}';
    }
    return cleaned;
  }

  /// 校验恢复码格式是否为 `SF-XXXX-XXXX`（且不含易混淆字符 `0/O/1/I`）。
  static bool isValidRecoveryCodeFormat(String code) {
    final normalized = normalizeRecoveryCode(code);
    if (normalized.length != 12) return false;
    if (!normalized.startsWith('SF-') || normalized[7] != '-') return false;
    for (final idx in const [3, 4, 5, 6, 8, 9, 10, 11]) {
      if (!_recoveryAlphabet.contains(normalized[idx])) return false;
    }
    return true;
  }

  /// 使用 16 字节随机盐 + 4096 轮 SHA-256 计算恢复码摘要。
  static String hashRecoveryCode(String recoveryCode, String salt) {
    final normalized = normalizeRecoveryCode(recoveryCode);
    final saltBytes = utf8.encode('starfolio_privacy_recovery_v1:$salt:');
    final codeBytes = utf8.encode(normalized);
    var digest = sha256.convert(<int>[...saltBytes, ...codeBytes]).bytes;
    for (var i = 1; i < _hashIterations; i++) {
      digest = sha256.convert(<int>[...digest, ...saltBytes]).bytes;
    }
    return base64UrlEncode(digest);
  }

  /// 常量时间校验恢复码哈希，防止计时侧信道。
  static bool verifyRecoveryCodeHash({
    required String recoveryCode,
    required String salt,
    required String expectedHash,
  }) {
    if (salt.isEmpty || expectedHash.isEmpty) return false;
    final actual = hashRecoveryCode(recoveryCode, salt);
    return _constantTimeEquals(actual, expectedHash);
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// 根据累计失败次数计算防暴力试错冷却时长。
  static Duration cooldownDurationForFailures(int attempts) {
    if (attempts < maxAttemptsBeforeCooldown) return Duration.zero;
    switch (attempts) {
      case 5:
        return const Duration(seconds: 30);
      case 6:
        return const Duration(seconds: 60);
      case 7:
        return const Duration(seconds: 120);
      default:
        return const Duration(seconds: 300);
    }
  }

  /// 读取持久化状态与设备生物识别可用性（幂等，重复调用轻量返回）。
  Future<void> ensureInitialized({bool forceReload = false}) async {
    if (_initialized && !forceReload) return;
    final hash = await _storage.read(_kPinHash);
    final salt = await _storage.read(_kPinSalt);
    _isLockEnabled = (hash != null && hash.isNotEmpty) &&
        (salt != null && salt.isNotEmpty);

    final recHash = await _storage.read(_kRecoveryHash);
    final recSalt = await _storage.read(_kRecoverySalt);
    _hasRecoveryCode = (recHash != null && recHash.isNotEmpty) &&
        (recSalt != null && recSalt.isNotEmpty);

    final rawFails = await _storage.read(_kFailedAttempts);
    _failedAttempts = int.tryParse(rawFails ?? '') ?? 0;

    final rawLockout = await _storage.read(_kLockoutUntilMs);
    final lockoutMs = int.tryParse(rawLockout ?? '');
    if (lockoutMs != null && lockoutMs > 0) {
      final dt = DateTime.fromMillisecondsSinceEpoch(lockoutMs);
      _lockoutUntil = dt.isAfter(_clock()) ? dt : null;
    } else {
      _lockoutUntil = null;
    }

    _biometricAvailable = await _biometricBridge.isAvailable();
    final rawBio = await _storage.read(_kBiometricEnabled);
    _biometricEnabled = rawBio == '1' && _biometricAvailable;

    if (!_isLockEnabled) {
      _isSessionUnlocked = false;
    }
    _initialized = true;
  }

  /// 首次设置 PIN 码（语义别名，内部委派至 [setPin]），并返回一次性恢复码。
  Future<PinVerifyResult> setupPin(
    String pin, {
    bool? enableBiometric,
  }) =>
      setPin(pin, enableBiometric: enableBiometric);

  /// 首次设置 PIN 码（已设置时请改用 [changePin]），同时生成并加盐哈希存储一次性恢复码。
  Future<PinVerifyResult> setPin(
    String pin, {
    bool? enableBiometric,
  }) async {
    await ensureInitialized();
    final normalized = pin.trim();
    if (!isValidPinFormat(normalized)) {
      return const PinVerifyResult(
        status: PinVerifyStatus.invalidFormat,
        message: 'PIN 码需为 4~6 位数字',
      );
    }
    final salt = generateSalt();
    final hash = hashPin(normalized, salt);
    await _storage.write(_kPinSalt, salt);
    await _storage.write(_kPinHash, hash);
    final recoveryCode = await _rotateRecoveryCode();
    await _resetFailureCounters();

    final wantBio = enableBiometric ?? _biometricAvailable;
    final effectiveBio = wantBio && _biometricAvailable;
    await _storage.write(_kBiometricEnabled, effectiveBio ? '1' : '0');

    _isLockEnabled = true;
    _biometricEnabled = effectiveBio;
    _isSessionUnlocked = true;
    return PinVerifyResult(
      status: PinVerifyStatus.success,
      message: '已开启隐私相册本地锁',
      recoveryCode: recoveryCode,
    );
  }

  /// 验证 PIN 码；验证通过后标记当前内存会话已解锁并清零试错计数。
  Future<PinVerifyResult> verifyPin(String pin) async {
    await ensureInitialized();
    if (!_isLockEnabled) {
      _isSessionUnlocked = true;
      return const PinVerifyResult(
        status: PinVerifyStatus.notConfigured,
        message: '尚未开启隐私锁',
      );
    }

    final cooldown = remainingCooldown;
    if (cooldown > Duration.zero) {
      final secs = cooldown.inSeconds.clamp(1, 9999);
      return PinVerifyResult(
        status: PinVerifyStatus.lockedOut,
        remainingCooldown: cooldown,
        message: '输错次数过多，请 $secs 秒后再试',
      );
    }

    final normalized = pin.trim();
    if (!isValidPinFormat(normalized)) {
      return const PinVerifyResult(
        status: PinVerifyStatus.invalidFormat,
        message: '请输入 4~6 位数字 PIN 码',
      );
    }

    final salt = await _storage.read(_kPinSalt) ?? '';
    final expectedHash = await _storage.read(_kPinHash) ?? '';
    final matched = verifyPinHash(
      pin: normalized,
      salt: salt,
      expectedHash: expectedHash,
    );

    if (matched) {
      await _resetFailureCounters();
      _isSessionUnlocked = true;
      return const PinVerifyResult(
        status: PinVerifyStatus.success,
        message: '解锁成功',
      );
    }

    return _recordFailedAttempt(
      wrongStatus: PinVerifyStatus.wrongPin,
      wrongLabel: 'PIN 码',
    );
  }

  /// 常量时间校验一次性恢复码（受同一防暴力试错冷却保护），不直接修改 PIN/轮换恢复码。
  Future<PinVerifyResult> verifyRecoveryCode(String recoveryCode) async {
    await ensureInitialized();
    if (!_isLockEnabled) {
      return const PinVerifyResult(
        status: PinVerifyStatus.notConfigured,
        message: '尚未开启隐私锁',
      );
    }
    if (!_hasRecoveryCode) {
      return const PinVerifyResult(
        status: PinVerifyStatus.notConfigured,
        message: '当前隐私锁尚未生成恢复码，请使用手机生物识别或锁屏密码重置',
      );
    }

    final cooldown = remainingCooldown;
    if (cooldown > Duration.zero) {
      final secs = cooldown.inSeconds.clamp(1, 9999);
      return PinVerifyResult(
        status: PinVerifyStatus.lockedOut,
        remainingCooldown: cooldown,
        message: '输错次数过多，请 $secs 秒后再试',
      );
    }

    final normalized = normalizeRecoveryCode(recoveryCode);
    if (!isValidRecoveryCodeFormat(normalized)) {
      return const PinVerifyResult(
        status: PinVerifyStatus.invalidFormat,
        message: '恢复码格式应为 SF-XXXX-XXXX（不含 0/O/1/I）',
      );
    }

    final salt = await _storage.read(_kRecoverySalt) ?? '';
    final expectedHash = await _storage.read(_kRecoveryHash) ?? '';
    final matched = verifyRecoveryCodeHash(
      recoveryCode: normalized,
      salt: salt,
      expectedHash: expectedHash,
    );

    if (matched) {
      await _resetFailureCounters();
      return const PinVerifyResult(
        status: PinVerifyStatus.success,
        message: '恢复码验证通过',
      );
    }

    return _recordFailedAttempt(
      wrongStatus: PinVerifyStatus.wrongRecoveryCode,
      wrongLabel: '恢复码',
    );
  }

  /// 通过原生系统生物识别 / 锁屏凭据验证机主身份后重设新 PIN，并轮换全新恢复码。
  /// 严禁在原生鉴权未通过时写入任何新凭据。
  Future<PinVerifyResult> resetPinWithDeviceAuth(String newPin) async {
    await ensureInitialized();
    if (!_isLockEnabled) {
      return const PinVerifyResult(
        status: PinVerifyStatus.notConfigured,
        message: '尚未开启隐私锁',
      );
    }
    final normalizedNew = newPin.trim();
    if (!isValidPinFormat(normalizedNew)) {
      return const PinVerifyResult(
        status: PinVerifyStatus.invalidFormat,
        message: '新 PIN 码需为 4~6 位数字',
      );
    }

    final authFailure = await _verifyDeviceOwnerForReset(
      subtitle: '验证手机指纹、面容或锁屏密码以重设隐私锁 PIN',
    );
    if (authFailure != null) return authFailure;

    final salt = generateSalt();
    final hash = hashPin(normalizedNew, salt);
    await _storage.write(_kPinSalt, salt);
    await _storage.write(_kPinHash, hash);
    final newRecoveryCode = await _rotateRecoveryCode();
    await _resetFailureCounters();
    _isLockEnabled = true;
    _isSessionUnlocked = true;
    return PinVerifyResult(
      status: PinVerifyStatus.success,
      message: '已重置隐私锁 PIN 码',
      recoveryCode: newRecoveryCode,
    );
  }

  /// 通过原生系统生物识别 / 锁屏凭据验证机主身份后关闭隐私相册本地锁。
  /// 严禁在原生鉴权未通过时关闭锁。
  Future<PinVerifyResult> disablePinWithDeviceAuth() async {
    await ensureInitialized();
    if (!_isLockEnabled) {
      return const PinVerifyResult(
        status: PinVerifyStatus.success,
        message: '隐私锁已关闭',
      );
    }

    final authFailure = await _verifyDeviceOwnerForReset(
      subtitle: '验证手机指纹、面容或锁屏密码以关闭隐私相册锁',
    );
    if (authFailure != null) return authFailure;

    await _clearAllLockData();
    return const PinVerifyResult(
      status: PinVerifyStatus.success,
      message: '已关闭隐私相册本地锁',
    );
  }

  /// 通过一次性恢复码验证后重设新 PIN，并立即轮换全新恢复码（旧恢复码失效）。
  Future<PinVerifyResult> resetPinWithRecoveryCode(
    String recoveryCode,
    String newPin,
  ) async {
    await ensureInitialized();
    if (!_isLockEnabled) {
      return const PinVerifyResult(
        status: PinVerifyStatus.notConfigured,
        message: '尚未开启隐私锁',
      );
    }
    final normalizedNew = newPin.trim();
    if (!isValidPinFormat(normalizedNew)) {
      return const PinVerifyResult(
        status: PinVerifyStatus.invalidFormat,
        message: '新 PIN 码需为 4~6 位数字',
      );
    }

    final check = await verifyRecoveryCode(recoveryCode);
    if (!check.isSuccess) return check;

    final salt = generateSalt();
    final hash = hashPin(normalizedNew, salt);
    await _storage.write(_kPinSalt, salt);
    await _storage.write(_kPinHash, hash);
    final newRecoveryCode = await _rotateRecoveryCode();
    await _resetFailureCounters();
    _isLockEnabled = true;
    _isSessionUnlocked = true;
    return PinVerifyResult(
      status: PinVerifyStatus.success,
      message: '已通过恢复码重置 PIN 码',
      recoveryCode: newRecoveryCode,
    );
  }

  /// 通过一次性恢复码验证后关闭隐私相册本地锁，并清除全部锁凭据。
  Future<PinVerifyResult> disablePinWithRecoveryCode(String recoveryCode) async {
    await ensureInitialized();
    if (!_isLockEnabled) {
      return const PinVerifyResult(
        status: PinVerifyStatus.success,
        message: '隐私锁已关闭',
      );
    }

    final check = await verifyRecoveryCode(recoveryCode);
    if (!check.isSuccess) return check;

    await _clearAllLockData();
    return const PinVerifyResult(
      status: PinVerifyStatus.success,
      message: '已通过恢复码关闭隐私相册本地锁',
    );
  }

  /// 修改 PIN 码：须先通过旧 PIN 校验，再使用全新随机盐覆盖存储。
  Future<PinVerifyResult> changePin({
    required String oldPin,
    required String newPin,
  }) async {
    await ensureInitialized();
    final check = await verifyPin(oldPin);
    if (!check.isSuccess) return check;

    final normalizedNew = newPin.trim();
    if (!isValidPinFormat(normalizedNew)) {
      return const PinVerifyResult(
        status: PinVerifyStatus.invalidFormat,
        message: '新 PIN 码需为 4~6 位数字',
      );
    }

    final salt = generateSalt();
    final hash = hashPin(normalizedNew, salt);
    await _storage.write(_kPinSalt, salt);
    await _storage.write(_kPinHash, hash);
    String? newlyGeneratedRecovery;
    if (!_hasRecoveryCode) {
      newlyGeneratedRecovery = await _rotateRecoveryCode();
    }
    await _resetFailureCounters();
    _isLockEnabled = true;
    _isSessionUnlocked = true;
    return PinVerifyResult(
      status: PinVerifyStatus.success,
      message: 'PIN 码已更新',
      recoveryCode: newlyGeneratedRecovery,
    );
  }

  /// 关闭并清除本地隐私锁（需先验证当前 PIN）。
  Future<PinVerifyResult> disablePin(String currentPin) async {
    await ensureInitialized();
    if (!_isLockEnabled) {
      return const PinVerifyResult(
        status: PinVerifyStatus.success,
        message: '隐私锁已关闭',
      );
    }
    final check = await verifyPin(currentPin);
    if (!check.isSuccess) return check;

    await _clearAllLockData();
    return const PinVerifyResult(
      status: PinVerifyStatus.success,
      message: '已关闭隐私相册本地锁',
    );
  }

  /// 开关生物识别/设备锁快捷解锁偏好。
  Future<void> setBiometricEnabled(bool enabled) async {
    await ensureInitialized();
    final effective = enabled && _biometricAvailable;
    _biometricEnabled = effective;
    await _storage.write(_kBiometricEnabled, effective ? '1' : '0');
  }

  /// 尝试使用生物识别或系统锁屏凭据快捷解锁，取消或不可用时平滑回退 PIN。
  Future<BiometricAuthOutcome> tryBiometricUnlock({
    String title = '解锁隐私与排除相册',
    String subtitle = '验证指纹、面容或系统锁屏密码以访问隐私内容',
    String negativeButtonText = '改用 PIN 码',
  }) async {
    await ensureInitialized();
    if (!_isLockEnabled) {
      _isSessionUnlocked = true;
      return const BiometricAuthOutcome(
        status: BiometricAuthStatus.authenticated,
      );
    }
    if (!_biometricAvailable || !_biometricEnabled) {
      return const BiometricAuthOutcome(
        status: BiometricAuthStatus.unavailable,
        message: '请使用 PIN 码解锁',
      );
    }
    if (isInCooldown) {
      return BiometricAuthOutcome(
        status: BiometricAuthStatus.failed,
        message: '当前处于冷却期，请 ${remainingCooldown.inSeconds.clamp(1, 9999)} 秒后再试',
      );
    }
    final outcome = await _biometricBridge.authenticate(
      title: title,
      subtitle: subtitle,
      negativeButtonText: negativeButtonText,
    );
    if (outcome.isAuthenticated) {
      await _resetFailureCounters();
      _isSessionUnlocked = true;
    }
    return outcome;
  }

  /// 主动重新锁定当前会话（不清除 PIN）。
  void lockSession() {
    _isSessionUnlocked = false;
  }

  Future<String> _rotateRecoveryCode() async {
    final code = generateRecoveryCode();
    final salt = generateSalt();
    final hash = hashRecoveryCode(code, salt);
    await _storage.write(_kRecoverySalt, salt);
    await _storage.write(_kRecoveryHash, hash);
    _hasRecoveryCode = true;
    return code;
  }

  Future<PinVerifyResult> _recordFailedAttempt({
    required PinVerifyStatus wrongStatus,
    required String wrongLabel,
  }) async {
    _failedAttempts += 1;
    await _storage.write(_kFailedAttempts, '$_failedAttempts');
    final nextCooldown = cooldownDurationForFailures(_failedAttempts);
    if (nextCooldown > Duration.zero) {
      final until = _clock().add(nextCooldown);
      _lockoutUntil = until;
      await _storage.write(_kLockoutUntilMs, '${until.millisecondsSinceEpoch}');
      return PinVerifyResult(
        status: PinVerifyStatus.lockedOut,
        remainingCooldown: nextCooldown,
        message: '连续输错 $_failedAttempts 次，请 ${nextCooldown.inSeconds} 秒后再试',
      );
    }

    final left = (maxAttemptsBeforeCooldown - _failedAttempts)
        .clamp(1, maxAttemptsBeforeCooldown);
    return PinVerifyResult(
      status: wrongStatus,
      remainingAttemptsBeforeLockout: left,
      message: '$wrongLabel不正确，还可尝试 $left 次',
    );
  }

  Future<PinVerifyResult?> _verifyDeviceOwnerForReset({
    required String subtitle,
  }) async {
    final available = await _biometricBridge.isAvailable();
    _biometricAvailable = available;
    if (!available) {
      return const PinVerifyResult(
        status: PinVerifyStatus.deviceAuthUnavailable,
        message: '设备未启用生物识别或锁屏密码，请改用恢复码重置',
      );
    }
    final outcome = await _biometricBridge.authenticateWithDeviceCredential(
      title: resetDeviceAuthTitle,
      subtitle: subtitle,
    );
    if (outcome.isAuthenticated) return null;
    if (outcome.isCancelled) {
      return const PinVerifyResult(
        status: PinVerifyStatus.deviceAuthCancelled,
        message: '已取消机主身份验证，未修改隐私锁',
      );
    }
    if (outcome.isUnavailable) {
      return PinVerifyResult(
        status: PinVerifyStatus.deviceAuthUnavailable,
        message: outcome.message.isNotEmpty
            ? outcome.message
            : '设备暂不支持系统锁屏验证，请改用恢复码重置',
      );
    }
    return PinVerifyResult(
      status: PinVerifyStatus.deviceAuthFailed,
      message: outcome.message.isNotEmpty
          ? outcome.message
          : '机主身份验证未通过，未修改隐私锁',
    );
  }

  Future<void> _clearAllLockData() async {
    await _storage.delete(_kPinHash);
    await _storage.delete(_kPinSalt);
    await _storage.delete(_kRecoveryHash);
    await _storage.delete(_kRecoverySalt);
    await _storage.delete(_kFailedAttempts);
    await _storage.delete(_kLockoutUntilMs);
    await _storage.delete(_kBiometricEnabled);
    _isLockEnabled = false;
    _isSessionUnlocked = false;
    _biometricEnabled = false;
    _hasRecoveryCode = false;
    _failedAttempts = 0;
    _lockoutUntil = null;
  }

  Future<void> _resetFailureCounters() async {
    _failedAttempts = 0;
    _lockoutUntil = null;
    await _storage.delete(_kFailedAttempts);
    await _storage.delete(_kLockoutUntilMs);
  }
}

/// Riverpod 可观察的隐私锁快照状态。
class PrivacyLockState {
  const PrivacyLockState({
    this.initialized = false,
    this.isLockEnabled = false,
    this.isSessionUnlocked = false,
    this.biometricAvailable = false,
    this.biometricEnabled = false,
    this.hasRecoveryCode = false,
    this.failedAttempts = 0,
    this.lockoutUntil,
  });

  final bool initialized;
  final bool isLockEnabled;
  final bool isSessionUnlocked;
  final bool biometricAvailable;
  final bool biometricEnabled;
  final bool hasRecoveryCode;
  final int failedAttempts;
  final DateTime? lockoutUntil;

  /// 是否需要拦截访问隐私相册。
  bool get requiresUnlock => isLockEnabled && !isSessionUnlocked;

  /// 设备是否支持生物识别或系统锁屏凭据。
  bool get canUseBiometrics => biometricAvailable;

  /// 用户已开启快捷解锁且设备支持生物识别/锁屏凭据。
  bool get shouldPreferBiometric => biometricAvailable && biometricEnabled;

  Duration remainingCooldownAt(DateTime now) {
    final until = lockoutUntil;
    if (until == null) return Duration.zero;
    final diff = until.difference(now);
    return diff > Duration.zero ? diff : Duration.zero;
  }
}

class PrivacyLockNotifier extends StateNotifier<PrivacyLockState> {
  PrivacyLockNotifier(this._service) : super(const PrivacyLockState()) {
    unawaited(refresh());
  }

  final PrivacyLockService _service;

  bool get isInCooldown => _service.isInCooldown;

  PrivacyLockState _snapshot() {
    return PrivacyLockState(
      initialized: _service.isInitialized,
      isLockEnabled: _service.isLockEnabled,
      isSessionUnlocked: _service.isSessionUnlocked,
      biometricAvailable: _service.biometricAvailable,
      biometricEnabled: _service.biometricEnabled,
      hasRecoveryCode: _service.hasRecoveryCode,
      failedAttempts: _service.failedAttempts,
      lockoutUntil: _service.lockoutUntil,
    );
  }

  Future<PrivacyLockState> refresh({bool forceReload = false}) async {
    await _service.ensureInitialized(forceReload: forceReload);
    final next = _snapshot();
    if (!mounted) return next;
    state = next;
    return state;
  }

  Future<PinVerifyResult> setupPin(
    String pin, {
    bool? enableBiometric,
  }) =>
      setPin(pin, enableBiometric: enableBiometric);

  Future<PinVerifyResult> setPin(
    String pin, {
    bool? enableBiometric,
  }) async {
    final res = await _service.setPin(pin, enableBiometric: enableBiometric);
    if (!mounted) return res;
    state = _snapshot();
    return res;
  }

  Future<PinVerifyResult> verifyPin(String pin) async {
    final res = await _service.verifyPin(pin);
    if (!mounted) return res;
    state = _snapshot();
    return res;
  }

  Future<PinVerifyResult> verifyRecoveryCode(String recoveryCode) async {
    final res = await _service.verifyRecoveryCode(recoveryCode);
    if (!mounted) return res;
    state = _snapshot();
    return res;
  }

  Future<PinVerifyResult> resetPinWithDeviceAuth(String newPin) async {
    final res = await _service.resetPinWithDeviceAuth(newPin);
    if (!mounted) return res;
    state = _snapshot();
    return res;
  }

  Future<PinVerifyResult> disablePinWithDeviceAuth() async {
    final res = await _service.disablePinWithDeviceAuth();
    if (!mounted) return res;
    state = _snapshot();
    return res;
  }

  Future<PinVerifyResult> resetPinWithRecoveryCode(
    String recoveryCode,
    String newPin,
  ) async {
    final res = await _service.resetPinWithRecoveryCode(recoveryCode, newPin);
    if (!mounted) return res;
    state = _snapshot();
    return res;
  }

  Future<PinVerifyResult> disablePinWithRecoveryCode(
    String recoveryCode,
  ) async {
    final res = await _service.disablePinWithRecoveryCode(recoveryCode);
    if (!mounted) return res;
    state = _snapshot();
    return res;
  }

  Future<PinVerifyResult> changePin({
    required String oldPin,
    required String newPin,
  }) async {
    final res = await _service.changePin(oldPin: oldPin, newPin: newPin);
    if (!mounted) return res;
    state = _snapshot();
    return res;
  }

  Future<PinVerifyResult> disablePin(String currentPin) async {
    final res = await _service.disablePin(currentPin);
    if (!mounted) return res;
    state = _snapshot();
    return res;
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    await _service.setBiometricEnabled(enabled);
    if (!mounted) return;
    state = _snapshot();
  }

  Future<BiometricAuthOutcome> tryBiometricUnlock() async {
    final outcome = await _service.tryBiometricUnlock();
    if (!mounted) return outcome;
    state = _snapshot();
    return outcome;
  }

  void lockSession() {
    _service.lockSession();
    if (!mounted) return;
    state = _snapshot();
  }
}

final privacyLockServiceProvider = Provider<PrivacyLockService>((ref) {
  return PrivacyLockService();
});

final privacyLockStateProvider =
    StateNotifierProvider<PrivacyLockNotifier, PrivacyLockState>((ref) {
  return PrivacyLockNotifier(ref.watch(privacyLockServiceProvider));
});
