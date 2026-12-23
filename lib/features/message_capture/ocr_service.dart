import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_tesseract_ocr/flutter_tesseract_ocr.dart';

import '../../core/platform/platform_features.dart';
import 'ocr_image.dart';

/// Recognises text in an image, entirely on-device.
///
/// Wraps Tesseract (BSD-3-Clause) via `flutter_tesseract_ocr` — not Google
/// ML Kit, which F-Droid rejects: its trained-model blobs are proprietary
/// even in the no-Play-Services "bundled" form (see GitHub #57). The English
/// model ships as an asset (`assets/tessdata/eng.traineddata`, Apache-2.0
/// from tesseract-ocr/tessdata_fast) so recognition needs no network call.
class OcrService {
  const OcrService();

  /// Returns every line of text Tesseract found in the image at [imagePath],
  /// top-to-bottom as it appears on screen — empty if none.
  ///
  /// Throws [UnsupportedError] where there's no OCR engine (iOS, see
  /// [PlatformFeatures.ocr]) — before the plugin copies its model into the
  /// app's documents folder for nothing.
  ///
  /// The image is cleaned up first ([prepareForOcr]) and read as one column
  /// of rows: left to find its own layout, Tesseract reads a bill's labels
  /// and its prices as two separate columns, or skips the prices.
  Future<String> recognizeText(String imagePath) async {
    _checkSupported();
    final prepared = await compute(
      prepareForOcr,
      await File(imagePath).readAsBytes(),
    );
    if (prepared == null) return _read(imagePath, _rows);

    final folder = await Directory.systemTemp.createTemp('xpenc_ocr_');
    try {
      final page = File('${folder.path}/page.png');
      await page.writeAsBytes(prepared.png);
      final text = await _read(page.path, _rows);
      return prepared.rupees
          ? text.replaceAllMapped(RegExp(r'\$(?=\s?\d)'), (_) => '₹')
          : text;
    } finally {
      await folder.delete(recursive: true);
    }
  }

  /// The untouched image, with Tesseract finding the layout itself — a second
  /// opinion for when [recognizeText] gave nothing usable.
  Future<String> recognizeOriginal(String imagePath) {
    _checkSupported();
    return _read(imagePath, _automatic);
  }

  // Tesseract's page segmentation modes.
  static const _rows = '4';
  static const _automatic = '3';

  void _checkSupported() {
    if (!PlatformFeatures.ocr) {
      throw UnsupportedError('On-device OCR is not available here.');
    }
  }

  Future<String> _read(String path, String layout) async {
    final text = await FlutterTesseractOcr.extractText(
      path,
      language: 'eng',
      args: {'preserve_interword_spaces': '1', 'psm': layout},
    );
    return text.trim();
  }
}
