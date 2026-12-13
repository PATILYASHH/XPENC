import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/routing/app_router.dart';
import 'package:xpenc/core/routing/top_bar_buttons.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/core/theme/theme_preset.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';

/// GitHub #248: Settings ▸ Advanced Features ▸ Customize top bar — pick the
/// top bar's own buttons, Lock now among them.
void main() {
  group('parseTopBarButtons', () {
    test('null keeps the built-in set', () {
      expect(parseTopBarButtons(null), isNull);
    });

    test('reads in order, dropping unknown and repeated ids', () {
      expect(parseTopBarButtons('lock,warp,lock,inbox'), [
        TopBarButton.lock,
        TopBarButton.inbox,
      ]);
      expect(parseTopBarButtons(''), isEmpty);
    });

    test('never more than the bar has room for', () {
      expect(
        parseTopBarButtons('lock,inbox,privacy,search,settings'),
        hasLength(kTopBarMaxButtons),
      );
    });
  });

  group('setTopBarButtons', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('saves, and null resets', () async {
      await db.setTopBarButtons(['lock', 'inbox']);
      expect((await db.getSettings()).topBarButtons, 'lock,inbox');
      await db.setTopBarButtons(null);
      expect((await db.getSettings()).topBarButtons, isNull);
    });

    test('refuses unknown, repeated or too many', () async {
      expect(() => db.setTopBarButtons(['warp']), throwsArgumentError);
      expect(() => db.setTopBarButtons(['lock', 'lock']), throwsArgumentError);
      expect(
        () => db.setTopBarButtons(['lock', 'inbox', 'search', 'settings']),
        throwsArgumentError,
      );
    });
  });

  for (final glass in [false, true]) {
    final style = glass ? 'Glass' : 'Classic';

    Future<(AppDatabase, ProviderContainer)> pumpShell(
      WidgetTester tester, {
      List<String>? buttons,
      bool withLock = false,
    }) async {
      final db = (await tester.runAsync(() async {
        final db = AppDatabase(NativeDatabase.memory());
        if (buttons != null) await db.setTopBarButtons(buttons);
        if (withLock) await db.setPasscode('1234');
        return db;
      }))!;
      addTearDown(db.close);
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [dbProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: glass
                ? AppTheme.of(
                    GlassBackdrop.black.palette,
                    ThemeStyle.glass.shape,
                    backdrop: GlassBackdrop.black,
                  )
                : AppTheme.light,
            routerConfig: appRouter,
          ),
        ),
      );
      appRouter.go('/dashboard');
      await settle(tester);
      return (db, container);
    }

    testWidgets('$style: untouched, the bar is as it was — About and Inbox', (
      tester,
    ) async {
      await pumpShell(tester);
      expect(find.byKey(const ValueKey('top-bar-about')), findsOneWidget);
      expect(find.byKey(const ValueKey('top-bar-inbox')), findsOneWidget);
      expect(find.byKey(const ValueKey('top-bar-lock')), findsNothing);
      await unmount(tester);
    });

    testWidgets('$style: picked buttons replace them, on every tab', (
      tester,
    ) async {
      await pumpShell(tester, buttons: ['lock', 'search']);
      expect(find.byKey(const ValueKey('top-bar-lock')), findsOneWidget);
      expect(find.byKey(const ValueKey('top-bar-search')), findsOneWidget);
      expect(find.byKey(const ValueKey('top-bar-about')), findsNothing);
      expect(find.byKey(const ValueKey('top-bar-inbox')), findsNothing);

      appRouter.go('/transactions');
      await settle(tester);
      expect(find.byKey(const ValueKey('top-bar-lock')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('$style: Lock with an app lock set asks the app to lock', (
      tester,
    ) async {
      final (_, container) = await pumpShell(
        tester,
        buttons: ['lock'],
        withLock: true,
      );
      expect(container.read(lockNowSignalProvider), 0);
      await tester.tap(find.byKey(const ValueKey('top-bar-lock')));
      await settle(tester);
      expect(container.read(lockNowSignalProvider), 1);
      await unmount(tester);
    });

    testWidgets('$style: Lock with no app lock says where to set one', (
      tester,
    ) async {
      final (_, container) = await pumpShell(tester, buttons: ['lock']);
      await tester.tap(find.byKey(const ValueKey('top-bar-lock')));
      await settle(tester);
      expect(container.read(lockNowSignalProvider), 0);
      expect(
        find.text('Set an app lock first, in Settings ▸ Security.'),
        findsOneWidget,
      );
      await unmount(tester);
    });
  }

  testWidgets('the editor adds Lock now, removes, and resets', (tester) async {
    final db = (await tester.runAsync(
      () async => AppDatabase(NativeDatabase.memory()),
    ))!;
    addTearDown(db.close);
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: appRouter,
        ),
      ),
    );
    appRouter.go('/dashboard');
    await settle(tester);
    appRouter.push('/more/settings/advanced');
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('advanced-top-bar')));
    await settle(tester);
    expect(find.text('Customize top bar'), findsWidgets);

    Future<String?> stored() async =>
        (await tester.runAsync(() => db.getSettings()))!.topBarButtons;

    // Starts from what the bar showed: About and Inbox.
    expect(find.byKey(const ValueKey('top-bar-shown-about')), findsOneWidget);
    expect(find.byKey(const ValueKey('top-bar-shown-inbox')), findsOneWidget);
    // Without an app lock, Lock says it needs one.
    expect(
      find.text('Needs an app lock — set one in Settings ▸ Security'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('top-bar-add-lock')));
    await settle(tester);
    expect(await stored(), 'about,inbox,lock');

    // Full: nothing more can be added.
    await tester.tap(find.byKey(const ValueKey('top-bar-add-search')));
    await settle(tester);
    expect(await stored(), 'about,inbox,lock');

    await tester.tap(find.byKey(const ValueKey('top-bar-remove-about')));
    await settle(tester);
    expect(await stored(), 'inbox,lock');

    await tester.tap(find.byKey(const ValueKey('top-bar-reset')));
    await settle(tester);
    expect(await stored(), isNull);
    await unmount(tester);
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}
