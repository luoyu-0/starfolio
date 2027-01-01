import 'package:flutter/services.dart';

/// 外部 App 拉起星匣选图/选视频时的请求参数。
class ExternalPickerRequest {
  const ExternalPickerRequest({
    required this.isPickerMode,
    this.allowMultiple = false,
    this.acceptImages = true,
    this.acceptVideos = false,
  });

  static const ExternalPickerRequest none = ExternalPickerRequest(
    isPickerMode: false,
  );

  final bool isPickerMode;
  final bool allowMultiple;
  final bool acceptImages;
  final bool acceptVideos;

  factory ExternalPickerRequest.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null || map['isPickerMode'] != true) {
      return none;
    }
    final acceptImages = map['acceptImages'] != false;
    final acceptVideos = map['acceptVideos'] == true;
    return ExternalPickerRequest(
      isPickerMode: true,
      allowMultiple: map['allowMultiple'] == true,
      acceptImages: acceptImages || !acceptVideos,
      acceptVideos: acceptVideos,
    );
  }
}

/// 外部选图结果回传通道（`com.starfolio.album/external_picker`）。
class ExternalPickerService {
  const ExternalPickerService({MethodChannel? channel})
      : _channel = channel ?? _defaultChannel;

  static const MethodChannel _defaultChannel =
      MethodChannel('com.starfolio.album/external_picker');

  final MethodChannel _channel;

  Future<ExternalPickerRequest> getPickerRequest() async {
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'getPickerRequest',
      );
      return ExternalPickerRequest.fromMap(raw);
    } catch (_) {
      return ExternalPickerRequest.none;
    }
  }

  Future<bool> completePick(
    List<({String mediaStoreId, String mimeType, bool isVideo})> items,
  ) async {
    final payload = <Map<String, dynamic>>[];
    for (final item in items) {
      final id = item.mediaStoreId.trim();
      if (id.isEmpty) continue;
      final isVideo = item.isVideo ||
          item.mimeType.trim().toLowerCase().startsWith('video/');
      payload.add({
        'mediaStoreId': id,
        'mimeType': item.mimeType.trim().isNotEmpty
            ? item.mimeType.trim()
            : (isVideo ? 'video/*' : 'image/*'),
        'isVideo': isVideo,
      });
    }
    if (payload.isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'completePick',
            {'items': payload},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancelPick() async {
    try {
      await _channel.invokeMethod<bool>('cancelPick');
    } catch (_) {}
  }
}
