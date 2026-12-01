import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/widgets/app_surfaces.dart';

/// GitHub #220 — a snackbar with a button ("Saved €21.99 · Edit") never went
/// away. Flutter 3.38 makes `SnackBar.persist` default to `action != null`,
/// so every SnackBar with an action has to say `persist:` itself.
void main() {
  test('every SnackBar with an action in lib/ sets persist', () {
    final missing = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final src = entity.readAsStringSync();
      for (final m in RegExp(r'\bSnackBar\(').allMatches(src)) {
        final args = _topLevelArgs(src, m.end);
        if (RegExp(r'\baction\s*:').hasMatch(args) &&
            !RegExp(r'\bpersist\s*:').hasMatch(args)) {
          final line = '\n'.allMatches(src.substring(0, m.start)).length + 1;
          missing.add('${entity.path}:$line');
        }
      }
    }
    expect(
      missing,
      isEmpty,
      reason:
          'Add `persist: snackBarWithActionPersists` (app_surfaces.dart), or '
          'the snackbar stays on screen until the app is killed.',
    );
  });

  Future<void> showActionSnackBar(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: const Text('Saved'),
                  action: SnackBarAction(label: 'Edit', onPressed: () {}),
                  persist: snackBarWithActionPersists,
                ),
              ),
              child: const Text('show'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
  }

  testWidgets('a snackbar with an action times out', (tester) async {
    await showActionSnackBar(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsNothing);
  });

  testWidgets('it stays up while a screen reader is on', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await showActionSnackBar(tester);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
  });
}

/// The text between `SnackBar(` and its closing `)`, with anything nested in
/// brackets taken out, so only the SnackBar's own named arguments remain.
String _topLevelArgs(String src, int start) {
  final out = StringBuffer();
  var depth = 0;
  for (var i = start; i < src.length; i++) {
    final c = src[i];
    if ('([{'.contains(c)) {
      depth++;
    } else if (')]}'.contains(c)) {
      if (depth == 0) break;
      depth--;
    } else if (depth == 0) {
      out.write(c);
    }
  }
  return out.toString();
}
