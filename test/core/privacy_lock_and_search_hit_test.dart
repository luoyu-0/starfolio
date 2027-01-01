import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/core/theme/app_theme.dart';
import 'package:starfolio/core/utils/search_hit_highlighter.dart';
import 'package:starfolio/data/models/domain_models.dart';
import 'package:starfolio/data/services/inline_video_controller.dart';
import 'package:starfolio/data/services/privacy_lock_service.dart';
import 'package:starfolio/features/albums/privacy_lock_gate.dart';

class _FakeBiometricBridge implements BiometricAuthBridge {
  _FakeBiometricBridge({
    this.available = true,
    this.nextOutcome = const BiometricAuthOutcome(
      status: BiometricAuthStatus.authenticated,
    ),
    this.nextDeviceCredentialOutcome,
    this.pendingAuthCompleter,
  });

  bool available;
  BiometricAuthOutcome nextOutcome;
  BiometricAuthOutcome? nextDeviceCredentialOutcome;
  Completer<BiometricAuthOutcome>? pendingAuthCompleter;
  int authCalls = 0;
  int deviceCredentialCalls = 0;
  String? lastDeviceCredentialTitle;
  String? lastDeviceCredentialSubtitle;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<BiometricAuthOutcome> authenticate({
    required String title,
    required String subtitle,
    required String negativeButtonText,
  }) async {
    authCalls += 1;
    final completer = pendingAuthCompleter;
    if (completer != null) {
      return completer.future;
    }
    return nextOutcome;
  }

  @override
  Future<BiometricAuthOutcome> authenticateWithDeviceCredential({
    required String title,
    required String subtitle,
  }) async {
    deviceCredentialCalls += 1;
    lastDeviceCredentialTitle = title;
    lastDeviceCredentialSubtitle = subtitle;
    return nextDeviceCredentialOutcome ?? nextOutcome;
  }
}

PhotoWithClassification _buildPhoto({
  String photoId = 'p1',
  String displayName = 'IMG_20260401_001.jpg',
  String? suggestedName,
  List<String> tags = const [],
  String ocrText = '',
}) {
  return PhotoWithClassification(
    photoId: photoId,
    mediaStoreId: '1001',
    contentUri: '/storage/emulated/0/DCIM/Camera/$displayName',
    relativePath: 'DCIM/Camera',
    displayName: displayName,
    fileSize: 123456,
    dateTaken: DateTime(2026, 4, 1, 10, 0),
    dateModified: DateTime(2026, 4, 1, 10, 0),
    width: 1080,
    height: 1920,
    mimeType: 'image/jpeg',
    ocrText: ocrText,
    privacyFlag: false,
    privacyHitReason: '',
    status: 'classified',
    suggestedName: suggestedName,
    tags: tags,
  );
}

