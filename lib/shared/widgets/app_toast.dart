import 'package:flutter/material.dart';

import '../../core/constants/system_categories.dart';

/// 应用内统一的轻量提示（默认停留 1.5 秒，自动顶掉前一条）。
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
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        action: action,
        duration: duration,
      ),
    );
}
