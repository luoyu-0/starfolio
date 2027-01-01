import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/privacy_lock_service.dart';
import '../../shared/widgets/app_toast.dart';
import '../../shared/widgets/liquid_glass.dart';

/// 隐私相册解锁辅助入口（供 `albums_page.dart` / `category_photos_page.dart` / `settings_page.dart` 轻量接入）。
abstract final class PrivacyLockHelper {
  /// 进入「隐私与排除」相册前的统一门控：
  /// - 若未开启隐私锁或当前会话已解锁，直接执行 [onUnlocked]；
  /// - 否则弹出解锁验证弹窗（支持生物识别/设备锁快捷解锁与 PIN 回退），通过后再执行 [onUnlocked]。
  static Future<bool> guardOpenExcludedAlbum(
    BuildContext context,
    WidgetRef ref,
    FutureOr<void> Function() onUnlocked,
  ) async {
    final notifier = ref.read(privacyLockStateProvider.notifier);
    final lockState = await notifier.refresh();
    if (!context.mounted) return false;

    if (!lockState.requiresUnlock) {
      await onUnlocked();
      return true;
    }

    final unlocked = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _PrivacyUnlockModalSheet(),
    );
    if (unlocked == true && context.mounted) {
      await onUnlocked();
      return true;
    }
    return false;
  }

  /// 打开隐私锁配置弹窗（首次设置 PIN / 修改 PIN / 开关快捷解锁 / 关闭锁）。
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

