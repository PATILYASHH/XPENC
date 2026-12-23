import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// [bytes] redrawn the way Tesseract reads best: upright, level, a sensible
/// size, and dark text on plain white — as a PNG. `rupees` says that ₹ signs
/// were redrawn as `$`, for the caller to turn back in the text. Null when it isn't an image
/// `package:image` reads; the caller then gives Tesseract the original.
///
/// Tesseract picks one black/white threshold for the whole picture, so white
/// text on a green header, dark mode and a shadow across a paper bill each
/// lose lines. Here every small area is measured against its own background
/// instead. Slow enough (a second or so on a phone) to belong in an isolate.
({Uint8List png, bool rupees})? prepareForOcr(Uint8List bytes) {
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    var page = _Gray.of(_sized(img.bakeOrientation(decoded)));
    page = _flattened(page);
    final tilt = _tiltOf(page);
    if (tilt.abs() >= 0.75) page = _rotated(page, tilt);
    final rupees = _replaceRupeeSigns(page);
    return (png: img.encodePng(page.toImage(), level: 1), rupees: rupees);
  } catch (_) {
    return null;
  }
}

/// Phone screenshots are about this wide already, and read well.
const _minShortSide = 1080;
const _maxShortSide = 1600;
const _maxPixels = 6000000;

img.Image _sized(img.Image image) {
  final short = math.min(image.width, image.height);
  var scale = 1.0;
  if (short < _minShortSide) scale = math.min(3, _minShortSide / short);
  if (short > _maxShortSide) scale = _maxShortSide / short;
  // A long scrolling screenshot keeps its width as far as memory allows.
  final pixels = image.width * image.height * scale * scale;
  if (pixels > _maxPixels) scale *= math.sqrt(_maxPixels / pixels);
  if ((scale - 1).abs() < 0.02) return image;
  return img.copyResize(
    image,
    width: math.max(1, (image.width * scale).round()),
    height: math.max(1, (image.height * scale).round()),
    interpolation: scale < 1
        ? img.Interpolation.average
        : img.Interpolation.cubic,
  );
}

/// One byte of brightness a pixel.
class _Gray {
  _Gray(this.width, this.height, this.data);

  factory _Gray.of(img.Image image) {
    final rgba = image
        .convert(format: img.Format.uint8, numChannels: 4, alpha: 255)
        .getBytes(order: img.ChannelOrder.rgba);
    final data = Uint8List(image.width * image.height);
    for (var i = 0, p = 0; i < data.length; i++, p += 4) {
      final luma = (rgba[p] * 77 + rgba[p + 1] * 150 + rgba[p + 2] * 29) >> 8;
      // See-through parts of a PNG are paper, not black.
      data[i] = 255 - (((255 - luma) * rgba[p + 3]) ~/ 255);
    }
    return _Gray(image.width, image.height, data);
  }

  final int width;
  final int height;
  final Uint8List data;

  img.Image toImage() => img.Image.fromBytes(
    width: width,
    height: height,
    bytes: data.buffer,
    numChannels: 1,
  );
}

