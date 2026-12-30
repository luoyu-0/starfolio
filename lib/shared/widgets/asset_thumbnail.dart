import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

/// 基于 photo_manager 的异步缩略图组件，带内存轻量缓存与失败占位。
class AssetThumbnail extends StatefulWidget {
  const AssetThumbnail({
    super.key,
    required this.mediaStoreId,
    this.size = 320,
    this.fit = BoxFit.cover,
    this.borderRadius,
  });

  final String mediaStoreId;
  final int size;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  @override
  State<AssetThumbnail> createState() => _AssetThumbnailState();
}

class _AssetThumbnailState extends State<AssetThumbnail> {
  static final Map<String, Uint8List> _memCache = {};
  static const int _maxCacheEntries = 180;

  Uint8List? _bytes;
  bool _failed = false;

  String get _cacheKey => '${widget.mediaStoreId}_${widget.size}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AssetThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaStoreId != widget.mediaStoreId ||
        oldWidget.size != widget.size) {
      _bytes = null;
      _failed = false;
      _load();
    }
  }

  Future<void> _load() async {
    if (widget.mediaStoreId.isEmpty) {
      if (mounted) setState(() => _failed = true);
      return;
    }
    final cached = _memCache[_cacheKey];
    if (cached != null) {
      if (mounted) setState(() => _bytes = cached);
      return;
    }
    try {
      final asset = await AssetEntity.fromId(widget.mediaStoreId);
      if (asset == null) {
        if (mounted) setState(() => _failed = true);
        return;
      }
      final data = await asset.thumbnailDataWithSize(
        ThumbnailSize.square(widget.size),
        quality: 80,
      );
      if (!mounted) return;
      if (data == null || data.isEmpty) {
        setState(() => _failed = true);
        return;
      }
      if (_memCache.length >= _maxCacheEntries) {
        _memCache.remove(_memCache.keys.first);
      }
      _memCache[_cacheKey] = data;
      setState(() => _bytes = data);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget content;
    if (_bytes != null) {
      content = Image.memory(
        _bytes!,
        fit: widget.fit,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _placeholder(scheme, failed: true),
      );
    } else if (_failed) {
      content = _placeholder(scheme, failed: true);
    } else {
      content = _placeholder(scheme, failed: false);
    }

    if (widget.borderRadius != null) {
      return ClipRRect(
        borderRadius: widget.borderRadius!,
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
          size: 28,
          color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
        ),
      ),
    );
  }
}
