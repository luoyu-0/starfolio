import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/data/services/external_picker_service.dart';
import 'package:starfolio/data/services/native_file_ops_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ExternalPickerRequest', () {
    test('parses single/multi image/video and fallback states', () {
      expect(ExternalPickerRequest.fromMap(null).isPickerMode, isFalse);
      expect(
        ExternalPickerRequest.fromMap({'isPickerMode': false}).isPickerMode,
        isFalse,
      );

      final singleImg = ExternalPickerRequest.fromMap({
        'isPickerMode': true,
        'allowMultiple': false,
        'acceptImages': true,
        'acceptVideos': false,
      });
      expect(singleImg.isPickerMode, isTrue);
      expect(singleImg.allowMultiple, isFalse);
      expect(singleImg.acceptImages, isTrue);
      expect(singleImg.acceptVideos, isFalse);

      final multiBoth = ExternalPickerRequest.fromMap({
        'isPickerMode': true,
        'allowMultiple': true,
        'acceptImages': true,
        'acceptVideos': true,
      });
      expect(multiBoth.allowMultiple, isTrue);
      expect(multiBoth.acceptImages, isTrue);
      expect(multiBoth.acceptVideos, isTrue);

      final videoOnly = ExternalPickerRequest.fromMap({
        'isPickerMode': true,
        'allowMultiple': false,
        'acceptImages': false,
        'acceptVideos': true,
      });
      expect(videoOnly.acceptImages, isFalse);
      expect(videoOnly.acceptVideos, isTrue);
    });
  });

  group('MethodChannel contracts', () {
    const pickerChannel = MethodChannel('com.starfolio.album/external_picker');
    const fileOpsChannel = MethodChannel('com.starfolio.album/file_ops');
    final recordedCalls = <({String channel, String method, Object? args})>[];

    setUp(() {
      recordedCalls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pickerChannel, (call) async {
        recordedCalls.add(
          (channel: pickerChannel.name, method: call.method, args: call.arguments),
        );
        if (call.method == 'getPickerRequest') {
          return {
            'isPickerMode': true,
            'allowMultiple': true,
            'acceptImages': true,
            'acceptVideos': false,
          };
        }
        return true;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(fileOpsChannel, (call) async {
        recordedCalls.add(
          (channel: fileOpsChannel.name, method: call.method, args: call.arguments),
        );
        return true;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pickerChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(fileOpsChannel, null);
    });

    test('ExternalPickerService forwards getPickerRequest, completePick, cancelPick',
        () async {
      const service = ExternalPickerService();
      final req = await service.getPickerRequest();
      expect(req.isPickerMode, isTrue);
      expect(req.allowMultiple, isTrue);

      final ok = await service.completePick(const [
        (mediaStoreId: '101', mimeType: 'image/jpeg', isVideo: false),
        (mediaStoreId: '202', mimeType: 'video/mp4', isVideo: true),
      ]);
      expect(ok, isTrue);
      await service.cancelPick();

      expect(recordedCalls.length, 3);
      expect(recordedCalls[1].method, 'completePick');
      final args = recordedCalls[1].args as Map;
      final items = args['items'] as List;
      expect(items.length, 2);
      expect((items[0] as Map)['mediaStoreId'], '101');
      expect((items[1] as Map)['isVideo'], isTrue);
      expect(recordedCalls[2].method, 'cancelPick');
    });

    test('NativeFileOpsService.shareMediaBatch forwards items payload', () async {
      const service = NativeFileOpsService();
      final ok = await service.shareMediaBatch(
        items: const [
          (mediaStoreId: '301', mimeType: 'image/png', isVideo: false),
          (mediaStoreId: '302', mimeType: 'video/mp4', isVideo: true),
        ],
        title: '分享 2 项内容',
      );
      expect(ok, isTrue);
      expect(recordedCalls.single.method, 'shareMediaBatch');
      final args = recordedCalls.single.args as Map;
      expect(args['title'], '分享 2 项内容');
      expect((args['items'] as List).length, 2);
    });
  });
}
