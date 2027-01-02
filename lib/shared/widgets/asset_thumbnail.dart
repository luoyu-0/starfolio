import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

/// 缩略图 ImageCache 键（支持按尺寸、原图与动图播放区分）。
@immutable
class AssetThumbKey {
  const AssetThumbKey({
    required this.mediaStoreId,
    required this.size,
    this.fullResolution = false,
    this.isGif = false,
    this.animateGif = false,
  });

  final String mediaStoreId;
  final int size;
  final bool fullResolution;
  final bool isGif;
  final bool animateGif;

  /// 是否需要优先加载完整字节以保留动图多帧播放。
  bool get wantsAnimatedOriginal =>
      animateGif || (isGif && (fullResolution || size >= 1024));

  @override
  bool operator ==(Object other) {
    return other is AssetThumbKey &&
        other.mediaStoreId == mediaStoreId &&
        other.size == size &&
        other.fullResolution == fullResolution &&
        other.isGif == isGif &&
        other.animateGif == animateGif;
  }

  @override
  int get hashCode =>
      Object.hash(mediaStoreId, size, fullResolution, isGif, animateGif);
}

/// 并发限流 + LIFO 可视区优先队列 + 在途去重 + LRU 字节缓存。
class _ThumbFetchScheduler {
  _ThumbFetchScheduler._();

  static final _ThumbFetchScheduler instance = _ThumbFetchScheduler._();

  static const int _maxConcurrent = 6;
  static const int _maxCacheEntries = 180;
  static const int _maxCacheBytes = 12 * 1024 * 1024;
  static const int _maxGridFallbackOriginBytes = 4 * 1024 * 1024;

  final LinkedHashMap<AssetThumbKey, Uint8List> _lruBytes =
      LinkedHashMap<AssetThumbKey, Uint8List>();
  final Map<AssetThumbKey, Future<Uint8List?>> _inFlight = {};
  final List<_ThumbJob> _queue = [];
  int _activeCount = 0;
  int _cachedBytes = 0;

  void clearMemoryCache() {
    _lruBytes.clear();
    _cachedBytes = 0;
  }

  Uint8List? getCached(AssetThumbKey key) {
    final hit = _lruBytes.remove(key);
    if (hit != null) {
      // 访问后移至尾部保持 LRU 语义。
      _lruBytes[key] = hit;
    }
    return hit;
  }

