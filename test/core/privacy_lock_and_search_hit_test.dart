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
  });

  bool available;
  BiometricAuthOutcome nextOutcome;
  int authCalls = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<BiometricAuthOutcome> authenticate({
    required String title,
    required String subtitle,
    required String negativeButtonText,
  }) async {
    authCalls += 1;
    return nextOutcome;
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
        'PrivacyLockGate and PrivacyLockSetupDialog stay overflow-free across viewports and landscape keyboard',
        (tester) async {
      final viewports = <({String name, Size size, double bottomInset})>[
        (name: 'phone_portrait', size: const Size(360, 780), bottomInset: 0),
        (name: 'tablet_portrait', size: const Size(768, 1024), bottomInset: 0),
        (
          name: 'tablet_landscape_16_10',
          size: const Size(1280, 800),
          bottomInset: 0,
        ),
        (
          name: 'tablet_landscape_4_3',
          size: const Size(1024, 768),
          bottomInset: 0,
        ),
        (
          name: 'landscape_keyboard',
          size: const Size(844, 390),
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
          biometricBridge: _FakeBiometricBridge(available: true),
        );
        await service.setPin('5678', enableBiometric: true);
        service.lockSession();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              privacyLockServiceProvider.overrideWithValue(service),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: MediaQuery(
                data: MediaQueryData(
                  size: vp.size,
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

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              privacyLockServiceProvider.overrideWithValue(service),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: MediaQuery(
                data: MediaQueryData(
                  size: vp.size,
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