/// 可复用的页面级隐私相册门控包装组件。
///
/// 当隐私锁已开启且当前会话未解锁时，以液态玻璃锁屏遮罩保护 [child]（初始化前呈现中性加载态，防首帧闪现隐私图）。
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

  @override
  Widget build(BuildContext context) {
    final lockState = ref.watch(privacyLockStateProvider);
    if (!lockState.initialized) {
      return const Scaffold(
        body: LiquidGlassBackground(
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (!lockState.requiresUnlock) {
      return widget.child;
    }

    return Scaffold(
      body: LiquidGlassBackground(
        child: SafeArea(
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 400),
                      child: GlassSurfaceCard(
                        borderRadius: BorderRadius.circular(28),
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                        child: _PrivacyPinUnlockPanel(
                          title: widget.title,
                          subtitle: widget.subtitle,
                          autoTriggerBiometric: widget.autoTriggerBiometric,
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
}

class _PrivacyUnlockModalSheet extends StatelessWidget {
  const _PrivacyUnlockModalSheet();

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        12,
        12,
        MediaQuery.viewInsetsOf(context).bottom + 12,
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 420,
            maxHeight: maxHeight,
          ),
          child: LiquidGlassSurface(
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
                    autoTriggerBiometric: true,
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
  }
}

class _PrivacyPinUnlockPanel extends ConsumerStatefulWidget {
  const _PrivacyPinUnlockPanel({
    required this.title,
    required this.subtitle,
    this.autoTriggerBiometric = true,
    this.onUnlocked,
    this.onCancel,
  });

  final String title;
  final String subtitle;
  final bool autoTriggerBiometric;
  final VoidCallback? onUnlocked;
  final VoidCallback? onCancel;

  @override
  ConsumerState<_PrivacyPinUnlockPanel> createState() =>
      _PrivacyPinUnlockPanelState();
}

class _PrivacyPinUnlockPanelState extends ConsumerState<_PrivacyPinUnlockPanel> {
  String _pin = '';
  String? _errorText;
  bool _verifying = false;
  bool _biometricTriedOnce = false;
  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncCooldownTicker();
      final state = ref.read(privacyLockStateProvider);
      if (widget.autoTriggerBiometric &&
          !_biometricTriedOnce &&
          state.biometricAvailable &&
          state.biometricEnabled &&
          _cooldownSeconds <= 0) {
        _biometricTriedOnce = true;
        unawaited(_triggerBiometric());
      }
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

  Future<void> _triggerBiometric() async {
    if (_verifying || _cooldownSeconds > 0) return;
    setState(() {
      _verifying = true;
      _errorText = null;
    });
    try {
      final outcome = await ref
          .read(privacyLockStateProvider.notifier)
          .tryBiometricUnlock();
      if (!mounted) return;
      if (outcome.isAuthenticated) {
        widget.onUnlocked?.call();
      } else if (!outcome.isCancelled && outcome.message.isNotEmpty) {
        setState(() => _errorText = outcome.message);
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  void _appendDigit(String digit) {
    if (_verifying || _cooldownSeconds > 0) return;
    if (_pin.length >= PrivacyLockService.maxPinLength) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += digit;
      _errorText = null;
    });
  }

  void _backspace() {
    if (_verifying || _pin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _errorText = null;
    });
  }

  Future<void> _submitPin() async {
    if (_verifying || _cooldownSeconds > 0) return;
    if (_pin.length < PrivacyLockService.minPinLength) {
      setState(() => _errorText = '请输入至少 4 位 PIN 码');
      return;
    }
    setState(() {
      _verifying = true;
      _errorText = null;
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
          _errorText = res.message;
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
    final showBioButton =
        lockState.biometricAvailable && lockState.biometricEnabled;
    final isLockedOut = _cooldownSeconds > 0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          child: Icon(
            isLockedOut ? Icons.timer_outlined : Icons.lock_outline_rounded,
            size: 26,
            color: isLockedOut ? scheme.error : scheme.primary,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          widget.title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          isLockedOut ? '试错次数过多，请 $_cooldownSeconds 秒后再试' : widget.subtitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: isLockedOut ? scheme.error : scheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 18),
        // PIN 位数指示点（支持 4~6 位）
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List<Widget>.generate(PrivacyLockService.maxPinLength, (i) {
            final filled = i < _pin.length;
            final isOptionalSlot = i >= PrivacyLockService.minPinLength;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              margin: const EdgeInsets.symmetric(horizontal: 6),
              width: filled ? 14 : 12,
              height: filled ? 14 : 12,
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
        const SizedBox(height: 10),
        SizedBox(
          height: 20,
          child: _errorText != null && _errorText!.isNotEmpty
              ? Text(
                  _errorText!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.error,
                    fontWeight: FontWeight.w500,
                  ),
                )
              : null,
        ),
        const SizedBox(height: 8),
        // 紧凑数字键盘（兼容手机竖屏与横屏小视口）
        _NumericPinPad(
          enabled: !_verifying && !isLockedOut,
          canSubmit: _pin.length >= PrivacyLockService.minPinLength,
          onDigit: _appendDigit,
          onBackspace: _backspace,
          onSubmit: _submitPin,
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            if (showBioButton)
              OutlinedButton.icon(
                onPressed: (_verifying || isLockedOut) ? null : _triggerBiometric,
                icon: const Icon(Icons.fingerprint_rounded, size: 18),
                label: const Text('生物识别 / 锁屏解锁'),
              ),
            if (widget.onCancel != null)
              TextButton(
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
    final rows = const <List<String>>[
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
            if (r > 0) const SizedBox(height: 10),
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
          width: 64,
          height: 56,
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

enum _SetupMode { overview, create, change, disable }

/// 隐私锁管理弹窗：支持首次设置 4~6 位 PIN、修改 PIN、开关生物识别快捷解锁与关闭锁。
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
      final lockState =
          await ref.read(privacyLockStateProvider.notifier).refresh();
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
        Navigator.of(context).pop();
        showAppSnackBar(context, res.message);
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
        Navigator.of(context).pop();
        showAppSnackBar(context, res.message);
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
        showAppSnackBar(context, res.message);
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
                if (lockState.isSessionUnlocked) ...[
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () {
                            ref
                                .read(privacyLockStateProvider.notifier)
                                .lockSession();
                            Navigator.of(context).pop();
                            showAppSnackBar(context, '已立即重新上锁');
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
                  'PIN 码仅在本地加盐哈希保存，不会上传任何云端。开启后访问「隐私与排除」需验证解锁。',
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
