import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/core/widgets/color_swatch_picker.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';

/// GitHub #237: more colours, and ＋ at the end to make one's own — which
/// then sits with the rest wherever colours are picked.
void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> pump(
    WidgetTester tester, {
    required int selected,
    required ValueChanged<int> onChanged,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: ColorSwatchPicker(
                selected: selected,
                onChanged: onChanged,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  Finder dot(int argb) => find.byKey(Key('color-${argb.toRadixString(16)}'));

  test('more colours than before, the old eight first', () {
    expect(kSwatchColors.length, greaterThanOrEqualTo(16));
    expect(kSwatchColors.take(8), [
      0xFF16A34A,
      0xFF2563EB,
      0xFFDC2626,
      0xFFA855F7,
      0xFFF97316,
      0xFF0EA5E9,
      0xFF78716C,
      0xFFEC4899,
    ]);
    expect(kSwatchColors.toSet(), hasLength(kSwatchColors.length));
  });

  testWidgets('every preset is offered, and ＋ makes a colour by hex', (
    tester,
  ) async {
    int? picked;
    await pump(tester, selected: kSwatchColors.first, onChanged: (c) => picked = c);
    for (final c in kSwatchColors) {
      expect(dot(c), findsOneWidget);
    }

    // ＋ sits at the end of the row: swipe to it.
    await tester.ensureVisible(find.byKey(const Key('color-custom')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('color-custom')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('custom-color-hex')), '123456');
    await tester.pump();
    await tester.tap(find.byKey(const Key('custom-color-use')));
    await tester.pumpAndSettle();
    expect(picked, 0xFF123456);
    await unmount(tester);
  });

  testWidgets('a colour of one\'s own already in use is offered again', (
    tester,
  ) async {
    await tester.runAsync(
      () => db.addTag(name: 'Mine', colorValue: 0xFF123456),
    );
    await pump(tester, selected: kSwatchColors.first, onChanged: (_) {});
    expect(dot(0xFF123456), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a picked colour outside the row still leads it', (
    tester,
  ) async {
    await pump(tester, selected: 0xFFABCDEF, onChanged: (_) {});
    expect(dot(0xFFABCDEF), findsOneWidget);
    await unmount(tester);
  });
}
