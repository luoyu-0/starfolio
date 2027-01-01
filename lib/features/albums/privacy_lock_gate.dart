import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/privacy_lock_service.dart';
import '../../shared/widgets/app_toast.dart';
import '../../shared/widgets/liquid_glass.dart';

/// 计算悬浮弹窗底部安全避让高度：同时兼容系统导航栏（`padding`/`viewPadding`）与软键盘（`viewInsets`）。
double _computeModalBottomGap(BuildContext context, {double extraMargin = 16}) {
  final mq = MediaQuery.of(context);
  final systemBottom = math.max(mq.padding.bottom, mq.viewPadding.bottom);
  return math.max(mq.viewInsets.bottom, systemBottom) + extraMargin;
}

/// 安全弹出轻量提示（当宿主路由不含 `Scaffold` 时静默跳过，避免测试或极简容器抛断言）。
void _showPrivacyToast(BuildContext context, String message) {
  if (!context.mounted) return;
  try {
    showAppSnackBar(context, message);
  } catch (_) {
    // 宿主缺少 Scaffold 时静默忽略
  }
}

/// 隐私相册解锁辅助入口（供 `albums_page.dart` / `category_photos_page.dart` / `settings_page.dart` 轻量接入）。
abstract final class PrivacyLockHelper {
  static bool _preSheetGuardInFlight = false;

  /// 进入「隐私与排除」相册前的统一门控：
  /// - 若未开启隐私锁或当前会话已解锁，直接执行 [onUnlocked]；
  /// - 若用户已开启生物识别且设备支持，**直接先唤起系统原生生物识别/锁屏弹窗，不提前展示 PIN 卡片**；
  /// - 仅当生物识别不可用、验证失败或用户取消时，才平滑降级展示 PIN 输入弹窗（避免死循环）。
  static Future<bool> guardOpenExcludedAlbum(
    BuildContext context,
    WidgetRef ref,
    FutureOr<void> Function() onUnlocked,
  ) async {
    if (_preSheetGuardInFlight) return false;
    _preSheetGuardInFlight = true;

    String? initialNotice;
    var noticeIsError = false;
    var alreadyUnlocked = false;

    try {
      final notifier = ref.read(privacyLockStateProvider.notifier);
      final lockState = await notifier.refresh(forceReload: true);
      if (!context.mounted) return false;

      if (!lockState.requiresUnlock) {
        alreadyUnlocked = true;
      } else if (lockState.shouldPreferBiometric && !notifier.isInCooldown) {
        final outcome = await notifier.tryBiometricUnlock();
        if (!context.mounted) return false;
        if (outcome.isAuthenticated) {
          alreadyUnlocked = true;
        } else if (outcome.isCancelled) {
          initialNotice = '已取消系统快捷验证，可输入 PIN 码解锁或点击取消退出';
          noticeIsError = false;
        } else if (outcome.message.isNotEmpty) {
          initialNotice = outcome.message;
          noticeIsError = !outcome.isUnavailable;
        }
      }
    } finally {
      _preSheetGuardInFlight = false;
    }

    if (!context.mounted) return false;
    if (alreadyUnlocked) {
      await onUnlocked();
      return true;
    }

    final unlocked = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PrivacyUnlockModalSheet(
        initialNotice: initialNotice,
        noticeIsError: noticeIsError,
      ),
    );
    if (unlocked == true && context.mounted) {
      await onUnlocked();
      return true;
    }
    return false;
  }

  /// 打开隐私锁配置弹窗（首次设置 PIN / 修改 PIN / 开关快捷解锁 / 忘记 PIN / 关闭锁）。
  static Future<void> openSetupDialog(BuildContext context) {
    return showPrivacyLockSetupDialog(context);
  }
}

/// 打开隐私锁设置/修改/关闭对话框。
Future<void> showPrivacyLockSetupDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const PrivacyLockSetupDialog(),
  );
}

/// 打开「忘记 PIN 码？」液态玻璃重置面板。
/// 返回 `true` 表示已成功重置新 PIN 或关闭隐私锁。
Future<bool> showPrivacyLockResetSheet(BuildContext context) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _PrivacyLockResetSheet(),
  );
  return result == true;
}

/// 一次性恢复码保存提示卡（首次设置或重设 PIN 成功后仅展示一次）。
Future<void> showPrivacyRecoveryCodeDialog(
  BuildContext context, {
  required String recoveryCode,
  String title = '请妥善保存恢复码',
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PrivacyRecoveryCodeDialog(
      title: title,
      recoveryCode: recoveryCode,
    ),
  );
}

enum _GateUnlockPhase {
  idle,
  biometricPending,
  pinFallback,
}

/// 可复用的页面级隐私相册门控包装组件。
///
/// 当隐私锁已开启且当前会话未解锁时：
/// - 初始化前呈现中性加载态，防首帧闪现隐私图；
/// - 若已开启生物识别且设备支持，优先直接唤起系统原生弹窗，绝不提前露出 PIN 输入卡片；
/// - 仅在生物识别不可用、失败或用户取消后，平滑降级展示 PIN 输入卡片。
class PrivacyLockGate extends ConsumerStatefulWidget {
  const PrivacyLockGate({
    super.key,
    required this.child,
    this.title = '隐私与排除已上锁',
    this.subtitle = '输入 4~6 位本地 PIN 码以查看受保护照片',
    this.showBackButton = true,
    this.autoTriggerBiometric = true,
    this.lockOnBackground = false,
  });

  final Widget child;
  final String title;
  final String subtitle;
  final bool showBackButton;
  final bool autoTriggerBiometric;
  final bool lockOnBackground;

  @override
  ConsumerState<PrivacyLockGate> createState() => _PrivacyLockGateState();
}

