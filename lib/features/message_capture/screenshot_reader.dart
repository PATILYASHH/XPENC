import '../../data/tables.dart';
import 'ocr_service.dart';
import 'parser/bank_message.dart';
import 'parser/screenshot_parser.dart';

/// Reads a payment screenshot or a photo of a bill: the text on it, and the
/// transaction in that text.
///
/// If the cleaned-up image gives no transaction, the untouched one gets a
/// try — clean-up helps nearly always, but not always.
Future<({RawMessage message, ParseResult result})> readScreenshot(
  String path, {
  OcrService ocr = const OcrService(),
  ScreenshotParser parser = const ScreenshotParser(),
}) async {
  final now = DateTime.now();
  RawMessage messageOf(String text) => RawMessage(
    body: text,
    sender: 'Screenshot',
    receivedAt: now,
    source: MessageSourceKind.screenshot,
  );

  final first = messageOf(await ocr.recognizeText(path));
  final result = parser.parse(first);
  // A failed payment was read fine; there is just nothing to add.
  if (result is! Rejected || result.reason == RejectReason.declined) {
    return (message: first, result: result);
  }
  try {
    final second = messageOf(await ocr.recognizeOriginal(path));
    final retried = parser.parse(second);
    if (retried is ParsedMessage || first.body.isEmpty) {
      return (message: second, result: retried);
    }
  } catch (_) {
    // The first reading stands.
  }
  return (message: first, result: result);
}
