import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/routing/app_router.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/core/theme/bar_page_transition.dart';
import 'package:xpenc/core/theme/theme_preset.dart';
import 'package:xpenc/core/widgets/glass_sheet.dart';
import 'package:xpenc/core/widgets/morph_dialog.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/features/categories/categories_screen.dart';
import 'package:xpenc/features/dashboard/total_money_screen.dart';
import 'package:xpenc/features/persons/person_avatar.dart';
import 'package:xpenc/features/persons/persons_screen.dart';
import 'package:xpenc/features/settings/currency_settings_screen.dart';
import 'package:xpenc/features/settings/dashboard_settings_screen.dart';

/// The Glass motion brief of 2026-10-07: the top capsule resizes to each
/// tab's buttons instead of jumping, pages opened from the top bar grow out
/// of it, New group grows out of its button, and modules link to their
/// related pages.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.setShowBottomNavLabels(false);
  });
  tearDown(() => db.close());

  final glass = AppTheme.of(
    GlassBackdrop.black.palette,
    ThemeStyle.glass.shape,
    backdrop: GlassBackdrop.black,
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> pumpApp(
    WidgetTester tester,
    ThemeData theme,
    String location,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    tester.view.padding = const FakeViewPadding(top: 120, bottom: 60);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp.router(theme: theme, routerConfig: appRouter),
      ),
    );
    appRouter.go(location);
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('Settled slides in and back, with nothing growing out of the '
      'bar', (tester) async {
    await pumpApp(tester, glass, '/persons');
    await tester.tap(find.byTooltip('Settled'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(BarPageTransition), findsNothing);
    expect(GlassBarMorph.top.progress.value, isNull);
    await settle(tester);
    expect(tester.getRect(find.byType(SettledScreen)).height, 780);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await settle(tester);
    expect(find.byType(SettledScreen), findsNothing);
    await unmount(tester);
  });

  testWidgets('New group grows out of its button into the dialog', (
    tester,
  ) async {
    await pumpApp(tester, glass, '/persons');
    await tester.tap(find.text('Group'));
    await settle(tester);
    final button = tester.getRect(find.byTooltip('New group'));

    await tester.tap(find.byTooltip('New group'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // The first frames: the dialog is the button, the body a speck in it.
    final body = find.byType(MorphDialogBody);
    expect(body, findsOneWidget);
    final early = tester.getRect(body);
    expect(
      (early.center - button.center).distance,
      lessThan(button.longestSide),
    );
    expect(early.width, lessThan(button.width * 2.5));

    await tester.pump(const Duration(milliseconds: 600));
    await settle(tester);
    final landed = tester.getRect(body);
    expect(landed.width, greaterThan(300));
    expect(landed.center.dx, closeTo(1080 / 3 / 2, 1));

    await tester.enterText(
      find.descendant(of: body, matching: find.byType(TextField)),
      'Goa Trip',
    );
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    final groups = await tester.runAsync(() => db.watchGroups().first);
    expect(groups!.map((g) => g.name), contains('Goa Trip'));
    await unmount(tester);
  });

  // The card used to open Customize dashboard; it now opens where the
  // money is, and Customize keeps its link at the dashboard's foot.
  testWidgets('tapping the Total money card opens the Total money page', (
    tester,
  ) async {
    await pumpApp(tester, AppTheme.light, '/dashboard');
    await tester.tap(find.text('Total money'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await settle(tester);
    expect(find.byType(TotalMoneyScreen), findsOneWidget);
    expect(find.byType(DashboardSettingsScreen), findsNothing);
    await unmount(tester);
  });

  testWidgets('Accounts links to Currency, Budgets to Categories', (
    tester,
  ) async {
    await pumpApp(tester, AppTheme.light, '/more/accounts');
    await tester.tap(find.widgetWithText(ActionChip, 'Currency'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await settle(tester);
    expect(find.byType(CurrencySettingsScreen), findsOneWidget);

    appRouter.go('/more/budgets');
    await settle(tester);
    await tester.tap(find.widgetWithText(ActionChip, 'Categories'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await settle(tester);
    expect(find.byType(CategoriesScreen), findsOneWidget);
    await unmount(tester);
  });

  test("a photo's ambient light takes its vivid colour, not its grey", () {
    final rgba = Uint8List.fromList([
      for (var i = 0; i < 6; i++) ...[128, 128, 128, 255],
      ...[220, 30, 40, 255],
    ]);
    final hsl = HSLColor.fromColor(ambientFromRgba(rgba)!);
    expect(hsl.hue < 20 || hsl.hue > 340, isTrue, reason: '${hsl.hue}');
    expect(hsl.saturation, greaterThan(0.4));
    expect(ambientFromRgba(Uint8List(0)), isNull);
  });
}
