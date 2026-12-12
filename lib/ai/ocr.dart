import 'dart:io';
import 'package:flutter_tesseract_ocr/flutter_tesseract_ocr.dart';
import 'package:image_picker/image_picker.dart';

class ScreenshotReader {
  static final ImagePicker _picker = ImagePicker();

  static Future<List<XFile>> pick() async {
    try {
      return await _picker.pickMultiImage(limit: 10, imageQuality: 85);
    } catch (_) {
      return [];
    }
  }

  static Future<String> read(List<XFile> files, void Function(int done, int total)? onProgress) async {
    final buf = StringBuffer();
    for (var i = 0; i < files.length; i++) {
      try {
        final t = await FlutterTesseractOcr.extractText(
          files[i].path,
          language: 'rus+eng',
          args: {'psm': '3', 'preserve_interword_spaces': '1'},
        );
        if (t.trim().isNotEmpty) buf.writeln(t.trim());
      } catch (_) {}
      onProgress?.call(i + 1, files.length);
      try { await File(files[i].path).delete(); } catch (_) {}
    }
    return buf.toString().trim();
  }
}
