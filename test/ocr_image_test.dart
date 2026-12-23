import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:xpenc/features/message_capture/ocr_image.dart';

final _white = img.ColorRgb8(255, 255, 255);
final _black = img.ColorRgb8(20, 20, 20);

img.Image _page([img.Color? color]) {
  final page = img.Image(width: 1100, height: 1100);
  return img.fill(page, color: color ?? _white);
}

/// A ₹ as every font draws it: two bars across, a bowl, a leg.
void _rupee(img.Image page, int x, int y) {
  void bar(int top) => img.fillRect(
    page, x1: x, y1: top, x2: x + 23, y2: top + 3, color: _black);
  bar(y);
  bar(y + 9);
  img.fillRect(page, x1: x + 12, y1: y, x2: x + 16, y2: y + 18, color: _black);
  img.fillRect(page, x1: x, y1: y + 16, x2: x + 12, y2: y + 18, color: _black);
  img.drawLine(
    page, x1: x + 2, y1: y + 18, x2: x + 16, y2: y + 34,
    color: _black, thickness: 4);
}

void main() {
  test('something that is not an image is left to the caller', () {
    expect(prepareForOcr(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('white text on a coloured header and dark text below it both end up '
      'dark on white', () {
    final page = _page();
    img.fillRect(
      page, x1: 0, y1: 0, x2: 1100, y2: 300, color: img.ColorRgb8(27, 138, 63));
    img.drawString(page, 'Transaction Successful',
        font: img.arial48, x: 100, y: 120, color: _white);
    img.drawString(page, 'Shree Foods',
        font: img.arial48, x: 100, y: 600, color: _black);

    final out = img.decodePng(prepareForOcr(img.encodePng(page))!.png)!;

    expect(out.getPixel(20, 20).r, greaterThan(240));
    expect(out.getPixel(20, 800).r, greaterThan(240));
    int darkIn(int top, int bottom) => [
      for (var y = top; y < bottom; y++)
        for (var x = 100; x < 700; x++)
          if (out.getPixel(x, y).r < 100) 1,
    ].length;
    expect(darkIn(120, 170), inInclusiveRange(1500, 12000));
    expect(darkIn(600, 650), inInclusiveRange(800, 12000));
  });

  test('a rupee sign before a number is redrawn', () {
    final page = _page();
    _rupee(page, 100, 206);
    img.drawString(page, '1899',
        font: img.arial48, x: 128, y: 200, color: _black);
    expect(prepareForOcr(img.encodePng(page))!.rupees, isTrue);
  });

  test('digits and capitals are not mistaken for one', () {
    final page = _page();
    img.drawString(page, '7012345689 27 72 T20 E5 F7 R2 P3 Z4',
        font: img.arial48, x: 40, y: 200, color: _black);
    expect(prepareForOcr(img.encodePng(page))!.rupees, isFalse);
  });
}
