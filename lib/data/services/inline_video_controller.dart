import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 零第三方依赖的 Android 原生应用内视频播放控制器（基于 `TextureRegistry` + `MediaPlayer`）。
class InlineVideoController extends ChangeNotifier {
  InlineVideoController({MethodChannel? channel})
      : _channel = channel ?? _defaultChannel;

  static const MethodChannel _defaultChannel =
      MethodChannel('com.starfolio.album/video_player');

  final MethodChannel _channel;
  Timer? _pollTimer;
  bool _disposed = false;
  bool _polling = false;

  int? _textureId;
  bool _isInitializing = false;
  bool _isReady = false;
  bool _isPlaying = false;
  bool _isMuted = false;
  bool _isCompleted = false;
  int _positionMs = 0;
  int _durationMs = 0;
  double _aspectRatio = 16 / 9;
  String? _errorMessage;

  int? get textureId => _textureId;
  bool get isInitializing => _isInitializing;
  bool get isReady => _isReady;
  bool get isPlaying => _isPlaying;
  bool get isMuted => _isMuted;
  bool get isCompleted => _isCompleted;
  int get positionMs => _positionMs;
  int get durationMs => _durationMs;
  double get aspectRatio => _aspectRatio;
  String? get errorMessage => _errorMessage;

  Future<void> initialize({
    String? mediaStoreId,
    String? filePath,
    double? fallbackAspectRatio,
    int fallbackDurationMs = 0,
    bool autoPlay = true,
  }) async {
    if (_disposed || _isInitializing || _isReady) return;
    _isInitializing = true;
    _errorMessage = null;
    if (fallbackAspectRatio != null &&
        fallbackAspectRatio.isFinite &&
        fallbackAspectRatio > 0) {
      _aspectRatio = fallbackAspectRatio;
    }
    if (fallbackDurationMs > 0) {
      _durationMs = fallbackDurationMs;
    }
    _safeNotify();

    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'create',
        {
          if (mediaStoreId != null && mediaStoreId.trim().isNotEmpty)
            'mediaStoreId': mediaStoreId.trim(),
          if (filePath != null && filePath.trim().isNotEmpty)
            'filePath': filePath.trim(),
          'autoPlay': autoPlay,
        },
      );
      if (_disposed) {
        final tid = (raw?['textureId'] as num?)?.toInt();
        if (tid != null) {
          unawaited(_invokeDispose(tid));
        }
        return;
      }
      if (raw == null) {
        _errorMessage = '未能初始化视频播放器';
        _isInitializing = false;
        _safeNotify();
        return;
      }
      final tid = (raw['textureId'] as num?)?.toInt();
      if (tid == null) {
        _errorMessage = '原生视频纹理创建失败';
        _isInitializing = false;
        _safeNotify();
        return;
      }
      _textureId = tid;
      final w = (raw['width'] as num?)?.toDouble() ?? 0;
      final h = (raw['height'] as num?)?.toDouble() ?? 0;
      if (w > 0 && h > 0) {
        _aspectRatio = (w / h).clamp(0.25, 4.0);
      }
      final dur = (raw['durationMs'] as num?)?.toInt() ?? 0;
      if (dur > 0) {
        _durationMs = dur;
      }
      _isPlaying = raw['isPlaying'] == true;
      _isMuted = raw['isMuted'] == true;
      _isCompleted = false;
      _positionMs = 0;
      _isReady = true;
      _isInitializing = false;
      _syncPollTimer();
      _safeNotify();
    } on PlatformException catch (e) {
      if (_disposed) return;
      _isInitializing = false;
      _errorMessage = e.message?.trim().isNotEmpty == true
          ? e.message!.trim()
          : '视频播放失败，可尝试使用外部播放器打开';
      _safeNotify();
    } catch (_) {
      if (_disposed) return;
      _isInitializing = false;
      _errorMessage = '视频播放失败，可尝试使用外部播放器打开';
      _safeNotify();
    }
  }

  Future<void> play() async {
    final tid = _textureId;
    if (_disposed || !_isReady || tid == null) return;
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'play',
        {'textureId': tid},
      );
      if (_disposed) return;
      _applyStateMap(raw, fallbackPlaying: true);
    } catch (_) {}
  }

  Future<void> pause() async {
    final tid = _textureId;
    if (_disposed || !_isReady || tid == null) return;
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'pause',
        {'textureId': tid},
      );
      if (_disposed) return;
      _applyStateMap(raw, fallbackPlaying: false);
    } catch (_) {}
  }

  Future<void> togglePlayPause() {
    if (_isPlaying && !_isCompleted) {
      return pause();
    }
    return play();
  }

  Future<void> seekTo(int positionMs) async {
    final tid = _textureId;
    if (_disposed || !_isReady || tid == null) return;
    final clamped =
        _durationMs > 0 ? positionMs.clamp(0, _durationMs) : positionMs.clamp(0, 1 << 30);
    _positionMs = clamped;
    _safeNotify();
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'seekTo',
        {'textureId': tid, 'positionMs': clamped},
      );
      if (_disposed) return;
      _applyStateMap(raw);
    } catch (_) {}
  }

  Future<void> toggleMute() async {
    final tid = _textureId;
    if (_disposed || !_isReady || tid == null) return;
    final targetMuted = !_isMuted;
    _isMuted = targetMuted;
    _safeNotify();
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'setMuted',
        {'textureId': tid, 'muted': targetMuted},
      );
      if (_disposed) return;
      _applyStateMap(raw);
    } catch (_) {}
  }

  void _applyStateMap(Map<dynamic, dynamic>? raw, {bool? fallbackPlaying}) {
    if (raw == null) {
      if (fallbackPlaying != null) {
        _isPlaying = fallbackPlaying;
        _syncPollTimer();
        _safeNotify();
      }
      return;
    }
    final pos = (raw['positionMs'] as num?)?.toInt();
    final dur = (raw['durationMs'] as num?)?.toInt();
    if (dur != null && dur > 0) _durationMs = dur;
    if (pos != null) {
      _positionMs = _durationMs > 0 ? pos.clamp(0, _durationMs) : pos;
    }
    if (raw.containsKey('isPlaying')) {
      _isPlaying = raw['isPlaying'] == true;
    } else if (fallbackPlaying != null) {
      _isPlaying = fallbackPlaying;
    }
    if (raw.containsKey('isCompleted')) {
      _isCompleted = raw['isCompleted'] == true;
    }
    if (raw.containsKey('isMuted')) {
      _isMuted = raw['isMuted'] == true;
    }
    if (_isCompleted) {
      _isPlaying = false;
      if (_durationMs > 0) _positionMs = _durationMs;
    }
    _syncPollTimer();
    _safeNotify();
  }

  void _syncPollTimer() {
    if (_isPlaying && !_disposed) {
      _pollTimer ??= Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => _pollState(),
      );
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _pollState() async {
    final tid = _textureId;
    if (_disposed || !_isReady || tid == null || _polling) return;
    _polling = true;
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'getState',
        {'textureId': tid},
      );
      if (_disposed) return;
      _applyStateMap(raw);
    } catch (_) {
    } finally {
      _polling = false;
    }
  }

  Future<void> _invokeDispose(int tid) async {
    try {
      await _channel.invokeMethod<bool>('dispose', {'textureId': tid});
    } catch (_) {}
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    final tid = _textureId;
    _textureId = null;
    if (tid != null) {
      unawaited(_invokeDispose(tid));
    }
    super.dispose();
  }
}
