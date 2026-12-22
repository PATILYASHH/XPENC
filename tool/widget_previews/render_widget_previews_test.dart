// Draws the pictures the ring widgets show in the launcher's widget picker
// (android/app/src/main/res/drawable-nodpi/widget_preview_budget_ring*.png),
// with the very code that draws them on the home screen — so a change to
// WidgetCharts shows in the picker too once this is run again:
//
//   flutter test tool/widget_previews/render_widget_previews_test.dart
//
// Fonts come from the Flutter SDK: a test has no platform font of its own.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/home_widget/widget_charts.dart';

const _out = 'android/app/src/main/res/drawable-nodpi';

/// Sample budgets, close to the sketch in GitHub #256.
const _samples = <RingSlice>[
  (color: Color(0xFFE11D74), icon: Icons.restaurant_rounded, fraction: 0.84),
  (color: Color(0xFFF59E0B), icon: Icons.shopping_bag_rounded, fraction: 0.6),
  (color: Color(0xFF2563EB), icon: Icons.flight_rounded, fraction: 0.36),
  (color: Color(0xFF16A34A), icon: Icons.receipt_long_rounded, fraction: 1.0),
  (color: Color(0xFF7C3AED), icon: Icons.movie_rounded, fraction: 0.2),
];

Future<void> _font(String family, String file) async {
  final root = Platform.environment['FLUTTER_ROOT']!;
  final bytes = File(
    '$root/bin/cache/artifacts/material_fonts/$file',
  ).readAsBytesSync();
  await (FontLoader(
    family,
  )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
}

void main() {
  testWidgets('renders the ring widget previews', (tester) async {
    await tester.runAsync(() async {
      await _font('Roboto', 'Roboto-Black.ttf');
      await _font('MaterialIcons', 'MaterialIcons-Regular.otf');
      WidgetCharts.fontFamily = 'Roboto';

      final ring = await WidgetCharts.png(
        (c, box) => WidgetCharts.paintBudgetRing(c, box, _samples),
      );
      File('$_out/widget_preview_budget_ring.png').writeAsBytesSync(ring);

      final rings = await WidgetCharts.png(
        (c, box) => WidgetCharts.paintRings(c, box, _samples.take(3).toList()),
      );
      File('$_out/widget_preview_budget_rings.png').writeAsBytesSync(rings);
    });
  });
}
