import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'data/services/background_sync_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: StarfolioApp()));
  // 延后至首帧渲染后再初始化 WorkManager，避免冷启动首屏前阻塞主线程。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(BackgroundSyncService.initialize());
  });
}
