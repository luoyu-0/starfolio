import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// 本地离线中文 OCR 服务封装（集成 ML Kit Chinese Bundled 模型，不依赖 GMS）。
class OcrService {
  OcrService();

  TextRecognizer? _recognizer;

  TextRecognizer _ensureRecognizer() {
    return _recognizer ??= TextRecognizer(script: TextRecognitionScript.chinese);
  }

  Future<String> recognizeFile(File file) async {
    if (!await file.exists()) return '';
    try {
      final inputImage = InputImage.fromFilePath(file.path);
      final recognized = await _ensureRecognizer().processImage(inputImage);
      return recognized.text.trim();
    } catch (_) {
      // 单图 OCR 失败时降级为空文本，避免阻断分类流水线。
      return '';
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
