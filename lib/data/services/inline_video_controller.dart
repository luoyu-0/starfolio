import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 应用内视频截取当前帧存图结果。
class VideoFrameCaptureResult {
  const VideoFrameCaptureResult({
    required this.ok,
    this.savedPath,
    this.mediaStoreId,
    this.displayName,
    this.positionMs = 0,
    this.width = 0,
    this.height = 0,
    this.errorMessage,
  });

  final bool ok;
  final String? savedPath;
  final String? mediaStoreId;
  final String? displayName;
  final int positionMs;
  final int width;
  final int height;
  final String? errorMessage;
}

/// 零第三方依赖的 Android 原生应用内视频播放控制器（基于 `TextureRegistry` + `MediaPlayer`）。
class InlineVideoController extends ChangeNotifier {
  InlineVideoController({MethodChannel? channel})
      : _channel = channel ?? _defaultChannel;

  static const MethodChannel _defaultChannel =
      MethodChannel('com.starfolio.album/video_player');
  static final Map<int, InlineVideoController> _instances = {};
  static bool _nativeHandlerAttached = false;

  static void _ensureNativeHandler() {
    if (_nativeHandlerAttached) return;
    _nativeHandlerAttached = true;
    _defaultChannel.setMethodCallHandler((call) async {
      if (call.method == 'onCompleted') {
        final args = call.arguments;
        if (args is Map) {
          final tid = (args['textureId'] as num?)?.toInt();
          final dur = (args['durationMs'] as num?)?.toInt();
          if (tid != null) {
            _instances[tid]?._handleNativeCompleted(dur);
          }
        }
      }
    });
  }

  final MethodChannel _channel;
  final ValueNotifier<int> positionMsNotifier = ValueNotifier<int>(0);
  Timer? _pollTimer;
  bool _disposed = false;
  bool _polling = false;
  bool _pollingEnabled = true;

  int? _textureId;
  bool _isInitializing = false;
  bool _isReady = false;
  bool _isPlaying = false;
  bool _isMuted = false;
  bool _isCompleted = false;
  int _positionMs = 0;
  int _durationMs = 0;
  double _aspectRatio = 16 / 9;
  int _rotationDegrees = 0;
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
  int get rotationDegrees => _rotationDegrees;
  int get quarterTurns => ((_rotationDegrees % 360) + 360) % 360 ~/ 90;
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
      if (identical(_channel, _defaultChannel)) {
        _ensureNativeHandler();
        _instances[tid] = this;
      }
      final w = (raw['width'] as num?)?.toDouble() ?? 0;
      final h = (raw['height'] as num?)?.toDouble() ?? 0;
      if (w > 0 && h > 0) {
        _aspectRatio = (w / h).clamp(0.25, 4.0);
      }
      final rot = (raw['rotationDegrees'] as num?)?.toInt() ?? 0;
      _rotationDegrees = ((rot % 360) + 360) % 360;
      final dur = (raw['durationMs'] as num?)?.toInt() ?? 0;
      if (dur > 0) {
        _durationMs = dur;
      }
      _isPlaying = raw['isPlaying'] == true;
      _isMuted = raw['isMuted'] == true;
      _isCompleted = false;
      _setPositionMs(0);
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
    _setPositionMs(clamped);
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

