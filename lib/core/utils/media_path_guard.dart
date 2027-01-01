/// 媒体扫描与物理操作路径安全护栏（零外部依赖）。
///
/// 用于防止小众应用/游戏未放置 `.nomedia` 时被 MediaStore 扫入相册，
/// 以及防止物理移动/重命名误动其他应用数据或缓存目录引发故障。
abstract final class MediaPathGuard {
  static const Set<String> _highRiskDirNames = {
    'cache',
    'caches',
    'temp',
    'tmp',
    'assets',
    'drawable',
    'mipmap',
    'avatar_cache',
    'ad_cache',
    'splash',
    'emoji_cache',
    'tinker',
    'hotfix',
    'webview',
  };

  static const Set<String> _standardUserRootDirs = {
    'dcim',
    'pictures',
    'download',
    'downloads',
    'documents',
    'movies',
    'screenshots',
    'camera',
    'tencent',
    'bilibili',
    'pixiv',
    'miui',
    'weibo',
    'xiaohongshu',
    'xhs',
    'wallpaper',
    'wallpapers',
  };

  static final RegExp _packageNameSegment = RegExp(
    r'^(?:com|cn|org|net|io|tv|me|app)\.[a-z0-9_]+(?:\.[a-z0-9_]+)+$',
  );

  /// 规范化为相对于外部存储根目录的小写 POSIX 路径。
  static String normalizeRelative(String pathValue) {
    var normalized = pathValue.trim().replaceAll('\\', '/').toLowerCase();
    normalized = normalized.replaceFirst(
      RegExp(r'^/storage/emulated/\d+/'),
      '',
    );
    normalized = normalized.replaceFirst(RegExp(r'^/sdcard/'), '');
    normalized = normalized.replaceAll(RegExp(r'/+'), '/');
    normalized = normalized.replaceFirst(RegExp(r'^/+'), '');
    return normalized;
  }

  /// 判断是否命中应用数据、隐藏目录、缓存或资源贴图路径。
  static bool isAppOrCacheResourcePath(
    String relativePath, [
    String contentUri = '',
  ]) {
    for (final raw in [relativePath, contentUri]) {
      if (raw.trim().isEmpty) continue;
      final norm = normalizeRelative(raw);
      if (norm.contains('android/data/') ||
          norm.contains('android/obb/') ||
          norm.contains('android/media/')) {
        return true;
      }
      final segments = norm.split('/').where((s) => s.isNotEmpty).toList();
      for (var i = 0; i < segments.length; i++) {
        final seg = segments[i];
        // 忽略带扩展名的末尾文件名检查隐藏/包名段，但仍拦掉目录中的隐藏名/高危词。
        final isLastWithExt = i == segments.length - 1 &&
            seg.contains('.') &&
            !seg.startsWith('.') &&
            !_packageNameSegment.hasMatch(seg);
        if (isLastWithExt) continue;
        if (seg.startsWith('.')) return true;
        if (_highRiskDirNames.contains(seg)) return true;
        if (_packageNameSegment.hasMatch(seg)) return true;
      }
    }
    return false;
  }

  /// 判断是否位于常用用户照片目录白名单（`DCIM/`、`Pictures/`、`Download/`、`Documents/` 等）。
  static bool isStandardUserPhotoPath(
    String relativePath, [
    String contentUri = '',
  ]) {
    final normRel = normalizeRelative(relativePath);
    final normUri = normalizeRelative(contentUri);
    final candidate = normRel.isNotEmpty ? normRel : normUri;
    if (candidate.isEmpty) return true;
    final firstSeg = candidate
        .split('/')
        .firstWhere((s) => s.isNotEmpty, orElse: () => '');
    if (firstSeg.isEmpty) return true;
    return _standardUserRootDirs.contains(firstSeg);
  }

  /// 解释扫描阶段排除该图片的具体原因；若不应排除则返回 `null`。
  static String? explainExclusionReason({
    required String relativePath,
    String contentUri = '',
    required bool excludeAppResources,
    required bool onlyUserPhotoDirs,
    required Set<String> manualExcludedAlbums,
    required String albumName,
  }) {
    final normRel = normalizeRelative(relativePath).replaceAll(RegExp(r'/+$'), '');
    final lowerAlbum = albumName.trim().toLowerCase();
    if (manualExcludedAlbums.contains(lowerAlbum) ||
        manualExcludedAlbums.contains(normRel)) {
      final displayAlbum = albumName.trim().isNotEmpty
          ? albumName.trim()
          : (normRel.isNotEmpty ? normRel : '未知相册');
      return '命中排除相册（$displayAlbum）';
    }
    final displayPath = relativePath.trim().isNotEmpty
        ? relativePath
            .trim()
            .replaceAll('\\', '/')
            .replaceAll(RegExp(r'/+$'), '')
        : (contentUri.trim().isNotEmpty ? contentUri.trim() : '未知路径');
    if (excludeAppResources &&
        isAppOrCacheResourcePath(relativePath, contentUri)) {
      return '疑似应用缓存/资源路径（$displayPath）';
    }
    if (onlyUserPhotoDirs &&
        !isStandardUserPhotoPath(relativePath, contentUri)) {
      return '非标准照片目录（$displayPath）';
    }
    return null;
  }

  /// 统一判断扫描阶段是否应自动排除该图片。
  static bool shouldExcludeFromScan({
    required String relativePath,
    String contentUri = '',
    required bool excludeAppResources,
    required bool onlyUserPhotoDirs,
    required Set<String> manualExcludedAlbums,
    required String albumName,
  }) {
    return explainExclusionReason(
          relativePath: relativePath,
          contentUri: contentUri,
          excludeAppResources: excludeAppResources,
          onlyUserPhotoDirs: onlyUserPhotoDirs,
          manualExcludedAlbums: manualExcludedAlbums,
          albumName: albumName,
        ) !=
        null;
  }
}