bool _hasLoneSurrogate(String text) {
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      if (i + 1 >= text.length) return true;
      final next = text.codeUnitAt(i + 1);
      if (next < 0xDC00 || next > 0xDFFF) return true;
      i += 1;
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return true;
    }
  }
  return false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PrivacyLockService', () {
    test('validates 4-6 digit PIN format strictly', () {
      expect(PrivacyLockService.isValidPinFormat('1234'), isTrue);
      expect(PrivacyLockService.isValidPinFormat('012345'), isTrue);
      expect(PrivacyLockService.isValidPinFormat('123'), isFalse);
      expect(PrivacyLockService.isValidPinFormat('1234567'), isFalse);
      expect(PrivacyLockService.isValidPinFormat('12ab'), isFalse);
      expect(PrivacyLockService.isValidPinFormat('12 34'), isFalse);
    });

    test('hashes PIN with random salt and verifies without storing plaintext',
        () async {
      final storage = MemoryPrivacyLockStorage();
      final service = PrivacyLockService(
        storage: storage,
        biometricBridge: _FakeBiometricBridge(available: false),
      );

      final salt1 = PrivacyLockService.generateSalt();
      final salt2 = PrivacyLockService.generateSalt();
      expect(salt1, isNot(equals(salt2)));

      final hash1 = PrivacyLockService.hashPin('2580', salt1);
      final hash2 = PrivacyLockService.hashPin('2580', salt2);
      expect(hash1, isNot(equals(hash2)));
      expect(
        PrivacyLockService.verifyPinHash(
          pin: '2580',
          salt: salt1,
          expectedHash: hash1,
        ),
        isTrue,
      );
      expect(
        PrivacyLockService.verifyPinHash(
          pin: '2581',
          salt: salt1,
          expectedHash: hash1,
        ),
        isFalse,
      );

      final setRes = await service.setPin('2580');
      expect(setRes.isSuccess, isTrue);
      expect(service.isLockEnabled, isTrue);
      expect(service.isSessionUnlocked, isTrue);
      // 确保存储中不含明文 PIN
      expect(storage.debugSnapshot.values.contains('2580'), isFalse);

      service.lockSession();
      expect(service.isSessionUnlocked, isFalse);

      final okRes = await service.verifyPin('2580');
      expect(okRes.isSuccess, isTrue);
      expect(service.isSessionUnlocked, isTrue);
    });

    test('enforces escalating brute-force cooldown and resets after success',
        () async {
      var now = DateTime(2026, 4, 1, 12, 0, 0);
      final storage = MemoryPrivacyLockStorage();
      final service = PrivacyLockService(
        storage: storage,
        biometricBridge: _FakeBiometricBridge(available: false),
        clock: () => now,
      );

      await service.setPin('4321');
      service.lockSession();

      // 前 4 次错误递减剩余次数，不触发冷却
      for (var i = 1; i <= 4; i++) {
        final res = await service.verifyPin('0000');
        expect(res.status, PinVerifyStatus.wrongPin);
        expect(res.remainingAttemptsBeforeLockout, 5 - i);
        expect(service.isInCooldown, isFalse);
      }

      // 第 5 次错误触发 30 秒冷却
      final fifth = await service.verifyPin('0000');
      expect(fifth.status, PinVerifyStatus.lockedOut);
      expect(fifth.remainingCooldown, const Duration(seconds: 30));
      expect(service.isInCooldown, isTrue);

      // 冷却期内即使输入正确 PIN 也会被拦截
      now = now.add(const Duration(seconds: 10));
      final duringCooldown = await service.verifyPin('4321');
      expect(duringCooldown.status, PinVerifyStatus.lockedOut);
      expect(service.isSessionUnlocked, isFalse);

      // 冷却结束后再次输错升级为 60 秒冷却
      now = now.add(const Duration(seconds: 21));
      final sixth = await service.verifyPin('9999');
      expect(sixth.status, PinVerifyStatus.lockedOut);
      expect(sixth.remainingCooldown, const Duration(seconds: 60));

      // 等待 60 秒冷却过期后输入正确 PIN 应解锁并清零失败计数
      now = now.add(const Duration(seconds: 61));
      final unlocked = await service.verifyPin('4321');
      expect(unlocked.isSuccess, isTrue);
      expect(service.isSessionUnlocked, isTrue);
      expect(service.failedAttempts, 0);
      expect(service.isInCooldown, isFalse);
    });

    test('supports changePin, disablePin and biometric unlock fallback',
        () async {
      final storage = MemoryPrivacyLockStorage();
      final bio = _FakeBiometricBridge(
        available: true,
        nextOutcome: const BiometricAuthOutcome(
          status: BiometricAuthStatus.cancelled,
          message: '已取消',
        ),
      );
      final service = PrivacyLockService(
        storage: storage,
        biometricBridge: bio,
      );

      await service.setPin('135790', enableBiometric: true);
      expect(service.biometricEnabled, isTrue);
      service.lockSession();

      // 生物识别取消时平滑保持锁定状态
      final cancelOutcome = await service.tryBiometricUnlock();
      expect(cancelOutcome.isCancelled, isTrue);
      expect(service.isSessionUnlocked, isFalse);

      // 生物识别通过时解锁会话
      bio.nextOutcome = const BiometricAuthOutcome(
        status: BiometricAuthStatus.authenticated,
      );
      final okOutcome = await service.tryBiometricUnlock();
      expect(okOutcome.isAuthenticated, isTrue);
      expect(service.isSessionUnlocked, isTrue);

      // 修改 PIN：旧 PIN 错应失败，旧 PIN 对则更新
      final badChange = await service.changePin(oldPin: '0000', newPin: '2468');
      expect(badChange.status, PinVerifyStatus.wrongPin);

      final goodChange =
          await service.changePin(oldPin: '135790', newPin: '2468');
      expect(goodChange.isSuccess, isTrue);

      service.lockSession();
      expect((await service.verifyPin('135790')).isSuccess, isFalse);
      expect((await service.verifyPin('2468')).isSuccess, isTrue);

      // 关闭锁：须校验当前 PIN 并清理安全存储
      final badDisable = await service.disablePin('9999');
      expect(badDisable.status, PinVerifyStatus.wrongPin);
      expect(service.isLockEnabled, isTrue);

      final goodDisable = await service.disablePin('2468');
      expect(goodDisable.isSuccess, isTrue);
      expect(service.isLockEnabled, isFalse);
      expect(storage.debugSnapshot, isEmpty);
    });

    test(
        'generates unambiguous SF-XXXX-XXXX recovery code, hashes with salt, enforces cooldown and rotates on reset',
        () async {
      // 1. 批量验证恢复码格式及避开易混淆字符 0/O/1/I
      final pattern = RegExp(r'^SF-[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{4}-[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{4}$');
      final generatedSet = <String>{};
      for (var i = 0; i < 64; i++) {
        final code = PrivacyLockService.generateRecoveryCode();
        expect(pattern.hasMatch(code), isTrue, reason: 'Unexpected format: $code');
        expect(code.contains('0'), isFalse);
        expect(code.contains('O'), isFalse);
        expect(code.contains('1'), isFalse);
        expect(code.contains('I'), isFalse);
        expect(PrivacyLockService.isValidRecoveryCodeFormat(code), isTrue);
        generatedSet.add(code);
      }
      expect(generatedSet.length, greaterThan(50));
      expect(PrivacyLockService.isValidRecoveryCodeFormat('SF-0O1I-ABCD'), isFalse);

      // 2. 首次 setupPin 返回明文恢复码，且安全存储绝不明文保存
      var now = DateTime(2026, 4, 2, 10, 0, 0);
      final storage = MemoryPrivacyLockStorage();
      final service = PrivacyLockService(
        storage: storage,
        biometricBridge: _FakeBiometricBridge(available: false),
        clock: () => now,
      );

      final setupRes = await service.setupPin('1234');
      expect(setupRes.isSuccess, isTrue);
      final firstCode = setupRes.recoveryCode;
      expect(firstCode, isNotNull);
      expect(PrivacyLockService.isValidRecoveryCodeFormat(firstCode!), isTrue);
      expect(service.hasRecoveryCode, isTrue);
      expect(
        storage.debugSnapshot.values.any((v) => v.contains(firstCode)),
        isFalse,
      );
      expect(
        storage.debugSnapshot.values
            .any((v) => v.contains(firstCode.replaceAll('-', ''))),
        isFalse,
      );

      // 校验不同随机盐哈希不同 + 忽略大小写/空格也能规范化校验
      final saltA = PrivacyLockService.generateSalt();
      final saltB = PrivacyLockService.generateSalt();
      final hashA = PrivacyLockService.hashRecoveryCode(firstCode, saltA);
      final hashB = PrivacyLockService.hashRecoveryCode(firstCode, saltB);
      expect(hashA, isNot(equals(hashB)));
      expect(
        PrivacyLockService.verifyRecoveryCodeHash(
          recoveryCode: firstCode.toLowerCase().replaceAll('-', ' '),
          salt: saltA,
          expectedHash: hashA,
        ),
        isTrue,
      );

      // 3. 恢复码错误防暴力试错冷却
      service.lockSession();
      const wrongCode = 'SF-2222-3333';
      final safeWrongCode =
          wrongCode == firstCode ? 'SF-4444-5555' : wrongCode;
      for (var i = 1; i <= 4; i++) {
        final bad = await service.verifyRecoveryCode(safeWrongCode);
        expect(bad.status, PinVerifyStatus.wrongRecoveryCode);
        expect(bad.remainingAttemptsBeforeLockout, 5 - i);
      }
      final fifthBad = await service.verifyRecoveryCode(safeWrongCode);
      expect(fifthBad.status, PinVerifyStatus.lockedOut);
      expect(fifthBad.remainingCooldown, const Duration(seconds: 30));

      // 冷却期内即使输入正确恢复码也必须拦截
      now = now.add(const Duration(seconds: 10));
      final blocked = await service.resetPinWithRecoveryCode(firstCode, '9876');
      expect(blocked.status, PinVerifyStatus.lockedOut);

      // 冷却过期后使用恢复码重设 PIN 并轮换恢复码
      now = now.add(const Duration(seconds: 21));
      final resetRes = await service.resetPinWithRecoveryCode(
        firstCode.toLowerCase(),
        '9876',
      );
      expect(resetRes.isSuccess, isTrue);
      final rotatedCode = resetRes.recoveryCode;
      expect(rotatedCode, isNotNull);
      expect(rotatedCode, isNot(equals(firstCode)));
      expect(PrivacyLockService.isValidRecoveryCodeFormat(rotatedCode!), isTrue);
      expect(service.isSessionUnlocked, isTrue);

      // 旧 PIN 和旧恢复码均立即失效，新 PIN 有效
      service.lockSession();
      expect((await service.verifyPin('1234')).isSuccess, isFalse);
      expect((await service.verifyRecoveryCode(firstCode)).isSuccess, isFalse);
      expect((await service.verifyPin('9876')).isSuccess, isTrue);

      // 使用新恢复码关闭锁并清空存储
      final disableRes = await service.disablePinWithRecoveryCode(rotatedCode);
      expect(disableRes.isSuccess, isTrue);
      expect(service.isLockEnabled, isFalse);
      expect(service.hasRecoveryCode, isFalse);
      expect(storage.debugSnapshot, isEmpty);
    });

    test(
        'resetPinWithDeviceAuth and disablePinWithDeviceAuth strictly require native owner auth',
        () async {
      final storage = MemoryPrivacyLockStorage();
      final bio = _FakeBiometricBridge(
        available: true,
        nextDeviceCredentialOutcome: const BiometricAuthOutcome(
          status: BiometricAuthStatus.failed,
          message: '指纹不匹配',
        ),
      );
      final service = PrivacyLockService(
        storage: storage,
        biometricBridge: bio,
      );

      final setupRes = await service.setupPin('1122', enableBiometric: true);
      final oldRecovery = setupRes.recoveryCode!;
      service.lockSession();

      // 鉴权失败：严禁重设 PIN 或关闭锁
      final failReset = await service.resetPinWithDeviceAuth('3344');
      expect(failReset.status, PinVerifyStatus.deviceAuthFailed);
      expect(bio.deviceCredentialCalls, 1);
      expect(
        bio.lastDeviceCredentialTitle,
        PrivacyLockService.resetDeviceAuthTitle,
      );
      expect((await service.verifyPin('3344')).isSuccess, isFalse);
      expect((await service.verifyPin('1122')).isSuccess, isTrue);

      service.lockSession();
      bio.nextDeviceCredentialOutcome = const BiometricAuthOutcome(
        status: BiometricAuthStatus.cancelled,
      );
      final cancelDisable = await service.disablePinWithDeviceAuth();
      expect(cancelDisable.status, PinVerifyStatus.deviceAuthCancelled);
      expect(service.isLockEnabled, isTrue);

      // 设备无锁屏凭据：返回 unavailable，严禁重置
      bio.available = false;
      final unavailReset = await service.resetPinWithDeviceAuth('5566');
      expect(unavailReset.status, PinVerifyStatus.deviceAuthUnavailable);
      expect(service.isLockEnabled, isTrue);

      // 鉴权成功：允许重设 PIN 并轮换恢复码
      bio.available = true;
      bio.nextDeviceCredentialOutcome = const BiometricAuthOutcome(
        status: BiometricAuthStatus.authenticated,
      );
      final okReset = await service.resetPinWithDeviceAuth('5566');
      expect(okReset.isSuccess, isTrue);
      expect(okReset.recoveryCode, isNotNull);
      expect(okReset.recoveryCode, isNot(equals(oldRecovery)));
      expect(service.isSessionUnlocked, isTrue);

      service.lockSession();
      expect((await service.verifyPin('1122')).isSuccess, isFalse);
      expect((await service.verifyRecoveryCode(oldRecovery)).isSuccess, isFalse);
      expect((await service.verifyPin('5566')).isSuccess, isTrue);

      // 鉴权成功：允许关闭隐私锁并清空全部安全存储
      final okDisable = await service.disablePinWithDeviceAuth();
      expect(okDisable.isSuccess, isTrue);
      expect(service.isLockEnabled, isFalse);
      expect(storage.debugSnapshot, isEmpty);
    });
  });

  group('SearchHitHighlighter', () {
    test('identifies title, tags, ocr, and fileName hits accurately', () {
      final photo = _buildPhoto(
        displayName: 'receipt_shanghai_trip.jpg',
        suggestedName: '上海外滩高铁发票',
        tags: const ['报销', '上海出行', '电子发票'],
        ocrText: '国家税务总局上海电子发票\n金额：¥328.50\n开票日期：2026-04-01',
      );

      final multi = SearchHitHighlighter.analyze(query: '上海', photo: photo);
      expect(multi.hasHit, isTrue);
      expect(
        multi.sources,
        equals([
          SearchHitSource.title,
          SearchHitSource.tags,
          SearchHitSource.ocr,
        ]),
      );
      expect(multi.sourceSummary, '标题 · 标签 · 图内文字');
      expect(multi.snippet, contains('上海'));

      final ocrOnly = SearchHitHighlighter.analyze(query: '328.50', photo: photo);
      expect(ocrOnly.sources, equals([SearchHitSource.ocr]));
      expect(ocrOnly.snippet, contains('328.50'));

      final fileOnly = SearchHitHighlighter.analyze(query: 'receipt', photo: photo);
      expect(fileOnly.sources, equals([SearchHitSource.fileName]));
      expect(fileOnly.snippet, contains('receipt'));

      final tagOnly = SearchHitHighlighter.analyze(query: '报销', photo: photo);
      expect(tagOnly.sources, equals([SearchHitSource.tags]));
      expect(tagOnly.snippet, contains('#报销'));
    });

    test('does not misclassify fileName as title when suggestedName is empty',
        () {
      final photo = _buildPhoto(
        displayName: 'cat_window_sunset.jpg',
        suggestedName: '',
      );
      final res = SearchHitHighlighter.analyze(query: 'sunset', photo: photo);
      expect(res.sources, equals([SearchHitSource.fileName]));
    });

    test('strips time/dimension tokens before matching keywords', () {
      final photo = _buildPhoto(
        suggestedName: '动车二等座车票',
        ocrText: 'G123次 杭州东-上海虹桥',
      );
      final res = SearchHitHighlighter.analyze(
        query: '上周 截图 含文字 杭州东',
        photo: photo,
      );
      expect(res.hasHit, isTrue);
      expect(res.sources, equals([SearchHitSource.ocr]));
      expect(res.matchedKeywords, equals(['杭州东']));
    });

    test('truncates mixed Chinese and Emoji safely by Unicode runes', () {
      const text = '星匣🎉🚀🌸超长中文与表情符号混合测试文本🌟✨含关键字：星河相册集锦🎊🎈';
      final truncated = SearchHitHighlighter.truncateRunes(text, 10);
      expect(_hasLoneSurrogate(truncated), isFalse);
      expect(truncated.runes.length, 10);
      expect(truncated.endsWith('…'), isTrue);

      final snippet = SearchHitHighlighter.extractSnippet(
        text,
        const ['星河相册'],
        maxRunes: 16,
      );
      expect(_hasLoneSurrogate(snippet), isFalse);
      expect(snippet.runes.length, lessThanOrEqualTo(16));
      expect(snippet, contains('星河相册'));

      final spans = SearchHitHighlighter.buildHighlightedSpans(
        text: '测试🎉StarFolio✨相册',
        keywords: const ['starfolio'],
        normalStyle: const TextStyle(fontWeight: FontWeight.normal),
        highlightStyle: const TextStyle(fontWeight: FontWeight.bold),
      );
      expect(spans.length, 3);
      expect(spans[1].text, 'StarFolio');
      expect(spans[1].style?.fontWeight, FontWeight.bold);
      expect(_hasLoneSurrogate(spans.map((e) => e.text ?? '').join()), isFalse);
    });
  });

  group('Widgets & Video Frame Capture', () {
    testWidgets('SearchHitReasonBadge renders hit label and snippet',
        (tester) async {
      final photo = _buildPhoto(
        suggestedName: '初音未来舞台壁纸',
        ocrText: 'MIKU EXPO 2026',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SearchHitReasonBadge(
              query: 'EXPO',
              photo: photo,
            ),
          ),
        ),
      );

      expect(find.textContaining('命中：图内文字'), findsOneWidget);
      expect(find.byType(RichText), findsWidgets);
    });

    testWidgets('PrivacyLockGate guards private content until PIN unlocked',
        (tester) async {
      final storage = MemoryPrivacyLockStorage();
      final service = PrivacyLockService(
        storage: storage,
        biometricBridge: _FakeBiometricBridge(available: false),
      );
      await service.setPin('1234');
      service.lockSession();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            privacyLockServiceProvider.overrideWithValue(service),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const PrivacyLockGate(
              showBackButton: false,
              autoTriggerBiometric: false,
              child: Text('绝密照片内容'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 未解锁时严禁露出隐私内容
      expect(find.text('绝密照片内容'), findsNothing);
      expect(find.text('隐私与排除已上锁'), findsOneWidget);

      // 点击 1-2-3-4 与确认键解锁
      for (final digit in const ['1', '2', '3', '4']) {
        await tester.tap(find.text(digit));
        await tester.pump();
      }
      await tester.tap(find.byTooltip('确认解锁'));
      await tester.pumpAndSettle();

      expect(find.text('绝密照片内容'), findsOneWidget);
    });

    testWidgets(
        'PrivacyLockGate prefers native biometric without flashing PIN card and falls back smoothly',
        (tester) async {
      // 场景 1：生物识别进行中不渲染 PIN 卡片，鉴权通过后直接露出隐私内容
      final completerOk = Completer<BiometricAuthOutcome>();
      final bioOk = _FakeBiometricBridge(
        available: true,
        pendingAuthCompleter: completerOk,
      );
      final serviceOk = PrivacyLockService(
        storage: MemoryPrivacyLockStorage(),
        biometricBridge: bioOk,
      );
      await serviceOk.setPin('1234', enableBiometric: true);
      serviceOk.lockSession();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            privacyLockServiceProvider.overrideWithValue(serviceOk),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const PrivacyLockGate(
              showBackButton: false,
              autoTriggerBiometric: true,
              child: Text('绝密照片内容'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(bioOk.authCalls, 1);
      // 生物识别等待态绝不提前渲染 PIN 输入卡片或数字键盘
      expect(find.byKey(const ValueKey('privacy_unlock_card')), findsNothing);
      expect(find.byTooltip('确认解锁'), findsNothing);
      expect(find.text('绝密照片内容'), findsNothing);

      completerOk.complete(
        const BiometricAuthOutcome(status: BiometricAuthStatus.authenticated),
      );
      await tester.pumpAndSettle();

      expect(find.text('绝密照片内容'), findsOneWidget);
      expect(find.byKey(const ValueKey('privacy_unlock_card')), findsNothing);

      // 场景 2：用户取消或鉴权失败后平滑降级渲染 PIN 卡片，且不重复死循环触发
      final completerCancel = Completer<BiometricAuthOutcome>();
      final bioCancel = _FakeBiometricBridge(
        available: true,
        pendingAuthCompleter: completerCancel,
      );
      final serviceCancel = PrivacyLockService(
        storage: MemoryPrivacyLockStorage(),
        biometricBridge: bioCancel,
      );
      await serviceCancel.setPin('1234', enableBiometric: true);
      serviceCancel.lockSession();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            privacyLockServiceProvider.overrideWithValue(serviceCancel),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const PrivacyLockGate(
              showBackButton: false,
              autoTriggerBiometric: true,
              child: Text('绝密照片内容2'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(bioCancel.authCalls, 1);
      expect(find.byKey(const ValueKey('privacy_unlock_card')), findsNothing);

      completerCancel.complete(
        const BiometricAuthOutcome(status: BiometricAuthStatus.cancelled),
      );
      await tester.pumpAndSettle();

      expect(bioCancel.authCalls, 1);
      expect(find.byKey(const ValueKey('privacy_unlock_card')), findsOneWidget);
      expect(find.byTooltip('确认解锁'), findsOneWidget);
      expect(find.text('绝密照片内容2'), findsNothing);
    });

    testWidgets(
        'guardOpenExcludedAlbum invokes native biometric before PIN sheet and falls back cleanly',
        (tester) async {
      // 场景 1：生物识别通过直接放行，零 PIN 弹窗闪现
      final completerOk = Completer<BiometricAuthOutcome>();
      final bioOk = _FakeBiometricBridge(
        available: true,
        pendingAuthCompleter: completerOk,
      );
      final serviceOk = PrivacyLockService(
        storage: MemoryPrivacyLockStorage(),
        biometricBridge: bioOk,
      );
      await serviceOk.setPin('4321', enableBiometric: true);
      serviceOk.lockSession();

      var enteredCount = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            privacyLockServiceProvider.overrideWithValue(serviceOk),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () {
                    unawaited(
                      PrivacyLockHelper.guardOpenExcludedAlbum(
                        context,
                        ref,
                        () => enteredCount += 1,
                      ),
                    );
                  },
                  child: const Text('进入隐私相册'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('进入隐私相册'));
      await tester.pump();
      await tester.pump();

      expect(bioOk.authCalls, 1);
      expect(find.byKey(const ValueKey('privacy_unlock_card')), findsNothing);
      expect(enteredCount, 0);

      completerOk.complete(
        const BiometricAuthOutcome(status: BiometricAuthStatus.authenticated),
      );
      await tester.pumpAndSettle();

      expect(enteredCount, 1);
      expect(find.byKey(const ValueKey('privacy_unlock_card')), findsNothing);

      // 场景 2：用户取消生物识别后降级展示 PIN 弹窗，点击「取消」干净退出无死循环
      serviceOk.lockSession();
      bioOk.pendingAuthCompleter = null;
      bioOk.nextOutcome = const BiometricAuthOutcome(
        status: BiometricAuthStatus.cancelled,
      );

      await tester.tap(find.text('进入隐私相册'));
      await tester.pumpAndSettle();

      expect(bioOk.authCalls, 2);
      expect(find.byKey(const ValueKey('privacy_unlock_card')), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('privacy_unlock_card')), findsNothing);
      expect(bioOk.authCalls, 2);
      expect(enteredCount, 1);
    });

    testWidgets(
        'Forgot PIN reset sheet supports device auth and recovery code flows with one-time recovery dialog',
        (tester) async {
      final storage = MemoryPrivacyLockStorage();
      final bio = _FakeBiometricBridge(
        available: true,
        nextDeviceCredentialOutcome: const BiometricAuthOutcome(
          status: BiometricAuthStatus.authenticated,
        ),
      );
      final service = PrivacyLockService(
        storage: storage,
        biometricBridge: bio,
      );
      final initRes = await service.setupPin('1234', enableBiometric: false);
      final oldRecovery = initRes.recoveryCode!;
      service.lockSession();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            privacyLockServiceProvider.overrideWithValue(service),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const PrivacyLockGate(
              showBackButton: false,
              autoTriggerBiometric: false,
              child: Text('重置后解锁内容'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 从解锁卡片进入「忘记 PIN 码？」重置面板
      await tester.tap(find.byKey(const ValueKey('forgot_pin_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('reset_via_device_auth')), findsOneWidget);
      expect(find.text('推荐'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('reset_via_recovery_code')),
        findsOneWidget,
      );

      // 走恢复码重置流程重设新 PIN
      await tester.tap(find.byKey(const ValueKey('reset_via_recovery_code')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('recovery_code_input')),
        oldRecovery,
      );
      await tester.tap(find.byKey(const ValueKey('verify_recovery_code_btn')));
      await tester.pumpAndSettle();

      final pinFields = find.byType(TextField);
      expect(pinFields, findsNWidgets(2));
      await tester.enterText(pinFields.at(0), '6789');
      await tester.enterText(pinFields.at(1), '6789');
      await tester.tap(find.byKey(const ValueKey('confirm_recovery_reset_btn')));
      await tester.pumpAndSettle();

      // 弹出一次性新恢复码提示卡，展示新恢复码与提示文案
      expect(find.text('请妥善保存新恢复码'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('privacy_recovery_code_value')),
        findsOneWidget,
      );
      expect(
        find.textContaining('建议同时开启手机锁屏密码或生物识别'),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('confirm_saved_recovery_code_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.text('重置后解锁内容'), findsOneWidget);
      service.lockSession();
      expect((await service.verifyPin('6789')).isSuccess, isTrue);

      // 测试首次在 PrivacyLockSetupDialog 设置 PIN 后弹出一次性恢复码提示卡
      final freshService = PrivacyLockService(
        storage: MemoryPrivacyLockStorage(),
        biometricBridge: _FakeBiometricBridge(available: false),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            privacyLockServiceProvider.overrideWithValue(freshService),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showPrivacyLockSetupDialog(context),
                  child: const Text('打开锁设置'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开锁设置'));
      await tester.pumpAndSettle();

      final createFields = find.byType(TextField);
      expect(createFields, findsNWidgets(2));
      await tester.enterText(createFields.at(0), '2468');
      await tester.enterText(createFields.at(1), '2468');
      await tester.tap(find.text('开启隐私锁'));
      await tester.pumpAndSettle();

      expect(find.text('请妥善保存恢复码'), findsOneWidget);
      final codeText = tester
          .widget<SelectableText>(
            find.byKey(const ValueKey('privacy_recovery_code_value')),
          )
          .data!;
      expect(PrivacyLockService.isValidRecoveryCodeFormat(codeText), isTrue);
      await tester.tap(
        find.byKey(const ValueKey('confirm_saved_recovery_code_btn')),
      );
      await tester.pumpAndSettle();
      expect(freshService.isLockEnabled, isTrue);
    });

    testWidgets(
        'PrivacyLockGate, unlock modal sheet, reset sheet and setup dialog stay clear of bottom safe area and overflow-free across 4 viewports',
        (tester) async {
      final viewports = <({
        String name,
        Size size,
        double bottomPadding,
        double bottomInset,
      })>[
        (
          name: 'phone_portrait_safe_bar',
          size: const Size(360, 780),
          bottomPadding: 48,
          bottomInset: 0,
        ),
        (
          name: 'tablet_portrait',
          size: const Size(768, 1024),
          bottomPadding: 48,
          bottomInset: 0,
        ),
        (
          name: 'tablet_landscape_16_10',
          size: const Size(1280, 800),
          bottomPadding: 48,
          bottomInset: 0,
        ),
        (
          name: 'tablet_landscape_4_3',
          size: const Size(1024, 768),
          bottomPadding: 48,
          bottomInset: 0,
        ),
        (
          name: 'landscape_keyboard',
          size: const Size(844, 390),
          bottomPadding: 48,
          bottomInset: 180,
        ),
      ];

      for (final vp in viewports) {
        tester.view.physicalSize = vp.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final storage = MemoryPrivacyLockStorage();
        final service = PrivacyLockService(
          storage: storage,
          biometricBridge: _FakeBiometricBridge(available: false),
        );
        await service.setPin('5678', enableBiometric: false);
        service.lockSession();

        // 1. PrivacyLockGate 全屏门控：无溢出且卡片底部清晰避开 48px 系统导航栏
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey('gate_scope_${vp.name}'),
            overrides: [
              privacyLockServiceProvider.overrideWithValue(service),
            ],
            child: MaterialApp(
              key: ValueKey('gate_app_${vp.name}'),
              theme: AppTheme.dark(),
              home: MediaQuery(
                data: MediaQueryData(
                  size: vp.size,
                  padding: EdgeInsets.only(bottom: vp.bottomPadding),
                  viewPadding: EdgeInsets.only(bottom: vp.bottomPadding),
                  viewInsets: EdgeInsets.only(bottom: vp.bottomInset),
                ),
                child: const PrivacyLockGate(
                  autoTriggerBiometric: false,
                  child: Text('隐私内容'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'PrivacyLockGate overflowed on ${vp.name}',
        );
        if (vp.bottomInset == 0) {
          final gateCardRect = tester.getRect(
            find.byKey(const ValueKey('privacy_unlock_card')),
          );
          expect(
            gateCardRect.bottom,
            lessThanOrEqualTo(vp.size.height - vp.bottomPadding),
            reason:
                'PrivacyLockGate card overlapped bottom safe area on ${vp.name}',
          );
        }

        // 2. guardOpenExcludedAlbum 底部解锁弹窗：卡片底部严格高于 48px 系统导航栏，零重叠零溢出
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey('modal_scope_${vp.name}'),
            overrides: [
              privacyLockServiceProvider.overrideWithValue(service),
            ],
            child: MaterialApp(
              key: ValueKey('modal_app_${vp.name}'),
              theme: AppTheme.dark(),
              builder: (context, child) => MediaQuery(
                data: MediaQueryData(
                  size: vp.size,
                  padding: EdgeInsets.only(bottom: vp.bottomPadding),
                  viewPadding: EdgeInsets.only(bottom: vp.bottomPadding),
                  viewInsets: EdgeInsets.only(bottom: vp.bottomInset),
                ),
                child: child!,
              ),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => Center(
                    child: ElevatedButton(
                      onPressed: () {
                        unawaited(
                          PrivacyLockHelper.guardOpenExcludedAlbum(
                            context,
                            ref,
                            () {},
                          ),
                        );
                      },
                      child: const Text('打开弹窗'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('打开弹窗'));
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Unlock modal sheet overflowed on ${vp.name}',
        );
        final modalCardRect = tester.getRect(
          find.byKey(const ValueKey('privacy_unlock_card')),
        );
        final expectedBottomClearance = vp.bottomInset > vp.bottomPadding
            ? vp.bottomInset
            : vp.bottomPadding;
        expect(
          modalCardRect.bottom,
          lessThanOrEqualTo(vp.size.height - expectedBottomClearance),
          reason:
              'Unlock modal card overlapped bottom safe area/keyboard on ${vp.name}',
        );

        // 2b. 从解锁弹窗打开「忘记 PIN 码？」重置面板：同样避开底部安全区且零溢出
        await tester.ensureVisible(
          find.byKey(const ValueKey('forgot_pin_button')),
        );
        await tester.tap(find.byKey(const ValueKey('forgot_pin_button')));
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Reset sheet overflowed on ${vp.name}',
        );
        final resetCardRect = tester.getRect(
          find.byKey(const ValueKey('privacy_reset_sheet_card')),
        );
        expect(
          resetCardRect.bottom,
          lessThanOrEqualTo(vp.size.height - expectedBottomClearance),
          reason:
              'Reset sheet overlapped bottom safe area/keyboard on ${vp.name}',
        );

        // 3. PrivacyLockSetupDialog：4 视口与软键盘态零溢出
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey('setup_scope_${vp.name}'),
            overrides: [
              privacyLockServiceProvider.overrideWithValue(service),
            ],
            child: MaterialApp(
              key: ValueKey('setup_app_${vp.name}'),
              theme: AppTheme.light(),
              home: MediaQuery(
                data: MediaQueryData(
                  size: vp.size,
                  padding: EdgeInsets.only(bottom: vp.bottomPadding),
                  viewPadding: EdgeInsets.only(bottom: vp.bottomPadding),
                  viewInsets: EdgeInsets.only(bottom: vp.bottomInset),
                ),
                child: const Scaffold(
                  body: PrivacyLockSetupDialog(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'PrivacyLockSetupDialog overflowed on ${vp.name}',
        );
        expect(
          find.byKey(const ValueKey('setup_forgot_pin_button')),
          findsOneWidget,
        );
      }
    });

    test('InlineVideoController.captureCurrentFrame forwards channel call',
        () async {
      const testChannel = MethodChannel('test.starfolio/video_player_capture');
      final recordedCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(testChannel, (call) async {
        recordedCalls.add(call);
        if (call.method == 'create') {
          return <String, dynamic>{
            'textureId': 42,
            'width': 1920,
            'height': 1080,
            'rotationDegrees': 0,
            'durationMs': 15000,
            'isPlaying': false,
            'isMuted': false,
          };
        }
        if (call.method == 'captureCurrentFrame') {
          return <String, dynamic>{
            'ok': true,
            'savedPath': '/storage/emulated/0/Pictures/Starfolio/Frames/f1.jpg',
            'mediaStoreId': '98765',
            'displayName': 'f1.jpg',
            'positionMs': 4200,
            'width': 1920,
            'height': 1080,
            'error': null,
          };
        }
        return true;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(testChannel, null);
      });

      final controller = InlineVideoController(channel: testChannel);
      await controller.initialize(mediaStoreId: '100', autoPlay: false);
      final capture = await controller.captureCurrentFrame(positionMs: 4200);

      expect(capture.ok, isTrue);
      expect(capture.mediaStoreId, '98765');
      expect(
        capture.savedPath,
        '/storage/emulated/0/Pictures/Starfolio/Frames/f1.jpg',
      );
      expect(capture.positionMs, 4200);

      final captureCall =
          recordedCalls.firstWhere((c) => c.method == 'captureCurrentFrame');
      final args = captureCall.arguments as Map<dynamic, dynamic>;
      expect(args['playerId'], 42);
      expect(args['positionMs'], 4200);

      controller.dispose();
    });
  });
}