  /// 截取当前播放进度的高清视频帧并写入相册（`Pictures/Starfolio/Frames/`）。
  Future<VideoFrameCaptureResult> captureCurrentFrame({int? positionMs}) async {
    final tid = _textureId;
    if (_disposed || !_isReady || tid == null) {
      return const VideoFrameCaptureResult(
        ok: false,
        errorMessage: '视频尚未就绪，暂无法截帧',
      );
    }
    final targetPosMs = (positionMs ?? _positionMs).clamp(
      0,
      _durationMs > 0 ? _durationMs : (1 << 30),
    );
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'captureCurrentFrame',
        <String, dynamic>{
          'playerId': tid,
          'textureId': tid,
          'positionMs': targetPosMs,
        },
      );
      if (raw == null) {
        return const VideoFrameCaptureResult(
          ok: false,
          errorMessage: '截取当前帧失败',
        );
      }
      final ok = raw['ok'] == true;
      return VideoFrameCaptureResult(
        ok: ok,
        savedPath: raw['savedPath'] as String?,
        mediaStoreId: raw['mediaStoreId'] as String?,
        displayName: raw['displayName'] as String?,
        positionMs: (raw['positionMs'] as num?)?.toInt() ?? targetPosMs,
        width: (raw['width'] as num?)?.toInt() ?? 0,
        height: (raw['height'] as num?)?.toInt() ?? 0,
        errorMessage: raw['error'] as String?,
      );
    } on PlatformException catch (e) {
      return VideoFrameCaptureResult(
        ok: false,
        errorMessage: e.message?.trim().isNotEmpty == true
            ? e.message!.trim()
            : '截取当前帧失败',
      );
    } catch (_) {
      return const VideoFrameCaptureResult(
        ok: false,
        errorMessage: '截取当前帧失败',
      );
    }
  }

  /// 控制条显隐切换时按需启停进度轮询，避免无 UI 展示时浪费主线程与 IPC。
  void setProgressPollingEnabled(bool enabled) {
    if (_pollingEnabled == enabled) return;
    _pollingEnabled = enabled;
    _syncPollTimer();
    if (enabled && _isReady && _isPlaying && !_disposed) {
      unawaited(_pollState());
    }
  }

  void _setPositionMs(int value) {
    _positionMs = value;
    if (!_disposed && positionMsNotifier.value != value) {
      positionMsNotifier.value = value;
    }
  }

  void _handleNativeCompleted(int? nativeDurationMs) {
    if (_disposed) return;
    var stateChanged = !_isCompleted || _isPlaying;
    if (nativeDurationMs != null &&
        nativeDurationMs > 0 &&
        nativeDurationMs != _durationMs) {
      _durationMs = nativeDurationMs;
      stateChanged = true;
    }
    _isCompleted = true;
    _isPlaying = false;
    if (_durationMs > 0) {
      _setPositionMs(_durationMs);
    }
    _syncPollTimer();
    if (stateChanged) {
      _safeNotify();
    }
  }

  void _applyStateMap(Map<dynamic, dynamic>? raw, {bool? fallbackPlaying}) {
    if (raw == null) {
      if (fallbackPlaying != null && _isPlaying != fallbackPlaying) {
        _isPlaying = fallbackPlaying;
        _syncPollTimer();
        _safeNotify();
      }
      return;
    }
    var majorChanged = false;
    final pos = (raw['positionMs'] as num?)?.toInt();
    final dur = (raw['durationMs'] as num?)?.toInt();
    if (dur != null && dur > 0 && dur != _durationMs) {
      _durationMs = dur;
      majorChanged = true;
    }
    if (pos != null) {
      _setPositionMs(_durationMs > 0 ? pos.clamp(0, _durationMs) : pos);
    }
    if (raw.containsKey('isPlaying')) {
      final nextPlaying = raw['isPlaying'] == true;
      if (nextPlaying != _isPlaying) {
        _isPlaying = nextPlaying;
        majorChanged = true;
      }
    } else if (fallbackPlaying != null && fallbackPlaying != _isPlaying) {
      _isPlaying = fallbackPlaying;
      majorChanged = true;
    }
    if (raw.containsKey('isCompleted')) {
      final nextCompleted = raw['isCompleted'] == true;
      if (nextCompleted != _isCompleted) {
        _isCompleted = nextCompleted;
        majorChanged = true;
      }
    }
    if (raw.containsKey('isMuted')) {
      final nextMuted = raw['isMuted'] == true;
      if (nextMuted != _isMuted) {
        _isMuted = nextMuted;
        majorChanged = true;
      }
    }
    if (_isCompleted) {
      if (_isPlaying) {
        _isPlaying = false;
        majorChanged = true;
      }
      if (_durationMs > 0) _setPositionMs(_durationMs);
    }
    _syncPollTimer();
    if (majorChanged) {
      _safeNotify();
    }
  }

  void _syncPollTimer() {
    if (_isPlaying && _pollingEnabled && !_disposed) {
      _pollTimer ??= Timer.periodic(
        const Duration(milliseconds: 400),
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
      _instances.remove(tid);
      unawaited(_invokeDispose(tid));
    }
    positionMsNotifier.dispose();
    super.dispose();
  }
}
