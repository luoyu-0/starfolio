import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/core/utils/media_path_guard.dart';

void main() {
  group('MediaPathGuard', () {
    test('identifies Android app data, hidden, cache, and package paths', () {
      expect(
        MediaPathGuard.isAppOrCacheResourcePath(
          'Android/data/com.example.game/files/assets/',
        ),
        isTrue,
      );
      expect(
        MediaPathGuard.isAppOrCacheResourcePath(
          '/storage/emulated/0/Android/obb/com.mihoyo.nap/pack.png',
        ),
        isTrue,
      );
      expect(
        MediaPathGuard.isAppOrCacheResourcePath('Pictures/.thumbnails/'),
        isTrue,
      );
      expect(
        MediaPathGuard.isAppOrCacheResourcePath('SomeGame/cache/icons/'),
        isTrue,
      );
      expect(
        MediaPathGuard.isAppOrCacheResourcePath('Tencent/com.tencent.mm/img/'),
        isTrue,
      );
      expect(
        MediaPathGuard.isAppOrCacheResourcePath('Pictures/Bilibili/poster.png'),
        isFalse,
      );
      expect(
        MediaPathGuard.isAppOrCacheResourcePath('DCIM/Camera/IMG_2026.jpg'),
        isFalse,
      );
    });

    test('validates standard user photo directory whitelist', () {
      expect(MediaPathGuard.isStandardUserPhotoPath('DCIM/Camera/'), isTrue);
      expect(MediaPathGuard.isStandardUserPhotoPath('Pictures/Bilibili/'), isTrue);
      expect(MediaPathGuard.isStandardUserPhotoPath('Download/'), isTrue);
      expect(MediaPathGuard.isStandardUserPhotoPath('Documents/Notes/'), isTrue);
      expect(MediaPathGuard.isStandardUserPhotoPath('GameData/textures/'), isFalse);
      expect(MediaPathGuard.isStandardUserPhotoPath('RandomApp/res/'), isFalse);
    });

    test('shouldExcludeFromScan combines manual, app-resource, and whitelist', () {
      expect(
        MediaPathGuard.shouldExcludeFromScan(
          relativePath: 'GameData/res/',
          excludeAppResources: true,
          onlyUserPhotoDirs: true,
          manualExcludedAlbums: const {},
          albumName: 'res',
        ),
        isTrue,
      );
      expect(
        MediaPathGuard.shouldExcludeFromScan(
          relativePath: 'Pictures/MyHidden/',
          excludeAppResources: true,
          onlyUserPhotoDirs: true,
          manualExcludedAlbums: const {'myhidden'},
          albumName: 'MyHidden',
        ),
        isTrue,
      );
      expect(
        MediaPathGuard.shouldExcludeFromScan(
          relativePath: 'Pictures/Bilibili/',
          excludeAppResources: true,
          onlyUserPhotoDirs: true,
          manualExcludedAlbums: const {},
          albumName: 'Bilibili',
        ),
        isFalse,
      );
    });

    test('allows anime/user folders including stickers, Tencent/QQ_Images, Bilibili, Pixiv, MIUI/Gallery', () {
      const allowedPaths = [
        ('Pictures/stickers/chibi.png', 'stickers'),
        ('Tencent/QQ_Images/anime_01.jpg', 'QQ_Images'),
        ('Bilibili/illust_02.png', 'Bilibili'),
        ('Pixiv/12345678_p0.png', 'Pixiv'),
        ('MIUI/Gallery/cloud/art.jpg', 'Gallery'),
      ];

      for (final (path, album) in allowedPaths) {
        expect(
          MediaPathGuard.isAppOrCacheResourcePath(path),
          isFalse,
          reason: '$path should not be treated as app/cache resource',
        );
        expect(
          MediaPathGuard.isStandardUserPhotoPath(path),
          isTrue,
          reason: '$path should be in standard user photo root dirs',
        );
        expect(
          MediaPathGuard.explainExclusionReason(
            relativePath: path,
            excludeAppResources: true,
            onlyUserPhotoDirs: true,
            manualExcludedAlbums: const {},
            albumName: album,
          ),
          isNull,
          reason: '$path should not be excluded',
        );
      }
    });

    test('blocks Android/data, cache, and package-name dirs with clear explainExclusionReason', () {
      const blockedAppPaths = [
        'Android/data/com.example.app/files/hero.png',
        'Pictures/cache/thumb_01.png',
        'Pictures/com.example.app/banner.png',
      ];

      for (final path in blockedAppPaths) {
        expect(
          MediaPathGuard.isAppOrCacheResourcePath(path),
          isTrue,
          reason: '$path should be blocked as app/cache path',
        );
        final reason = MediaPathGuard.explainExclusionReason(
          relativePath: path,
          excludeAppResources: true,
          onlyUserPhotoDirs: true,
          manualExcludedAlbums: const {},
          albumName: 'res',
        );
        expect(reason, isNotNull);
        expect(reason, contains('疑似应用缓存/资源路径'));
        expect(reason, contains(path));
      }

      final manualReason = MediaPathGuard.explainExclusionReason(
        relativePath: 'Pictures/PrivateAlbum/a.jpg',
        excludeAppResources: true,
        onlyUserPhotoDirs: true,
        manualExcludedAlbums: const {'privatealbum'},
        albumName: 'PrivateAlbum',
      );
      expect(manualReason, '命中排除相册（PrivateAlbum）');

      final nonStdReason = MediaPathGuard.explainExclusionReason(
        relativePath: 'CustomRoot/assets_raw/img.jpg',
        excludeAppResources: true,
        onlyUserPhotoDirs: true,
        manualExcludedAlbums: const {},
        albumName: 'assets_raw',
      );
      expect(nonStdReason, '非标准照片目录（CustomRoot/assets_raw/img.jpg）');
    });
  });
}
