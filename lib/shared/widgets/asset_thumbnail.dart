import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

/// 缩略图 ImageCache 键（支持按尺寸与原图区分）。
@immutable
class AssetThumbKey {
  const AssetThumbKey({
    required this.mediaStoreId,
    required this.size,
    this.fullResolution = false,
  });

  final String mediaStoreId;
  final int size;
  final bool fullResolution;

  @override
  bool operator ==(Object other) {
    return other is AssetThumbKey &&
        other.mediaStoreId == mediaStoreId &&
        other.size == size &&
        other.fullResolution == fullResolution;
  }

  @override
  int get hashCode => Object.hash(mediaStoreId, size, fullResolution);
}

/// 并发限流 + LIFO 可视区优先队列 + 在途去重 + LRU 字节缓存。
class _ThumbFetchScheduler {
  _ThumbFetchScheduler._();

  static final _ThumbFetchScheduler instance = _ThumbFetchScheduler._();

  static const int _maxConcurrent = 6;
  static const int _maxCacheEntries = 260;
  static const int _maxCacheBytes = 24 * 1024 * 1024;

  final LinkedHashMap<AssetThumbKey, Uint8List> _lruBytes =
      LinkedHashMap<AssetThumbKey, Uint8List>();
  final Map<AssetThumbKey, Future<Uint8List?>> _inFlight = {};
  final List<_ThumbJob> _queue = [];
  int _activeCount = 0;
  int _cachedBytes = 0;

  Uint8List? getCached(AssetThumbKey key) {
    final hit = _lruBytes.remove(key);
    if (hit != null) {
      // 访问后移至尾部保持 LRU 语义。
      _lruBytes[key] = hit;
    }
    return hit;
  }

  Future<Uint8List?> fetch(AssetThumbKey key) {
    final cached = getCached(key);
    if (cached != null) return Future.value(cached);

    final existing = _inFlight[key];
    if (existing != null) return existing;

    final job = _ThumbJob(key);
    final future = job.completer.future;
    _inFlight[key] = future;
    // LIFO 入队：快滑大相册时优先解码当前屏可见图片。
    _queue.add(job);
    _pump();
    return future;
  }

  void _pump() {
    while (_activeCount < _maxConcurrent && _queue.isNotEmpty) {
      final job = _queue.removeLast();
      _activeCount++;
      _run(job);
    }
  }

  Future<void> _run(_ThumbJob job) async {
    try {
      final asset = await AssetEntity.fromId(job.key.mediaStoreId);
      if (asset == null) {
        job.completer.complete(null);
        return;
      }
      Uint8List? data;
      if (job.key.fullResolution) {
        data = await asset.originBytes;
        data ??= await asset.thumbnailDataWithSize(
          ThumbnailSize.square(job.key.size.clamp(1280, 2048)),
          quality: 92,
        );
      } else {
        data = await asset.thumbnailDataWithSize(
          ThumbnailSize.square(job.key.size),
          quality: job.key.size >= 720 ? 86 : 78,
        );
      }
      if (data != null && data.isNotEmpty) {
        _putCached(job.key, data);
        job.completer.complete(data);
      } else {
        job.completer.complete(null);
      }
    } catch (_) {
      job.completer.complete(null);
    } finally {
      _inFlight.remove(job.key);
      _activeCount--;
      _pump();
    }
  }

  void _putCached(AssetThumbKey key, Uint8List bytes) {
    // 跳过大图与超大字节，避免与引擎 ImageCache 双份常驻引发 OOM。
    if (key.fullResolution ||
        key.size >= 1024 ||
        bytes.lengthInBytes > 2 * 1024 * 1024) {
      return;
    }
    final removed = _lruBytes.remove(key);
    if (removed != null) _cachedBytes -= removed.lengthInBytes;
    _lruBytes[key] = bytes;
    _cachedBytes += bytes.lengthInBytes;
    while (_lruBytes.length > _maxCacheEntries ||
        _cachedBytes > _maxCacheBytes) {
      final oldestKey = _lruBytes.keys.first;
      final oldest = _lruBytes.remove(oldestKey);
      if (oldest != null) _cachedBytes -= oldest.lengthInBytes;
    }
  }
}

class _ThumbJob {
  _ThumbJob(this.key);

  final AssetThumbKey key;
  final Completer<Uint8List?> completer = Completer<Uint8List?>();
}

/// 接入 Flutter 引擎 imageCache 的自定义 Asset ImageProvider。
class AssetThumbImageProvider extends ImageProvider<AssetThumbKey> {
  const AssetThumbImageProvider({
    required this.mediaStoreId,
    this.size = 320,
    this.fullResolution = false,
  });

  final String mediaStoreId;
  final int size;
  final bool fullResolution;

  @override
  bool operator ==(Object other) {
    return other is AssetThumbImageProvider &&
        other.mediaStoreId == mediaStoreId &&
        other.size == size &&
        other.fullResolution == fullResolution;
  }

  @override
  int get hashCode => Object.hash(mediaStoreId, size, fullResolution);

  @override
  Future<AssetThumbKey> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(
      AssetThumbKey(
        mediaStoreId: mediaStoreId,
        size: size,
        fullResolution: fullResolution,
      ),
    );
  }

  @override
  ImageStreamCompleter loadImage(
    AssetThumbKey key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: 1.0,
      debugLabel: 'AssetThumb(${key.mediaStoreId}@${key.size})',
      informationCollector: () => [
        DiagnosticsProperty<AssetThumbKey>('key', key),
      ],
    );
  }

  Future<ui.Codec> _loadAsync(
    AssetThumbKey key,
    ImageDecoderCallback decode,
  ) async {
    final bytes = await _ThumbFetchScheduler.instance.fetch(key);
    if (bytes == null || bytes.isEmpty) {
      throw StateError('无法读取相册图片：${key.mediaStoreId}');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }
}

/// 高性能异步相册缩略图组件：并发限流、LIFO 可视区优先、复用引擎纹理缓存与轻柔淡入。
class AssetThumbnail extends StatelessWidget {
  const AssetThumbnail({
    super.key,
    required this.mediaStoreId,
    this.size = 320,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.fullResolution = false,
  });

  final String mediaStoreId;
  final int size;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final bool fullResolution;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Widget content;
    if (mediaStoreId.isEmpty) {
      content = _placeholder(scheme, failed: true);
    } else {
      content = Image(
        image: AssetThumbImageProvider(
          mediaStoreId: mediaStoreId,
          size: size,
          fullResolution: fullResolution,
        ),
        fit: fit,
        gaplessPlayback: true,
        filterQuality:
            fullResolution ? FilterQuality.medium : FilterQuality.low,
        frameBuilder: (ctx, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) {
            return AnimatedOpacity(
              opacity: 1,
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOut,
              child: child,
            );
          }
          return _placeholder(scheme, failed: false);
        },
        errorBuilder: (_, _, _) => _placeholder(scheme, failed: true),
      );
    }

    if (borderRadius != null) {
      return ClipRRect(
        borderRadius: borderRadius!,
        child: content,
      );
    }
    return content;
  }

  Widget _placeholder(ColorScheme scheme, {required bool failed}) {
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.surfaceContainer),
      child: Center(
        child: Icon(
          failed ? Icons.broken_image_outlined : Icons.image_outlined,
          size: 26,
          color: scheme.onSurfaceVariant.withValues(alpha: 0.42),
        ),
      ),
    );
  }
}