/// [src] with every area's background turned white and its text dark,
/// whichever of the two was lighter to begin with.
_Gray _flattened(_Gray src) {
  final w = src.width, h = src.height;
  final tile = math.max(16, math.min(w, h) ~/ 24);
  final cols = (w / tile).ceil(), rows = (h / tile).ceil();
  final background = Float64List(cols * rows);
  final lightText = Float64List(cols * rows);

  // Text covers the smaller part of any area, so the middle brightness is the
  // background, and the text is on whichever side reaches further from it.
  final histogram = Int32List(256);
  for (var ty = 0; ty < rows; ty++) {
    for (var tx = 0; tx < cols; tx++) {
      histogram.fillRange(0, 256, 0);
      var count = 0;
      final yEnd = math.min(h, (ty + 1) * tile);
      final xEnd = math.min(w, (tx + 1) * tile);
      for (var y = ty * tile; y < yEnd; y += 2) {
        for (var x = tx * tile; x < xEnd; x += 2) {
          histogram[src.data[y * w + x]]++;
          count++;
        }
      }
      int at(double share) {
        var left = (count * share).floor();
        for (var v = 0; v < 256; v++) {
          left -= histogram[v];
          if (left < 0) return v;
        }
        return 255;
      }

      final middle = at(0.5);
      background[ty * cols + tx] = middle.toDouble();
      lightText[ty * cols + tx] =
          (at(0.98) - middle).toDouble() - (middle - at(0.02));
    }
  }

  // A tile filled by one thick digit takes its neighbours' background.
  final smooth = Float64List(cols * rows);
  final polarity = Float64List(cols * rows);
  final near = <double>[];
  for (var ty = 0; ty < rows; ty++) {
    for (var tx = 0; tx < cols; tx++) {
      near.clear();
      var sum = 0.0;
      for (var y = math.max(0, ty - 1); y <= math.min(rows - 1, ty + 1); y++) {
        for (
          var x = math.max(0, tx - 1);
          x <= math.min(cols - 1, tx + 1);
          x++
        ) {
          near.add(background[y * cols + x]);
          sum += lightText[y * cols + x];
        }
      }
      near.sort();
      smooth[ty * cols + tx] = near[near.length ~/ 2];
      polarity[ty * cols + tx] = sum;
    }
  }

  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    final fy = ((y + 0.5) / tile - 0.5).clamp(0.0, rows - 1.0);
    final y0 = fy.floor(), y1 = math.min(rows - 1, y0 + 1);
    final dy = fy - y0;
    final tileRow = (y ~/ tile) * cols;
    for (var x = 0; x < w; x++) {
      final fx = ((x + 0.5) / tile - 0.5).clamp(0.0, cols - 1.0);
      final x0 = fx.floor(), x1 = math.min(cols - 1, x0 + 1);
      final dx = fx - x0;
      final a = smooth[y0 * cols + x0], b = smooth[y0 * cols + x1];
      final c = smooth[y1 * cols + x0], d = smooth[y1 * cols + x1];
      final own = smooth[tileRow + x ~/ tile];
      // Blend a shadow's slope, but keep a header's hard edge hard.
      final hardEdge =
          (a - own).abs() > 40 ||
          (b - own).abs() > 40 ||
          (c - own).abs() > 40 ||
          (d - own).abs() > 40;
      final paper = hardEdge
          ? own
          : (a * (1 - dx) + b * dx) * (1 - dy) + (c * (1 - dx) + d * dx) * dy;
      final v = src.data[y * w + x];
      final ink = polarity[tileRow + x ~/ tile] > 0
          ? (v - paper) / math.max(40, 255 - paper)
          : (paper - v) / math.max(40, paper);
      out[y * w + x] = (255 * (1 - ink * 1.25)).round().clamp(0, 255);
    }
  }
  return _Gray(w, h, out);
}

const _maxTilt = 10.0;

/// How many degrees clockwise the lines of text lean. Level lines pile their
/// ink into few rows, so the best angle is the one with the sharpest rows.
double _tiltOf(_Gray page) {
  final step = math.max(1, math.min(page.width, page.height) ~/ 540);
  final xs = <int>[], ys = <int>[];
  for (var y = 0; y < page.height; y += step) {
    for (var x = 0; x < page.width; x += step) {
      if (page.data[y * page.width + x] < 110) {
        xs.add(x ~/ step);
        ys.add(y ~/ step);
      }
    }
  }
  if (xs.length < 200) return 0;
  final reach = page.width ~/ step;
  final bins = Int32List(page.height ~/ step + 2 * reach + 2);

  double sharpness(double degrees) {
    final slope = math.tan(degrees * math.pi / 180);
    bins.fillRange(0, bins.length, 0);
    for (var i = 0; i < xs.length; i++) {
      bins[(ys[i] - xs[i] * slope).round() + reach]++;
    }
    var score = 0.0;
    for (var i = 1; i < bins.length; i++) {
      final change = (bins[i] - bins[i - 1]).toDouble();
      score += change * change;
    }
    return score;
  }

  final level = sharpness(0);
  var best = 0.0, bestScore = level;
  void tryAngle(double angle) {
    final score = sharpness(angle);
    if (score > bestScore) {
      best = angle;
      bestScore = score;
    }
  }

  for (var a = -_maxTilt; a <= _maxTilt; a += 1) {
    tryAngle(a);
  }
  final coarse = best;
  for (var a = coarse - 0.75; a <= coarse + 0.75; a += 0.25) {
    tryAngle(a);
  }
  // A screenshot is level; don't turn one on a coin toss.
  return bestScore > level * 1.15 ? best : 0;
}

_Gray _rotated(_Gray src, double degrees) {
  final w = src.width, h = src.height;
  final angle = degrees * math.pi / 180;
  final cos = math.cos(angle), sin = math.sin(angle);
  final cx = w / 2, cy = h / 2;
  final out = Uint8List(w * h)..fillRange(0, w * h, 255);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final sx = cx + (x - cx) * cos - (y - cy) * sin;
      final sy = cy + (x - cx) * sin + (y - cy) * cos;
      final x0 = sx.floor(), y0 = sy.floor();
      if (x0 < 0 || y0 < 0 || x0 + 1 >= w || y0 + 1 >= h) continue;
      final dx = sx - x0, dy = sy - y0;
      final i = y0 * w + x0;
      final top = src.data[i] * (1 - dx) + src.data[i + 1] * dx;
      final bottom = src.data[i + w] * (1 - dx) + src.data[i + w + 1] * dx;
      out[y * w + x] = (top * (1 - dy) + bottom * dy).round();
    }
  }
  return _Gray(w, h, out);
}

