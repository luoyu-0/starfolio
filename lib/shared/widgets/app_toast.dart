import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/constants/system_categories.dart';

/// 应用内统一的轻量提示（默认停留 1.5 秒，自动顶掉前一条）。
///
/// 针对 Android 开启辅助/无障碍服务时 Flutter 原生带 `SnackBarAction` 的提示会永久常驻的机制，
/// 内部通过生命周期绑定的 [_AutoDismissSnackContent] 兜底准时关闭，且在组件销毁时自动取消计时器。
void showAppSnackBar(
  BuildContext context,
  String message, {
  SnackBarAction? action,
  Duration duration = AppDefaults.snackBarDuration,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  showAppSnackBarWithMessenger(
    messenger,
    message,
    action: action,
    duration: duration,
  );
}

/// 面向跨 `await` 提前捕获 `ScaffoldMessengerState` 的统一 1.5 秒提示。
void showAppSnackBarWithMessenger(
  ScaffoldMessengerState messenger,
  String message, {
  SnackBarAction? action,
  Duration duration = AppDefaults.snackBarDuration,
}) {
  messenger.hideCurrentSnackBar();
  late final ScaffoldFeatureController<SnackBar, SnackBarClosedReason>
      controller;
  controller = messenger.showSnackBar(
    SnackBar(
      content: _AutoDismissSnackContent(
        message: message,
        duration: duration,
        onAutoDismiss: () {
          try {
            controller.close();
          } catch (_) {
            // 已被用户手动划掉、点击按钮或页面卸载时安全忽略。
          }
        },
      ),
      action: action,
      duration: duration,
    ),
  );
}

class _AutoDismissSnackContent extends StatefulWidget {
  const _AutoDismissSnackContent({
    required this.message,
    required this.duration,
    required this.onAutoDismiss,
  });

  final String message;
  final Duration duration;
  final VoidCallback onAutoDismiss;

  @override
  State<_AutoDismissSnackContent> createState() =>
      _AutoDismissSnackContentState();
}

class _AutoDismissSnackContentState extends State<_AutoDismissSnackContent> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, () {
      if (mounted) {
        widget.onAutoDismiss();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(widget.message);
  }
}