  void evictCached(AssetThumbKey key) {
    final removed = _lruBytes.remove(key);
    if (removed != null) {
      _cachedBytes -= removed.lengthInBytes;
    }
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

  /// 当缩略图解码失败（例如部分设备对 GIF/WebP 生成的损坏缩略图）时，直接回退读取原图字节。
  Future<Uint8List?> fetchOriginFallback(AssetThumbKey key) async {
    evictCached(key);
    try {
      final asset = await AssetEntity.fromId(key.mediaStoreId);
      if (asset == null || asset.type == AssetType.video) return null;
      final allowLarge =
          key.fullResolution || key.wantsAnimatedOriginal || key.size >= 1024;
      return await _tryReadOriginBytes(
        asset,
        maxBytes: allowLarge ? null : _maxGridFallbackOriginBytes,
      );
    } catch (_) {
      return null;
    }
  }

  void _pump() {
    while (_activeCount < _maxConcurrent && _queue.isNotEmpty) {
      final job = _queue.removeLast();
      _activeCount++;
      _run(job);
    }
  }

  static bool _isGifAsset(AssetEntity asset) {
    final mime = (asset.mimeType ?? '').toLowerCase();
    if (mime == 'image/gif') return true;
    final title = (asset.title ?? '').toLowerCase();
    return title.endsWith('.gif');
  }

  Future<Uint8List?> _tryThumbWithSize(
    AssetEntity asset,
    int size, {
    required int quality,
  }) async {
    try {
      final bytes = await asset.thumbnailDataWithSize(
        ThumbnailSize.square(size),
        quality: quality,
      );
      if (bytes != null && bytes.isNotEmpty) return bytes;
    } catch (_) {}
    return null;
  }

  Future<Uint8List?> _tryThumbWithOption(
    AssetEntity asset,
    int size, {
    required int quality,
  }) async {
    try {
      final bytes = await asset.thumbnailDataWithOption(
        ThumbnailOption(
          size: ThumbnailSize.square(size),
          format: ThumbnailFormat.jpeg,
          quality: quality,
        ),
      );
      if (bytes != null && bytes.isNotEmpty) return bytes;
    } catch (_) {}
    return null;
  }

  Future<Uint8List?> _tryReadOriginBytes(
    AssetEntity asset, {
    int? maxBytes,
  }) async {
    if (maxBytes != null) {
      // 网格缩略图兜底优先检查文件体积，避免将超大原图读入内存造成 OOM。
      try {
        final file = await asset.file ?? await asset.originFile;
        if (file != null && await file.exists()) {
          final len = await file.length();
          if (len <= 0 || len > maxBytes) return null;
          final bytes = await file.readAsBytes();
          if (bytes.isNotEmpty) return bytes;
        }
      } catch (_) {}
      try {
        final bytes = await asset.originBytes;
        if (bytes != null &&
            bytes.isNotEmpty &&
            bytes.lengthInBytes <= maxBytes) {
          return bytes;
        }
      } catch (_) {}
      return null;
    }

    try {
      final bytes = await asset.originBytes;
      if (bytes != null && bytes.isNotEmpty) return bytes;
    } catch (_) {}
    try {
      final originFile = await asset.originFile;
      if (originFile != null && await originFile.exists()) {
        final bytes = await originFile.readAsBytes();
        if (bytes.isNotEmpty) return bytes;
      }
    } catch (_) {}
    try {
      final file = await asset.file;
      if (file != null && await file.exists()) {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) return bytes;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _run(_ThumbJob job) async {
    try {
      final asset = await AssetEntity.fromId(job.key.mediaStoreId);
      if (asset == null) {
        job.completer.complete(null);
        return;
      }

      final isVideo = asset.type == AssetType.video;
      final detectedGif = job.key.isGif || _isGifAsset(asset);
      final loadAnimatedOriginal = !isVideo &&
          (job.key.wantsAnimatedOriginal ||
              (detectedGif &&
                  (job.key.fullResolution || job.key.size >= 1024)));

      Uint8List? data;
      if (isVideo) {
        final targetSize = job.key.fullResolution
            ? job.key.size.clamp(720, 1440)
            : job.key.size;
        final quality = targetSize >= 720 ? 86 : 78;
        data = await _tryThumbWithSize(asset, targetSize, quality: quality);
        data ??=
            await _tryThumbWithOption(asset, targetSize, quality: quality);
        if (data == null && targetSize > 320) {
          data = await _tryThumbWithOption(asset, 320, quality: 75);
        }
      } else if (loadAnimatedOriginal || job.key.fullResolution) {
        // 大图/动图预览优先读取原图字节，由 Flutter MultiFrameImageStreamCompleter 原生逐帧播放 GIF。
        data = await _tryReadOriginBytes(asset);
        final fallbackSize = job.key.size.clamp(1280, 2048);
        data ??= await _tryThumbWithSize(asset, fallbackSize, quality: 92);
        data ??= await _tryThumbWithOption(asset, fallbackSize, quality: 92);
      } else {
        final quality = job.key.size >= 720 ? 86 : 78;
        data = await _tryThumbWithSize(asset, job.key.size, quality: quality);
        data ??=
            await _tryThumbWithOption(asset, job.key.size, quality: quality);
        // Android 端部分 GIF/WebP/特殊图片缩略图接口可能返回空或抛错，安全回退读取 <= 4MB 原图字节。
        data ??= await _tryReadOriginBytes(
          asset,
          maxBytes: _maxGridFallbackOriginBytes,
        );
      }

      if (data != null && data.isNotEmpty) {
        _putCached(
          job.key,
          data,
          skipCache: loadAnimatedOriginal ||
              (detectedGif && data.lengthInBytes > 512 * 1024),
        );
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

  void _putCached(
    AssetThumbKey key,
    Uint8List bytes, {
    bool skipCache = false,
  }) {
    // 跳过大图、动图与超大字节，避免与引擎 ImageCache 双份常驻引发 OOM。
    if (skipCache ||
        key.fullResolution ||
        key.wantsAnimatedOriginal ||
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
    this.isGif = false,
    this.animateGif = false,
  });

  final String mediaStoreId;
  final int size;
  final bool fullResolution;
  final bool isGif;
  final bool animateGif;

  /// 清空缩略图字节 LRU 缓存（退后台或收到低内存信号时调用）。
  static void clearMemoryCache() {
    _ThumbFetchScheduler.instance.clearMemoryCache();
  }

  @override
  bool operator ==(Object other) {
    return other is AssetThumbImageProvider &&
        other.mediaStoreId == mediaStoreId &&
        other.size == size &&
        other.fullResolution == fullResolution &&
        other.isGif == isGif &&
        other.animateGif == animateGif;
  }

  @override
  int get hashCode =>
      Object.hash(mediaStoreId, size, fullResolution, isGif, animateGif);

  @override
  Future<AssetThumbKey> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(
      AssetThumbKey(
        mediaStoreId: mediaStoreId,
        size: size,
        fullResolution: fullResolution,
        isGif: isGif,
        animateGif: animateGif,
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
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      return await decode(buffer);
    } catch (_) {
      final fallback =
          await _ThumbFetchScheduler.instance.fetchOriginFallback(key);
      if (fallback == null || fallback.isEmpty) {
        rethrow;
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(fallback);
      return decode(buffer);
    }
  }
}

/// 高性能异步相册缩略图组件：并发限流、LIFO 可视区优先、复用引擎纹理缓存、动图多帧播放与轻柔淡入。
class AssetThumbnail extends StatelessWidget {
  const AssetThumbnail({
    super.key,
    required this.mediaStoreId,
    this.size = 320,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.fullResolution = false,
    this.isGif = false,
    this.animateGif = false,
  });

  final String mediaStoreId;
  final int size;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final bool fullResolution;
  final bool isGif;
  final bool animateGif;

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
          isGif: isGif,
          animateGif: animateGif,
        ),
        fit: fit,
        gaplessPlayback: true,
        filterQuality:
            fullResolution ? FilterQuality.medium : FilterQuality.low,
        frameBuilder: (ctx, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded) {
            return child;
          }
          if (frame != null) {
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
