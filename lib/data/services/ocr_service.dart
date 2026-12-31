import 'dart:io';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;

/// 本地离线中文 OCR 服务封装（集成 ML Kit Chinese Bundled 模型，不依赖 GMS）。
/// - 内置异步串行互斥锁，防止并发调用同一原生识别器触发 Native 堆 OOM / 闪退；
/// - 超过 600KB 的原图自动降采样至 1024px JPEG 临时文件后再识别，显著降低峰值内存。
class OcrService {
  OcrService();

  static const int _compressThresholdBytes = 600 * 1024;
  static const int _ocrMaxSidePx = 1024;

  TextRecognizer? _recognizer;
  Future<void> _serialTail = Future<void>.value();

  TextRecognizer _ensureRecognizer() {
    return _recognizer ??= TextRecognizer(script: TextRecognitionScript.chinese);
  }

  Future<String> recognizeFile(File file) {
    return _runSerialized(() => _recognizeFileInternal(file));
  }

  Future<T> _runSerialized<T>(Future<T> Function() action) {
    final prev = _serialTail;
    final next = prev.catchError((_) {}).then((_) => action());
    _serialTail = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<String> _recognizeFileInternal(File file) async {
    if (!await file.exists()) return '';
    File? tempFile;
    try {
      String targetPath = file.path;
      final size = await file.length();
      if (size > _compressThresholdBytes) {
        final compressed = await FlutterImageCompress.compressWithFile(
          file.absolute.path,
          minWidth: _ocrMaxSidePx,
          minHeight: _ocrMaxSidePx,
          quality: 82,
          format: CompressFormat.jpeg,
        );
        if (compressed != null && compressed.isNotEmpty) {
          tempFile = File(
            p.join(
              Directory.systemTemp.path,
              'starfolio_ocr_${DateTime.now().microsecondsSinceEpoch}.jpg',
            ),
          );
          await tempFile.writeAsBytes(compressed, flush: false);
          targetPath = tempFile.path;
        }
      }

      final inputImage = InputImage.fromFilePath(targetPath);
      final recognized = await _ensureRecognizer().processImage(inputImage);
      return recognized.text.trim();
    } catch (_) {
      // 单图 OCR 失败时降级为空文本，避免阻断分类流水线。
      return '';
    } finally {
      if (tempFile != null) {
        try {
          if (await tempFile.exists()) await tempFile.delete();
        } catch (_) {
          // 忽略临时文件清理异常
        }
      }
    }
  }

  Future<void> dispose() async {
    final recognizer = _recognizer;
    _recognizer = null;
    if (recognizer != null) {
      await recognizer.close();
    }
  }
}
