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
  });
}
