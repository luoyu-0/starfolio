/// 跨页面复用的体积、时长与日期时间格式化工具。
abstract final class AppFormatters {
  static const int _bytesPerKb = 1024;
  static const int _bytesPerMb = 1024 * 1024;
  static const int _bytesPerGb = 1024 * 1024 * 1024;

  /// 将字节数格式化为人类可读体积（`B` / `KB` / `MB` / `GB`）。
  static String formatBytes(
    int bytes, {
    String zeroLabel = '0 B',
    bool showBytesUnit = true,
    int kbDecimals = 1,
    int mbDecimals = 2,
    int gbDecimals = 2,
    bool showGb = true,
  }) {
    if (bytes <= 0) return zeroLabel;
    if (showGb && bytes >= _bytesPerGb) {
      return '${(bytes / _bytesPerGb).toStringAsFixed(gbDecimals)} GB';
    }
    if (bytes >= _bytesPerMb) {
      return '${(bytes / _bytesPerMb).toStringAsFixed(mbDecimals)} MB';
    }
    if (showBytesUnit && bytes < _bytesPerKb) {
      return '$bytes B';
    }
    return '${(bytes / _bytesPerKb).toStringAsFixed(kbDecimals)} KB';
  }

  /// 将存储占用统一格式化为 `MB` 或 `GB`（小于 1 MB 时保留两位小数 `0.xx MB`，用于回收站/容量概览）。
  static String formatStorageMb(int bytes) {
    if (bytes <= 0) return '0 MB';
    if (bytes >= _bytesPerGb) {
      return '${(bytes / _bytesPerGb).toStringAsFixed(2)} GB';
    }
    if (bytes >= _bytesPerMb) {
      return '${(bytes / _bytesPerMb).toStringAsFixed(1)} MB';
    }
    return '${(bytes / _bytesPerMb).toStringAsFixed(2)} MB';
  }

  /// 将毫秒时长格式化为 `MM:SS` 或 `H:MM:SS`。
  static String formatDurationMs(int durationMs, {bool includeHours = true}) {
    if (durationMs <= 0) return '00:00';
    final totalSeconds = (durationMs / 1000).round().clamp(0, 359999);
    if (includeHours) {
      final hours = totalSeconds ~/ 3600;
      final minutes = (totalSeconds % 3600) ~/ 60;
      final seconds = totalSeconds % 60;
      final mm = minutes.toString().padLeft(2, '0');
      final ss = seconds.toString().padLeft(2, '0');
      if (hours > 0) return '$hours:$mm:$ss';
      return '$mm:$ss';
    }
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  /// 格式化回收站剩余自动清理倒计时（默认 30 天有效期）。
  static ({String label, bool urgent}) formatTrashCountdown(
    DateTime deletedAt, {
    DateTime? now,
    int expireDays = 30,
  }) {
    final expireAt = deletedAt.add(Duration(days: expireDays));
    final remaining = expireAt.difference(now ?? DateTime.now());
    if (remaining <= Duration.zero) {
      return (label: '即将清理', urgent: true);
    }
    if (remaining.inHours < 24) {
      final hours = remaining.inHours < 1 ? 1 : remaining.inHours;
      return (label: '$hours小时', urgent: true);
    }
    final days = ((remaining.inSeconds + 3599) ~/ 86400).clamp(1, expireDays);
    return (label: '$days天', urgent: days <= 3);
  }

  /// 格式化为 `YYYY-MM-DD HH:mm`。
  static String formatDateTimeMinute(DateTime dt, {bool toLocal = false}) {
    final target = toLocal ? dt.toLocal() : dt;
    final y = target.year.toString().padLeft(4, '0');
    final m = target.month.toString().padLeft(2, '0');
    final d = target.day.toString().padLeft(2, '0');
    final hh = target.hour.toString().padLeft(2, '0');
    final mm = target.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }
}
