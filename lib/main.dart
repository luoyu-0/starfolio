import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'data/services/background_sync_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 收紧引擎纹理图片缓存上限，降低大相册浏览峰值内存与 OOM 风险（默认 1000 项 / 100 MB）。
  final imageCache = PaintingBinding.instance.imageCache;
  imageCache.maximumSize = 400;
  imageCache.maximumSizeBytes = 56 * 1024 * 1024;
  runApp(const ProviderScope(child: StarfolioApp()));
  // 延后至首帧渲染后再初始化 WorkManager 并对账调度，顺带清理历史残留的无约束周期任务。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(() async {
      await BackgroundSyncService.initialize();
      await BackgroundSyncService.reconcileWithCurrentSettings();
    }());
  });
}