/// Redraws every ₹ in front of a number as a `$`; true if there was one.
///
/// Tesseract's English model has no ₹. It guesses the nearest thing it knows,
/// and that is often a digit: ₹1,899 comes out as 21,899 or 71,899, which no
/// later step can tell from a real amount. It does know `$`.
bool _replaceRupeeSigns(_Gray page) {
  final w = page.width;
  final shapes = _shapesOn(page);
  var found = false;
  for (final s in shapes) {
    if (!_isRupee(page, s) || !_startsNumber(s, shapes)) continue;
    // Out to the soft edges, which the shape itself leaves out.
    for (var y = math.max(0, s.top - 2); y <= s.bottom + 2; y++) {
      if (y >= page.height) break;
      final int from = y * w + math.max(0, s.left - 2);
      final int to = y * w + math.min(w - 1, s.right + 1);
      page.data.fillRange(from, to + 1, 255);
    }
    _drawDollar(page, s);
    found = true;
  }
  return found;
}

/// The box around one connected blob of ink.
class _Shape {
  _Shape(this.left, this.top, this.right, this.bottom);
  int left, top, right, bottom;
  int get width => right - left + 1;
  int get height => bottom - top + 1;
}

const _ink = 128;

/// Every blob of ink that is the size of a character.
List<_Shape> _shapesOn(_Gray page) {
  final w = page.width, h = page.height, data = page.data;
  final seen = Uint8List(w * h);
  final stack = <int>[];
  final shapes = <_Shape>[];
  for (var start = 0; start < data.length; start++) {
    if (seen[start] != 0 || data[start] >= _ink) continue;
    seen[start] = 1;
    stack.add(start);
    final s = _Shape(w, h, 0, 0);
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      final x = i % w, y = i ~/ w;
      if (x < s.left) s.left = x;
      if (x > s.right) s.right = x;
      if (y < s.top) s.top = y;
      if (y > s.bottom) s.bottom = y;
      for (var ny = math.max(0, y - 1); ny <= math.min(h - 1, y + 1); ny++) {
        for (var nx = math.max(0, x - 1); nx <= math.min(w - 1, x + 1); nx++) {
          final n = ny * w + nx;
          if (seen[n] != 0 || data[n] >= _ink) continue;
          seen[n] = 1;
          stack.add(n);
        }
      }
    }
    if (s.height >= 12 && s.height <= h ~/ 6 && s.width <= s.height * 2) {
      shapes.add(s);
    }
  }
  return shapes;
}

/// Two bars across the full width in the top half, and nothing as wide below
/// them. No digit or capital has that: 7 and T have one bar, E and F have
/// their second one at the middle.
bool _isRupee(_Gray page, _Shape s) {
  final ratio = s.width / s.height;
  if (ratio < 0.4 || ratio > 1.0) return false;
  final bars = <double>[];
  var inBar = false;
  for (var y = s.top; y <= s.bottom; y++) {
    var run = 0, longest = 0;
    for (var x = s.left; x <= s.right; x++) {
      run = page.data[y * page.width + x] < _ink ? run + 1 : 0;
      if (run > longest) longest = run;
    }
    final share = longest / s.width;
    final depth = (y - s.top) / s.height;
    if (share >= 0.8) {
      if (!inBar) bars.add(depth);
      inBar = true;
    } else {
      inBar = false;
      if (depth > 0.62 && share > 0.6) return false;
    }
  }
  return bars.length == 2 &&
      bars[0] <= 0.08 &&
      bars[1] >= 0.14 &&
      bars[1] <= 0.4;
}

/// Something digit-sized stands right after [s], on the same line.
bool _startsNumber(_Shape s, List<_Shape> all) => all.any(
  (o) =>
      o.left > s.right - 2 &&
      o.left - s.right < s.height * 0.8 &&
      (o.top - s.top).abs() < s.height * 0.3 &&
      (o.bottom - s.bottom).abs() < s.height * 0.3,
);

void _drawDollar(_Gray page, _Shape s) {
  final glyph = img.arial48.characters[36]!.image;
  // The glyph's own ink box.
  var l = glyph.width, t = glyph.height, r = 0, b = 0;
  for (final p in glyph) {
    if (p.a < 100) continue;
    l = math.min(l, p.x);
    r = math.max(r, p.x);
    t = math.min(t, p.y);
    b = math.max(b, p.y);
  }
  for (var y = 0; y < s.height; y++) {
    for (var x = 0; x < s.width; x++) {
      final p = glyph.getPixelInterpolate(
        l + (x + 0.5) * (r - l + 1) / s.width - 0.5,
        t + (y + 0.5) * (b - t + 1) / s.height - 0.5,
        interpolation: img.Interpolation.linear,
      );
      page.data[(s.top + y) * page.width + s.left + x] =
          255 - p.a.round().clamp(0, 255);
    }
  }
}
