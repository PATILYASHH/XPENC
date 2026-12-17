import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/features/about/about_screen.dart';

/// About links to every page on xpenc.in (GitHub #258).
void main() {
  testWidgets('About lists every xpenc.in page', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: AppTheme.light, home: const AboutScreen()),
      ),
    );
    await tester.scrollUntilVisible(
      find.textContaining(RegExp('external import', caseSensitive: false)),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    for (final page in [
      'themes',
      'languages',
      'icons',
      'templates',
      'features',
      'web',
      'ios',
      'sheetconv',
      'privacy',
    ]) {
      await tester.scrollUntilVisible(
        find.text('xpenc.in/$page'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
    }
  });
}
