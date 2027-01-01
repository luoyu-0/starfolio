import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/core/utils/formatters.dart';

void main() {
  group('AppFormatters.formatBytes', () {
    test('handles zero and negative values with custom zeroLabel', () {
      expect(AppFormatters.formatBytes(0), '0 B');
      expect(AppFormatters.formatBytes(-10, zeroLabel: '未知'), '未知');
      expect(AppFormatters.formatBytes(0, zeroLabel: '0 KB'), '0 KB');
    });

    test('formats B, KB, MB, GB with default precision', () {
      expect(AppFormatters.formatBytes(512), '512 B');
      expect(AppFormatters.formatBytes(1536), '1.5 KB');
      expect(AppFormatters.formatBytes(2 * 1024 * 1024), '2.00 MB');
      expect(
        AppFormatters.formatBytes((1.5 * 1024 * 1024 * 1024).round()),
        '1.50 GB',
      );
    });

    test('supports hiding B unit and custom decimals', () {
      expect(
        AppFormatters.formatBytes(
          512,
          showBytesUnit: false,
          kbDecimals: 0,
        ),
        '1 KB',
      );
      expect(
        AppFormatters.formatBytes(
          (3.25 * 1024 * 1024).round(),
          showBytesUnit: false,
          kbDecimals: 0,
          mbDecimals: 1,
        ),
        '3.3 MB',
      );
      expect(
        AppFormatters.formatBytes(
          2 * 1024 * 1024 * 1024,
          showGb: false,
          mbDecimals: 1,
        ),
        '2048.0 MB',
      );
    });
  });

  group('AppFormatters.formatStorageMb', () {
    test('formats zero, sub-MB, MB and GB consistently', () {
      expect(AppFormatters.formatStorageMb(0), '0 MB');
      expect(AppFormatters.formatStorageMb(512 * 1024), '0.50 MB');
      expect(AppFormatters.formatStorageMb(12 * 1024 * 1024), '12.0 MB');
      expect(
        AppFormatters.formatStorageMb((2.25 * 1024 * 1024 * 1024).round()),
        '2.25 GB',
      );
    });
  });

  group('AppFormatters.formatDurationMs', () {
    test('formats zero, minutes/seconds, and hours', () {
      expect(AppFormatters.formatDurationMs(0), '00:00');
      expect(AppFormatters.formatDurationMs(-500), '00:00');
      expect(AppFormatters.formatDurationMs(65000), '01:05');
      expect(AppFormatters.formatDurationMs(3661000), '1:01:01');
      expect(
        AppFormatters.formatDurationMs(3661000, includeHours: false),
        '61:01',
      );
    });
  });

  group('AppFormatters.formatDateTimeMinute', () {
    test('formats YYYY-MM-DD HH:mm with zero padding', () {
      final dt = DateTime(2026, 3, 5, 7, 9);
      expect(AppFormatters.formatDateTimeMinute(dt), '2026-03-05 07:09');
    });
  });
}