class _PrivacyLockGateState extends ConsumerState<PrivacyLockGate>
    with WidgetsBindingObserver {
  _GateUnlockPhase _phase = _GateUnlockPhase.idle;
  bool _biometricAttempted = false;
  bool _biometricScheduled = false;
  int _lockGeneration = 0;
  String? _fallbackNotice;
  bool _fallbackNoticeIsError = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(privacyLockStateProvider.notifier).refresh());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.lockOnBackground && state == AppLifecycleState.paused) {
      ref.read(privacyLockStateProvider.notifier).lockSession();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _resetGateCycle() {
    if (_phase != _GateUnlockPhase.idle ||
        _biometricAttempted ||
        _biometricScheduled ||
        _fallbackNotice != null) {
      _lockGeneration += 1;
      _phase = _GateUnlockPhase.idle;
      _biometricAttempted = false;
      _biometricScheduled = false;
      _fallbackNotice = null;
      _fallbackNoticeIsError = false;
    }
  }

  void _scheduleAutoBiometric() {
    if (_biometricScheduled || _biometricAttempted) return;
    _biometricScheduled = true;
    final gen = _lockGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || gen != _lockGeneration) return;
      unawaited(_runAutoBiometric(gen));
    });
  }

  Future<void> _runAutoBiometric(int generation) async {
    if (!mounted || generation != _lockGeneration) return;
    _biometricAttempted = true;
    if (_phase != _GateUnlockPhase.biometricPending) {
      setState(() => _phase = _GateUnlockPhase.biometricPending);
    }

    final outcome = await ref
        .read(privacyLockStateProvider.notifier)
        .tryBiometricUnlock();
    if (!mounted || generation != _lockGeneration) return;

    if (outcome.isAuthenticated) {
      // Riverpod 状态已解锁，widget.child 会立即接管渲染
      return;
    }

    setState(() {
      _phase = _GateUnlockPhase.pinFallback;
      if (outcome.isCancelled) {
        _fallbackNotice = '已取消快捷验证，请输入 PIN 码解锁';
        _fallbackNoticeIsError = false;
      } else if (outcome.message.isNotEmpty) {
        _fallbackNotice = outcome.message;
        _fallbackNoticeIsError = !outcome.isUnavailable;
      } else {
        _fallbackNotice = null;
        _fallbackNoticeIsError = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final lockState = ref.watch(privacyLockStateProvider);
    final notifier = ref.read(privacyLockStateProvider.notifier);

    if (!lockState.initialized) {
      return const Scaffold(
        body: LiquidGlassBackground(
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (!lockState.requiresUnlock) {
      _resetGateCycle();
      return widget.child;
    }

    final shouldAutoBio = widget.autoTriggerBiometric &&
        lockState.shouldPreferBiometric &&
        !notifier.isInCooldown;

    if (!_biometricAttempted && shouldAutoBio) {
      _scheduleAutoBiometric();
      return _buildBiometricPendingScaffold(context);
    }
    if (_phase == _GateUnlockPhase.biometricPending) {
      return _buildBiometricPendingScaffold(context);
    }

    final mq = MediaQuery.of(context);
    final extraViewBottom = mq.viewInsets.bottom == 0
        ? math.max(0.0, mq.viewPadding.bottom - mq.padding.bottom)
        : 0.0;

    return Scaffold(
      body: LiquidGlassBackground(
        child: SafeArea(
          minimum: const EdgeInsets.only(bottom: 16),
          child: Column(
            children: [
              if (widget.showBackButton)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6, top: 4),
                    child: IconButton(
                      tooltip: '返回',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                  ),
                ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      12,
                      20,
                      16 + extraViewBottom,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 400),
                      child: GlassSurfaceCard(
                        key: const ValueKey('privacy_unlock_card'),
                        borderRadius: BorderRadius.circular(28),
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                        child: _PrivacyPinUnlockPanel(
                          title: widget.title,
                          subtitle: widget.subtitle,
                          initialNotice: _fallbackNotice,
                          initialNoticeIsError: _fallbackNoticeIsError,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBiometricPendingScaffold(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: LiquidGlassBackground(
        child: SafeArea(
          minimum: const EdgeInsets.only(bottom: 16),
          child: Column(
            children: [
              if (widget.showBackButton)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6, top: 4),
                    child: IconButton(
                      tooltip: '返回',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                  ),
                ),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.fingerprint_rounded,
                            size: 32,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '正在验证机主身份',
                          key: const ValueKey('privacy_biometric_pending_label'),
                          textAlign: TextAlign.center,
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '请在系统弹窗中完成指纹、面容或锁屏密码验证',
                          textAlign: TextAlign.center,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrivacyUnlockModalSheet extends StatelessWidget {
  const _PrivacyUnlockModalSheet({
    this.initialNotice,
    this.noticeIsError = false,
  });

  final String? initialNotice;
  final bool noticeIsError;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final leftSafe = math.max(mq.padding.left, mq.viewPadding.left);
    final rightSafe = math.max(mq.padding.right, mq.viewPadding.right);
    final bottomGap = _computeModalBottomGap(context, extraMargin: 16);

    return SafeArea(
      top: false,
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxHeight = math.max(
            120.0,
            math.min(
              mq.size.height * 0.88,
              constraints.maxHeight - bottomGap - 12.0,
            ),
          );
          return Padding(
            padding: EdgeInsets.fromLTRB(
              leftSafe + 12,
              12,
              rightSafe + 12,
              bottomGap,
            ),
            child: Align(
              alignment: Alignment.bottomCenter,
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 420,
                  maxHeight: maxHeight,
                ),
                child: LiquidGlassSurface(
                  key: const ValueKey('privacy_unlock_card'),
                  borderRadius: BorderRadius.circular(28),
                  blurSigma: 18,
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 36,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant
                                .withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                        _PrivacyPinUnlockPanel(
                          title: '解锁隐私与排除相册',
                          subtitle: '输入 4~6 位本地 PIN 码以继续访问',
                          initialNotice: initialNotice,
                          initialNoticeIsError: noticeIsError,
                          onUnlocked: () {
                            if (context.mounted) {
                              Navigator.of(context).pop(true);
                            }
                          },
                          onCancel: () {
                            if (context.mounted) {
                              Navigator.of(context).pop(false);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PrivacyPinUnlockPanel extends ConsumerStatefulWidget {
  const _PrivacyPinUnlockPanel({
    required this.title,
    required this.subtitle,
    this.initialNotice,
    this.initialNoticeIsError = false,
    this.onUnlocked,
    this.onCancel,
  });

  final String title;
  final String subtitle;
  final String? initialNotice;
  final bool initialNoticeIsError;
  final VoidCallback? onUnlocked;
  final VoidCallback? onCancel;

  @override
  ConsumerState<_PrivacyPinUnlockPanel> createState() =>
      _PrivacyPinUnlockPanelState();
}

class _PrivacyPinUnlockPanelState
    extends ConsumerState<_PrivacyPinUnlockPanel> {
  String _pin = '';
  String? _noticeText;
  bool _noticeIsError = false;
  bool _verifying = false;
  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;

  @override
  void initState() {
    super.initState();
    _noticeText = widget.initialNotice;
    _noticeIsError = widget.initialNoticeIsError;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncCooldownTicker();
    });
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    super.dispose();
  }

  void _syncCooldownTicker() {
    final lockState = ref.read(privacyLockStateProvider);
    final rem = lockState.remainingCooldownAt(DateTime.now());
    final secs = rem > Duration.zero ? (rem.inMilliseconds / 1000).ceil() : 0;
    if (secs != _cooldownSeconds) {
      setState(() => _cooldownSeconds = secs);
    }
    if (secs > 0) {
      _cooldownTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        final latest = ref
            .read(privacyLockStateProvider)
            .remainingCooldownAt(DateTime.now());
        final nextSecs =
            latest > Duration.zero ? (latest.inMilliseconds / 1000).ceil() : 0;
        if (nextSecs <= 0) {
          _cooldownTimer?.cancel();
          _cooldownTimer = null;
          setState(() {
            _cooldownSeconds = 0;
            _noticeText = null;
            _noticeIsError = false;
          });
        } else if (nextSecs != _cooldownSeconds) {
          setState(() => _cooldownSeconds = nextSecs);
        }
      });
    } else {
      _cooldownTimer?.cancel();
      _cooldownTimer = null;
    }
  }

  Future<void> _triggerBiometric() async {
    if (_verifying || _cooldownSeconds > 0) return;
    setState(() {
      _verifying = true;
      _noticeText = null;
      _noticeIsError = false;
    });
    try {
      final outcome = await ref
          .read(privacyLockStateProvider.notifier)
          .tryBiometricUnlock();
      if (!mounted) return;
      if (outcome.isAuthenticated) {
        widget.onUnlocked?.call();
      } else if (outcome.isCancelled) {
        setState(() {
          _noticeText = '已取消快捷验证，可继续输入 PIN 码';
          _noticeIsError = false;
        });
      } else if (outcome.message.isNotEmpty) {
        setState(() {
          _noticeText = outcome.message;
          _noticeIsError = !outcome.isUnavailable;
        });
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _openForgotPinSheet() async {
    if (_verifying) return;
    final resolved = await showPrivacyLockResetSheet(context);
    if (!mounted) return;
    if (resolved) {
      widget.onUnlocked?.call();
    } else {
      _syncCooldownTicker();
    }
  }

  void _appendDigit(String digit) {
    if (_verifying || _cooldownSeconds > 0) return;
    if (_pin.length >= PrivacyLockService.maxPinLength) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += digit;
      _noticeText = null;
      _noticeIsError = false;
    });
  }

  void _backspace() {
    if (_verifying || _pin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _noticeText = null;
      _noticeIsError = false;
    });
  }

  Future<void> _submitPin() async {
    if (_verifying || _cooldownSeconds > 0) return;
    if (_pin.length < PrivacyLockService.minPinLength) {
      setState(() {
        _noticeText = '请输入至少 4 位 PIN 码';
        _noticeIsError = true;
      });
      return;
    }
    setState(() {
      _verifying = true;
      _noticeText = null;
      _noticeIsError = false;
    });
    try {
      final res =
          await ref.read(privacyLockStateProvider.notifier).verifyPin(_pin);
      if (!mounted) return;
      if (res.isSuccess) {
        widget.onUnlocked?.call();
      } else {
        HapticFeedback.vibrate();
        setState(() {
          _pin = '';
          _noticeText = res.message;
          _noticeIsError = true;
        });
        _syncCooldownTicker();
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lockState = ref.watch(privacyLockStateProvider);
    final scheme = Theme.of(context).colorScheme;
    final showBioButton = lockState.shouldPreferBiometric;
    final isLockedOut = _cooldownSeconds > 0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          child: Icon(
            isLockedOut ? Icons.timer_outlined : Icons.lock_outline_rounded,
            size: 22,
            color: isLockedOut ? scheme.error : scheme.primary,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          widget.title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 3),
        Text(
          isLockedOut ? '试错次数过多，请 $_cooldownSeconds 秒后再试' : widget.subtitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: isLockedOut ? scheme.error : scheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 12),
        // PIN 位数指示点（支持 4~6 位）
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List<Widget>.generate(PrivacyLockService.maxPinLength, (i) {
            final filled = i < _pin.length;
            final isOptionalSlot = i >= PrivacyLockService.minPinLength;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              margin: const EdgeInsets.symmetric(horizontal: 6),
              width: filled ? 13 : 11,
              height: filled ? 13 : 11,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: filled ? scheme.primary : Colors.transparent,
                border: Border.all(
                  color: filled
                      ? scheme.primary
                      : scheme.outline.withValues(
                          alpha: isOptionalSlot ? 0.35 : 0.72,
                        ),
                  width: 1.6,
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 18,
          child: _noticeText != null && _noticeText!.isNotEmpty
              ? Text(
                  _noticeText!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: _noticeIsError
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                )
              : null,
        ),
        const SizedBox(height: 6),
        // 紧凑数字键盘（兼容手机竖屏与横屏小视口）
        _NumericPinPad(
          enabled: !_verifying && !isLockedOut,
          canSubmit: _pin.length >= PrivacyLockService.minPinLength,
          onDigit: _appendDigit,
          onBackspace: _backspace,
          onSubmit: _submitPin,
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 4,
          children: [
            if (showBioButton)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: (_verifying || isLockedOut) ? null : _triggerBiometric,
                icon: const Icon(Icons.fingerprint_rounded, size: 17),
                label: const Text('生物识别 / 锁屏解锁'),
              ),
            TextButton(
              key: const ValueKey('forgot_pin_button'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              onPressed: _verifying ? null : _openForgotPinSheet,
              child: const Text('忘记 PIN 码？'),
            ),
            if (widget.onCancel != null)
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: widget.onCancel,
                child: const Text('取消'),
              ),
          ],
        ),
      ],
    );
  }
}

class _NumericPinPad extends StatelessWidget {
  const _NumericPinPad({
    required this.enabled,
    required this.canSubmit,
    required this.onDigit,
    required this.onBackspace,
    required this.onSubmit,
  });

  final bool enabled;
  final bool canSubmit;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const rows = <List<String>>[
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['back', '0', 'ok'],
    ];

    Widget buildKey(String key) {
      if (key == 'back') {
        return _PadKeyButton(
          enabled: enabled,
          tooltip: '退格',
          onTap: onBackspace,
          child: const Icon(Icons.backspace_outlined, size: 20),
        );
      }
      if (key == 'ok') {
        return _PadKeyButton(
          enabled: enabled && canSubmit,
          tooltip: '确认解锁',
          highlighted: canSubmit && enabled,
          onTap: onSubmit,
          child: Icon(
            Icons.check_rounded,
            size: 22,
            color: (canSubmit && enabled)
                ? scheme.onPrimary
                : scheme.onSurfaceVariant.withValues(alpha: 0.45),
          ),
        );
      }
      return _PadKeyButton(
        enabled: enabled,
        onTap: () => onDigit(key),
        child: Text(
          key,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
      );
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 276),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var r = 0; r < rows.length; r++) ...[
            if (r > 0) const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [for (final key in rows[r]) buildKey(key)],
            ),
          ],
        ],
      ),
    );
  }
}

class _PadKeyButton extends StatelessWidget {
  const _PadKeyButton({
    required this.enabled,
    required this.onTap,
    required this.child,
    this.tooltip,
    this.highlighted = false,
  });

  final bool enabled;
  final VoidCallback onTap;
  final Widget child;
  final String? tooltip;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = highlighted
        ? scheme.primary
        : scheme.surfaceContainerHighest.withValues(alpha: enabled ? 0.65 : 0.30);

    final button = Material(
      color: bg,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: enabled ? onTap : null,
        child: SizedBox(
          width: 60,
          height: 50,
          child: Center(child: child),
        ),
      ),
    );

    if (tooltip != null) {
      return Tooltip(message: tooltip!, child: button);
    }
    return button;
  }
}

enum _ResetStep {
  chooseMethod,
  deviceAuthAction,
  recoveryVerify,
  recoveryAction,
}

enum _ResetAction {
  resetPin,
  disableLock,
}

/// 简洁液态玻璃「忘记 PIN 码？」重置面板：
/// - 优先推荐系统生物识别 / 锁屏密码验证重置（方案 1）；
/// - 同时提供一次性恢复码重置兜底（适用未设手机锁屏的设备）；
/// - 验证通过后支持二选一：「重新设置新 PIN」或「关闭隐私相册锁」。
class _PrivacyLockResetSheet extends ConsumerStatefulWidget {
  const _PrivacyLockResetSheet();

  @override
  ConsumerState<_PrivacyLockResetSheet> createState() =>
      _PrivacyLockResetSheetState();
}

class _PrivacyLockResetSheetState
    extends ConsumerState<_PrivacyLockResetSheet> {
  final _recoveryController = TextEditingController();
  final _newPinController = TextEditingController();
  final _confirmPinController = TextEditingController();

  _ResetStep _step = _ResetStep.chooseMethod;
  _ResetAction _action = _ResetAction.resetPin;
  String _verifiedRecoveryCode = '';
  bool _busy = false;
  String? _errorText;
  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await ref
          .read(privacyLockStateProvider.notifier)
          .refresh(forceReload: true);
      if (!mounted) return;
      _syncCooldownTicker();
    });
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    _recoveryController.dispose();
    _newPinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  void _syncCooldownTicker() {
    final lockState = ref.read(privacyLockStateProvider);
    final rem = lockState.remainingCooldownAt(DateTime.now());
    final secs = rem > Duration.zero ? (rem.inMilliseconds / 1000).ceil() : 0;
    if (secs != _cooldownSeconds) {
      setState(() => _cooldownSeconds = secs);
    }
    if (secs > 0) {
      _cooldownTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        final latest = ref
            .read(privacyLockStateProvider)
            .remainingCooldownAt(DateTime.now());
        final nextSecs =
            latest > Duration.zero ? (latest.inMilliseconds / 1000).ceil() : 0;
        if (nextSecs <= 0) {
          _cooldownTimer?.cancel();
          _cooldownTimer = null;
          setState(() {
            _cooldownSeconds = 0;
            _errorText = null;
          });
        } else if (nextSecs != _cooldownSeconds) {
          setState(() => _cooldownSeconds = nextSecs);
        }
      });
    } else {
      _cooldownTimer?.cancel();
      _cooldownTimer = null;
    }
  }

  void _goToStep(_ResetStep next) {
    setState(() {
      _step = next;
      _errorText = null;
    });
    if (next == _ResetStep.recoveryVerify) {
      _syncCooldownTicker();
    }
  }

  bool _validateNewPinInputs() {
    final pin = _newPinController.text.trim();
    final confirm = _confirmPinController.text.trim();
    if (!PrivacyLockService.isValidPinFormat(pin)) {
      setState(() => _errorText = '新 PIN 码需为 4~6 位纯数字');
      return false;
    }
    if (pin != confirm) {
      setState(() => _errorText = '两次输入的新 PIN 码不一致');
      return false;
    }
    return true;
  }

  Future<void> _submitDeviceAuthAction() async {
    if (_busy) return;
    if (_action == _ResetAction.resetPin && !_validateNewPinInputs()) return;

    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final notifier = ref.read(privacyLockStateProvider.notifier);
      final PinVerifyResult res;
      if (_action == _ResetAction.resetPin) {
        res = await notifier.resetPinWithDeviceAuth(
          _newPinController.text.trim(),
        );
      } else {
        res = await notifier.disablePinWithDeviceAuth();
      }
      if (!mounted) return;
      if (res.isSuccess) {
        await _finishWithSuccess(res);
      } else {
        setState(() => _errorText = res.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitVerifyRecoveryCode() async {
    if (_busy || _cooldownSeconds > 0) return;
    final raw = _recoveryController.text.trim();
    if (!PrivacyLockService.isValidRecoveryCodeFormat(raw)) {
      setState(() => _errorText = '请输入有效的恢复码（格式如 SF-XXXX-XXXX）');
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final res = await ref
          .read(privacyLockStateProvider.notifier)
          .verifyRecoveryCode(raw);
      if (!mounted) return;
      if (res.isSuccess) {
        setState(() {
          _verifiedRecoveryCode =
              PrivacyLockService.normalizeRecoveryCode(raw);
          _step = _ResetStep.recoveryAction;
          _errorText = null;
        });
      } else {
        setState(() => _errorText = res.message);
        _syncCooldownTicker();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitRecoveryAction() async {
    if (_busy) return;
    if (_action == _ResetAction.resetPin && !_validateNewPinInputs()) return;

    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final notifier = ref.read(privacyLockStateProvider.notifier);
      final PinVerifyResult res;
      if (_action == _ResetAction.resetPin) {
        res = await notifier.resetPinWithRecoveryCode(
          _verifiedRecoveryCode,
          _newPinController.text.trim(),
        );
      } else {
        res = await notifier.disablePinWithRecoveryCode(_verifiedRecoveryCode);
      }
      if (!mounted) return;
      if (res.isSuccess) {
        await _finishWithSuccess(res);
      } else {
        setState(() => _errorText = res.message);
        _syncCooldownTicker();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finishWithSuccess(PinVerifyResult res) async {
    final code = res.recoveryCode;
    if (code != null && code.isNotEmpty) {
      await showPrivacyRecoveryCodeDialog(
        context,
        recoveryCode: code,
        title: '请妥善保存新恢复码',
      );
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
    _showPrivacyToast(context, res.message);
  }

  Widget _buildPinInputField({
    required TextEditingController controller,
    required String label,
    bool autofocus = false,
  }) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      obscureText: true,
      keyboardType: TextInputType.number,
      maxLength: PrivacyLockService.maxPinLength,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(
        labelText: label,
        hintText: '4~6 位数字',
        counterText: '',
        border: const OutlineInputBorder(),
      ),
    );
  }

  Widget _buildActionSelector(ColorScheme scheme) {
    return SegmentedButton<_ResetAction>(
      segments: const [
        ButtonSegment<_ResetAction>(
          value: _ResetAction.resetPin,
          icon: Icon(Icons.password_rounded, size: 16),
          label: Text('重新设置新 PIN'),
        ),
        ButtonSegment<_ResetAction>(
          value: _ResetAction.disableLock,
          icon: Icon(Icons.lock_open_rounded, size: 16),
          label: Text('关闭隐私相册锁'),
        ),
      ],
      selected: <_ResetAction>{_action},
      onSelectionChanged: _busy
          ? null
          : (selection) {
              setState(() {
                _action = selection.first;
                _errorText = null;
              });
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final lockState = ref.watch(privacyLockStateProvider);
    final scheme = Theme.of(context).colorScheme;
    final mq = MediaQuery.of(context);
    final leftSafe = math.max(mq.padding.left, mq.viewPadding.left);
    final rightSafe = math.max(mq.padding.right, mq.viewPadding.right);
    final bottomGap = _computeModalBottomGap(context, extraMargin: 16);

    return SafeArea(
      top: false,
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxHeight = math.max(
            160.0,
            math.min(
              mq.size.height * 0.88,
              constraints.maxHeight - bottomGap - 12.0,
            ),
          );
          return Padding(
            padding: EdgeInsets.fromLTRB(
              leftSafe + 12,
              12,
              rightSafe + 12,
              bottomGap,
            ),
            child: Align(
              alignment: Alignment.bottomCenter,
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 440,
                  maxHeight: maxHeight,
                ),
                child: LiquidGlassSurface(
                  key: const ValueKey('privacy_reset_sheet_card'),
                  borderRadius: BorderRadius.circular(28),
                  blurSigma: 18,
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 36,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: scheme.onSurfaceVariant
                                  .withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                        _buildHeader(context, scheme),
                        const SizedBox(height: 14),
                        if (_step == _ResetStep.chooseMethod)
                          _buildChooseMethodStep(context, lockState, scheme)
                        else if (_step == _ResetStep.deviceAuthAction)
                          _buildDeviceAuthStep(context, scheme)
                        else if (_step == _ResetStep.recoveryVerify)
                          _buildRecoveryVerifyStep(context, lockState, scheme)
                        else
                          _buildRecoveryActionStep(context, scheme),
                        if (_errorText != null && _errorText!.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            _errorText!,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.error,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader(BuildContext context, ColorScheme scheme) {
    final canGoBack = _step != _ResetStep.chooseMethod;
    String title;
    switch (_step) {
      case _ResetStep.chooseMethod:
        title = '忘记 PIN 码？';
        break;
      case _ResetStep.deviceAuthAction:
        title = '手机生物识别 / 锁屏验证重置';
        break;
      case _ResetStep.recoveryVerify:
        title = '使用恢复码重置';
        break;
      case _ResetStep.recoveryAction:
        title = '选择重置方式';
        break;
    }

    return Row(
      children: [
        if (canGoBack)
          IconButton(
            tooltip: '返回上一步',
            onPressed: _busy
                ? null
                : () => _goToStep(
                      _step == _ResetStep.recoveryAction
                          ? _ResetStep.recoveryVerify
                          : _ResetStep.chooseMethod,
                    ),
            icon: const Icon(Icons.arrow_back_rounded, size: 20),
            visualDensity: VisualDensity.compact,
          )
        else
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Icon(
              Icons.lock_reset_rounded,
              color: scheme.primary,
              size: 24,
            ),
          ),
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
        ),
        IconButton(
          tooltip: '关闭',
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          icon: const Icon(Icons.close_rounded, size: 20),
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }

  Widget _buildChooseMethodStep(
    BuildContext context,
    PrivacyLockState lockState,
    ColorScheme scheme,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '通过机主身份或一次性恢复码验证后，可重新设置新 PIN 或关闭隐私相册锁。',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 14),
        if (lockState.canUseBiometrics) ...[
          Material(
            color: scheme.primaryContainer.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              key: const ValueKey('reset_via_device_auth'),
              borderRadius: BorderRadius.circular(18),
              onTap: _busy ? null : () => _goToStep(_ResetStep.deviceAuthAction),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.fingerprint_rounded,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '使用手机指纹 / 锁屏密码验证重置',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  '推荐',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '调用系统安全验证确认机主身份，无需记住旧 PIN',
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: scheme.primary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              '当前设备未开启手机锁屏密码或生物识别，请使用下方恢复码兜底重置。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        OutlinedButton.icon(
          key: const ValueKey('reset_via_recovery_code'),
          onPressed: _busy ? null : () => _goToStep(_ResetStep.recoveryVerify),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          icon: const Icon(Icons.key_rounded, size: 18),
          label: const Text('使用恢复码重置'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
      ],
    );
  }

  Widget _buildDeviceAuthStep(BuildContext context, ColorScheme scheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '选择操作并点击下方按钮后，将唤起系统指纹 / 锁屏密码弹窗验证机主身份。',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 12),
        _buildActionSelector(scheme),
        const SizedBox(height: 14),
        if (_action == _ResetAction.resetPin) ...[
          _buildPinInputField(
            controller: _newPinController,
            label: '新 PIN 码',
            autofocus: true,
          ),
          const SizedBox(height: 10),
          _buildPinInputField(
            controller: _confirmPinController,
            label: '确认新 PIN 码',
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const ValueKey('confirm_device_auth_reset_btn'),
            onPressed: _busy ? null : _submitDeviceAuthAction,
            icon: const Icon(Icons.verified_user_outlined, size: 18),
            label: const Text('验证机主身份并重设 PIN'),
          ),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.errorContainer.withValues(alpha: 0.40),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              '验证通过后将关闭隐私相册本地锁，后续进入「隐私与排除」不再要求输入 PIN 码。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onErrorContainer,
                  ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const ValueKey('confirm_device_auth_disable_btn'),
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: _busy ? null : _submitDeviceAuthAction,
            icon: const Icon(Icons.lock_open_rounded, size: 18),
            label: const Text('验证机主身份并关闭隐私锁'),
          ),
        ],
      ],
    );
  }

  Widget _buildRecoveryVerifyStep(
    BuildContext context,
    PrivacyLockState lockState,
    ColorScheme scheme,
  ) {
    final isLockedOut = _cooldownSeconds > 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          lockState.hasRecoveryCode
              ? '请输入首次设置或上次重置隐私锁时保存的一次性恢复码（格式 SF-XXXX-XXXX）。'
              : '当前隐私锁尚未生成恢复码，请返回使用手机生物识别或锁屏密码重置。',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: isLockedOut ? scheme.error : scheme.onSurfaceVariant,
              ),
        ),
        if (isLockedOut) ...[
          const SizedBox(height: 8),
          Text(
            '试错次数过多，请 $_cooldownSeconds 秒后再试',
            style: TextStyle(
              fontSize: 12.5,
              color: scheme.error,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('recovery_code_input'),
          controller: _recoveryController,
          enabled: !_busy && !isLockedOut && lockState.hasRecoveryCode,
          autofocus: lockState.hasRecoveryCode,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: '一次性恢复码',
            hintText: 'SF-XXXX-XXXX',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton(
          key: const ValueKey('verify_recovery_code_btn'),
          onPressed: (_busy || isLockedOut || !lockState.hasRecoveryCode)
              ? null
              : _submitVerifyRecoveryCode,
          child: const Text('验证恢复码'),
        ),
      ],
    );
  }

  Widget _buildRecoveryActionStep(BuildContext context, ColorScheme scheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.primaryContainer.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(Icons.check_circle_outline_rounded,
                  size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '恢复码验证通过，请选择重新设置新 PIN 或关闭隐私锁',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w500,
                      ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _buildActionSelector(scheme),
        const SizedBox(height: 14),
        if (_action == _ResetAction.resetPin) ...[
          _buildPinInputField(
            controller: _newPinController,
            label: '新 PIN 码',
            autofocus: true,
          ),
          const SizedBox(height: 10),
          _buildPinInputField(
            controller: _confirmPinController,
            label: '确认新 PIN 码',
          ),
          const SizedBox(height: 14),
          FilledButton(
            key: const ValueKey('confirm_recovery_reset_btn'),
            onPressed: _busy ? null : _submitRecoveryAction,
            child: const Text('保存新 PIN 并轮换恢复码'),
          ),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.errorContainer.withValues(alpha: 0.40),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              '确认后将清除本地隐私锁及恢复码，访问「隐私与排除」不再要求输入 PIN 码。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onErrorContainer,
                  ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            key: const ValueKey('confirm_recovery_disable_btn'),
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: _busy ? null : _submitRecoveryAction,
            child: const Text('确认关闭隐私相册锁'),
          ),
        ],
      ],
    );
  }
}

class _PrivacyRecoveryCodeDialog extends StatefulWidget {
  const _PrivacyRecoveryCodeDialog({
    required this.title,
    required this.recoveryCode,
  });

  final String title;
  final String recoveryCode;

  @override
  State<_PrivacyRecoveryCodeDialog> createState() =>
      _PrivacyRecoveryCodeDialogState();
}

class _PrivacyRecoveryCodeDialogState
    extends State<_PrivacyRecoveryCodeDialog> {
  bool _copied = false;

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: widget.recoveryCode));
    if (!mounted) return;
    setState(() => _copied = true);
    _showPrivacyToast(context, '恢复码已复制到剪贴板');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.key_rounded, color: scheme.primary, size: 22),
          const SizedBox(width: 8),
          Expanded(child: Text(widget.title)),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '此恢复码仅展示一次，不会以明文保存在设备中，请立即复制或抄录妥善保存。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 14),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.35),
                  ),
                ),
                child: SelectableText(
                  widget.recoveryCode,
                  key: const ValueKey('privacy_recovery_code_value'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.6,
                        fontFamily: 'monospace',
                      ),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('copy_recovery_code_btn'),
                onPressed: _copyCode,
                icon: Icon(
                  _copied ? Icons.check_rounded : Icons.copy_rounded,
                  size: 18,
                ),
                label: Text(_copied ? '已复制恢复码' : '一键复制恢复码'),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '建议同时开启手机锁屏密码或生物识别，便于随时重置 PIN。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          key: const ValueKey('confirm_saved_recovery_code_btn'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('我已保存'),
        ),
      ],
    );
  }
}

enum _SetupMode { overview, create, change, disable }

/// 隐私锁管理弹窗：支持首次设置 4~6 位 PIN、修改 PIN、开关生物识别快捷解锁、忘记 PIN 重置与关闭锁。
class PrivacyLockSetupDialog extends ConsumerStatefulWidget {
  const PrivacyLockSetupDialog({super.key});

  @override
  ConsumerState<PrivacyLockSetupDialog> createState() =>
      _PrivacyLockSetupDialogState();
}

class _PrivacyLockSetupDialogState
    extends ConsumerState<PrivacyLockSetupDialog> {
  final _oldPinController = TextEditingController();
  final _newPinController = TextEditingController();
  final _confirmPinController = TextEditingController();

  _SetupMode _mode = _SetupMode.overview;
  bool _enableBiometricDraft = true;
  bool _busy = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final lockState = await ref
          .read(privacyLockStateProvider.notifier)
          .refresh(forceReload: true);
      if (!mounted) return;
      setState(() {
        _mode =
            lockState.isLockEnabled ? _SetupMode.overview : _SetupMode.create;
        _enableBiometricDraft = lockState.biometricAvailable
            ? (lockState.isLockEnabled ? lockState.biometricEnabled : true)
            : false;
      });
    });
  }

  @override
  void dispose() {
    _oldPinController.dispose();
    _newPinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  void _switchMode(_SetupMode next) {
    _oldPinController.clear();
    _newPinController.clear();
    _confirmPinController.clear();
    setState(() {
      _mode = next;
      _errorText = null;
    });
  }

  Future<void> _openForgotPinFromSetup() async {
    if (_busy) return;
    final resolved = await showPrivacyLockResetSheet(context);
    if (!mounted) return;
    if (resolved) {
      final latest = await ref
          .read(privacyLockStateProvider.notifier)
          .refresh(forceReload: true);
      if (!mounted) return;
      if (!latest.isLockEnabled) {
        Navigator.of(context).pop();
      } else {
        _switchMode(_SetupMode.overview);
      }
    }
  }

  Future<void> _submitCreate() async {
    final pin = _newPinController.text.trim();
    final confirm = _confirmPinController.text.trim();
    if (!PrivacyLockService.isValidPinFormat(pin)) {
      setState(() => _errorText = '请输入 4~6 位纯数字 PIN 码');
      return;
    }
    if (pin != confirm) {
      setState(() => _errorText = '两次输入的 PIN 码不一致');
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final res = await ref.read(privacyLockStateProvider.notifier).setPin(
            pin,
            enableBiometric: _enableBiometricDraft,
          );
      if (!mounted) return;
      if (res.isSuccess) {
        final code = res.recoveryCode;
        if (code != null && code.isNotEmpty) {
          await showPrivacyRecoveryCodeDialog(
            context,
            recoveryCode: code,
            title: '请妥善保存恢复码',
          );
        }
        if (!mounted) return;
        Navigator.of(context).pop();
        _showPrivacyToast(context, res.message);
      } else {
        setState(() => _errorText = res.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitChange() async {
    final oldPin = _oldPinController.text.trim();
    final newPin = _newPinController.text.trim();
    final confirm = _confirmPinController.text.trim();
    if (!PrivacyLockService.isValidPinFormat(oldPin)) {
      setState(() => _errorText = '请输入当前的 4~6 位 PIN 码');
      return;
    }
    if (!PrivacyLockService.isValidPinFormat(newPin)) {
      setState(() => _errorText = '新 PIN 码需为 4~6 位纯数字');
      return;
    }
    if (newPin != confirm) {
      setState(() => _errorText = '两次输入的新 PIN 码不一致');
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final res = await ref.read(privacyLockStateProvider.notifier).changePin(
            oldPin: oldPin,
            newPin: newPin,
          );
      if (!mounted) return;
      if (res.isSuccess) {
        final code = res.recoveryCode;
        if (code != null && code.isNotEmpty) {
          await showPrivacyRecoveryCodeDialog(
            context,
            recoveryCode: code,
            title: '请妥善保存恢复码',
          );
        }
        if (!mounted) return;
        Navigator.of(context).pop();
        _showPrivacyToast(context, res.message);
      } else {
        setState(() => _errorText = res.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitDisable() async {
    final oldPin = _oldPinController.text.trim();
    if (!PrivacyLockService.isValidPinFormat(oldPin)) {
      setState(() => _errorText = '请输入当前的 4~6 位 PIN 码以关闭锁');
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final res =
          await ref.read(privacyLockStateProvider.notifier).disablePin(oldPin);
      if (!mounted) return;
      if (res.isSuccess) {
        Navigator.of(context).pop();
        _showPrivacyToast(context, res.message);
      } else {
        setState(() => _errorText = res.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _buildPinField({
    required TextEditingController controller,
    required String label,
    bool autofocus = false,
  }) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      obscureText: true,
      keyboardType: TextInputType.number,
      maxLength: PrivacyLockService.maxPinLength,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(
        labelText: label,
        hintText: '4~6 位数字',
        counterText: '',
        border: const OutlineInputBorder(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lockState = ref.watch(privacyLockStateProvider);
    final scheme = Theme.of(context).colorScheme;

    String title;
    switch (_mode) {
      case _SetupMode.overview:
        title = '隐私相册本地锁';
        break;
      case _SetupMode.create:
        title = '设置隐私锁 PIN 码';
        break;
      case _SetupMode.change:
        title = '修改隐私锁 PIN 码';
        break;
      case _SetupMode.disable:
        title = '关闭隐私相册本地锁';
        break;
    }

    return AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_mode == _SetupMode.overview) ...[
                Text(
                  '已保护「隐私与排除」相册，重启应用或手动上锁后需验证 PIN 码方可查看。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 12),
                if (lockState.biometricAvailable)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('允许生物识别 / 系统锁屏快捷解锁'),
                    subtitle: const Text('取消或不可用时自动回退 PIN 码'),
                    value: lockState.biometricEnabled,
                    onChanged: _busy
                        ? null
                        : (val) async {
                            await ref
                                .read(privacyLockStateProvider.notifier)
                                .setBiometricEnabled(val);
                          },
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed:
                      _busy ? null : () => _switchMode(_SetupMode.change),
                  icon: const Icon(Icons.password_rounded, size: 18),
                  label: const Text('修改 PIN 码'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('setup_forgot_pin_button'),
                  onPressed: _busy ? null : _openForgotPinFromSetup,
                  icon: const Icon(Icons.lock_reset_rounded, size: 18),
                  label: const Text('忘记 PIN 码？'),
                ),
                const SizedBox(height: 8),
                if (lockState.isSessionUnlocked) ...[
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () {
                            ref
                                .read(privacyLockStateProvider.notifier)
                                .lockSession();
                            Navigator.of(context).pop();
                            _showPrivacyToast(context, '已立即重新上锁');
                          },
                    icon: const Icon(Icons.lock_clock_outlined, size: 18),
                    label: const Text('立即重新上锁'),
                  ),
                  const SizedBox(height: 8),
                ],
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: scheme.error),
                  onPressed:
                      _busy ? null : () => _switchMode(_SetupMode.disable),
                  icon: const Icon(Icons.lock_open_rounded, size: 18),
                  label: const Text('关闭隐私锁'),
                ),
              ] else if (_mode == _SetupMode.create) ...[
                Text(
                  'PIN 码仅在本地加盐哈希保存，不会上传任何云端。开启后将生成一次性恢复码以备重置使用。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 12),
                _buildPinField(
                  controller: _newPinController,
                  label: '设置 PIN 码',
                  autofocus: true,
                ),
                const SizedBox(height: 10),
                _buildPinField(
                  controller: _confirmPinController,
                  label: '再次确认 PIN 码',
                ),
                if (lockState.biometricAvailable) ...[
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('启用生物识别 / 系统锁屏快捷解锁'),
                    value: _enableBiometricDraft,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _enableBiometricDraft = v),
                  ),
                ],
              ] else if (_mode == _SetupMode.change) ...[
                _buildPinField(
                  controller: _oldPinController,
                  label: '当前 PIN 码',
                  autofocus: true,
                ),
                const SizedBox(height: 10),
                _buildPinField(
                  controller: _newPinController,
                  label: '新 PIN 码',
                ),
                const SizedBox(height: 10),
                _buildPinField(
                  controller: _confirmPinController,
                  label: '确认新 PIN 码',
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _busy ? null : _openForgotPinFromSetup,
                    child: const Text('忘记 PIN 码？'),
                  ),
                ),
              ] else if (_mode == _SetupMode.disable) ...[
                Text(
                  '关闭后访问「隐私与排除」相册将不再需要输入 PIN 码。请输入当前 PIN 码确认。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 12),
                _buildPinField(
                  controller: _oldPinController,
                  label: '当前 PIN 码',
                  autofocus: true,
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _busy ? null : _openForgotPinFromSetup,
                    child: const Text('忘记 PIN 码？'),
                  ),
                ),
              ],
              if (_errorText != null && _errorText!.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  _errorText!,
                  style: TextStyle(fontSize: 12.5, color: scheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (_mode == _SetupMode.change || _mode == _SetupMode.disable)
          TextButton(
            onPressed: _busy ? null : () => _switchMode(_SetupMode.overview),
            child: const Text('返回'),
          )
        else
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: Text(_mode == _SetupMode.overview ? '完成' : '取消'),
          ),
        if (_mode == _SetupMode.create)
          FilledButton(
            onPressed: _busy ? null : _submitCreate,
            child: const Text('开启隐私锁'),
          )
        else if (_mode == _SetupMode.change)
          FilledButton(
            onPressed: _busy ? null : _submitChange,
            child: const Text('保存新 PIN'),
          )
        else if (_mode == _SetupMode.disable)
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: _busy ? null : _submitDisable,
            child: const Text('确认关闭'),
          ),
      ],
    );
  }
}
