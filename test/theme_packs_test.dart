import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/theme/snowy_card.dart';
import 'package:xpenc/core/theme/app_colors.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/core/theme/firework_open.dart';
import 'package:xpenc/core/theme/snow_motion.dart';
import 'package:xpenc/core/theme/theme_effects.dart';
import 'package:xpenc/core/theme/theme_effects_overlay.dart';
import 'package:xpenc/core/theme/theme_library.dart';
import 'package:xpenc/core/theme/theme_motifs.dart';
import 'package:xpenc/core/theme/theme_pack.dart';
import 'package:xpenc/core/theme/theme_pack_store.dart';
import 'package:xpenc/core/theme/theme_preset.dart';
import 'package:xpenc/core/icon_packs/logo_glyph.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/features/settings/language_pack_intake.dart';
import 'package:xpenc/features/settings/theme_picker_sheet.dart';

/// GitHub #258: themes from xpenc.in/themes, downloaded and imported.
void main() {
  const site = 'website/themes';
  final summerText = File(
    '$site/packs/xpenc-theme-summer27.json',
  ).readAsStringSync();

  /// Summer's file with [change] made to it.
  String edited(void Function(Map<String, dynamic>) change) {
    final json = jsonDecode(summerText) as Map<String, dynamic>;
    change(json);
    return jsonEncode(json);
  }

  Matcher refused(String reason) => throwsA(
    isA<FormatException>().having((e) => e.message, 'message', reason),
  );

  tearDown(ThemeLibrary.clear);

  group('the themes on xpenc.in/themes', () {
    test('the index lists every file, and each one reads in full', () {
      final index =
          jsonDecode(File('$site/index.json').readAsStringSync()) as Map;
      expect(index['format'], 'xpenc-theme-index');
      final listed = (index['themes'] as List).cast<Map>();
      expect(
        listed.map((t) => (t['file'] as String).split('/').last).toSet(),
        Directory(
          '$site/packs',
        ).listSync().map((f) => f.uri.pathSegments.last).toSet(),
      );
      for (final t in listed) {
        final file = File('$site/${t['file']}');
        expect(file.lengthSync(), t['bytes'], reason: 'run build.py');
        final pack = ThemePack.decode(file.readAsStringSync());
        expect(
          [pack.id, pack.name, pack.description, pack.updated],
          [t['id'], t['name'], t['description'], t['updated']],
        );
        expect(pack.dropped, 0);
        for (final m in pack.motifs) {
          final bounds = LogoMark.pathOf(m.path).getBounds();
          expect(bounds.isEmpty, isFalse);
          expect(
            const Rect.fromLTRB(
              -0.5,
              -0.5,
              24.5,
              24.5,
            ).contains(bounds.topLeft),
            isTrue,
          );
          expect(bounds.right, lessThanOrEqualTo(24.5));
          expect(bounds.bottom, lessThanOrEqualTo(24.5));
        }
      }
    });
  });

  group('reading a theme', () {
    test('what is saved reads back the same', () {
      final pack = ThemePack.decode(summerText);
      expect(ThemePack.decode(pack.encode()).encode(), pack.encode());
    });

    test("the built-in palettes pass the checks themes are held to", () {
      for (final p in [
        AppPalettes.monoLight,
        AppPalettes.monoDark,
        AppPalettes.noirLight,
        AppPalettes.noirDark,
      ]) {
        expect(ThemePack.problemWith(p), isNull);
      }
    });

    test('anything that cannot be used is refused with a reason', () {
      const notOne = "That isn't an XPENC theme.";
      const damaged = 'This theme is damaged.';
      expect(() => ThemePack.decode('nope'), refused(notOne));
      expect(() => ThemePack.decode('{}'), refused(notOne));
      expect(
        () => ThemePack.decode(edited((j) => j['version'] = 2)),
        refused(
          'This theme needs a newer XPENC. Update the app, then try again.',
        ),
      );
      for (final change in <void Function(Map<String, dynamic>)>[
        (j) => j['id'] = '../evil',
        (j) => j['id'] = 'a' * 20,
        (j) => j['name'] = ' ',
        (j) => j['base'] = 'glass',
        (j) => j.remove('dark'),
        (j) => (j['light'] as Map)['bg'] = 'red',
        (j) => (j['light'] as Map).remove('accent'),
      ]) {
        expect(() => ThemePack.decode(edited(change)), refused(damaged));
      }
      const unreadable =
          "This theme's colours are too hard to read, so it wasn't added.";
      for (final change in <void Function(Map<String, dynamic>)>[
        (j) => (j['light'] as Map)['text'] = '#E0D0B0',
        (j) => (j['dark'] as Map)['onPrimary'] = '#FFFFFF',
        (j) => j['dark'] = j['light'],
        // Expenses would vanish on a red card.
        (j) => (j['light'] as Map)['surfaceHigh'] = '#E04040',
      ]) {
        expect(() => ThemePack.decode(edited(change)), refused(unreadable));
      }
    });

    test('a bad shape is dropped, not fatal', () {
      final pack = ThemePack.decode(
        edited((j) {
          final good = (j['motifs'] as List).first as Map;
          j['motifs'] = [
            good,
            {...good, 'path': '<script>'},
            {...good, 'opacity': 1},
            {...good, 'size': 9000},
            'nonsense',
          ];
        }),
      );
      expect(pack.motifs, hasLength(1));
      expect(pack.dropped, 4);
    });

    test('a theme file opened with XPENC is known as one', () {
      expect(classifyOpenedFile(summerText), isA<OpenedThemePack>());
      final broken = classifyOpenedFile(edited((j) => j.remove('light')));
      expect((broken as OpenedOtherFile).message, 'This theme is damaged.');
    });
  });

  group('ThemeChoice', () {
    test('a theme round-trips in every mode, within the column', () {
      final pack = ThemePack.decode(edited((j) => j['id'] = 'a' * 19));
      ThemeLibrary.add(pack);
      for (final mode in ThemeMode.values) {
        final choice = ThemeChoice.ofPack(pack, mode);
        expect(choice.storageName.length, lessThanOrEqualTo(30));
        expect(ThemeChoice.parse(choice.storageName), choice);
      }
    });

    test('it wears its own colours over its base, and lets go of them', () {
      final pack = ThemePack.decode(summerText);
      final choice = const ThemeChoice(
        ThemeStyle.noir,
        ThemeMode.dark,
      ).withPack(pack);
      expect(choice.style, ThemeStyle.classic);
      expect(choice.label, 'Summer 2027');
      expect(choice.resolve(Brightness.light), pack.dark);
      expect(choice.withMode(ThemeMode.light).pack, pack);
      expect(choice.withStyle(ThemeStyle.noir).pack, isNull);
      expect(choice, isNot(const ThemeChoice(ThemeStyle.classic)));
    });

    test('one whose file is gone is Classic, in the same mode', () {
      expect(
        ThemeChoice.parse('pack.gone:dark'),
        const ThemeChoice(ThemeStyle.classic, ThemeMode.dark),
      );
    });
  });

  group('in the app', () {
    late Directory dir;
    late AppDatabase db;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('xpenc_themes');
      ThemePackStore.debugDirectory = dir;
      db = AppDatabase(NativeDatabase.memory());
    });
    tearDown(() async {
      ThemePackStore.debugDirectory = null;
      dir.deleteSync(recursive: true);
      await db.close();
    });

    test('installed themes are there after a restart; a damaged one is '
        'skipped', () async {
      await ThemePackStore.install(ThemePack.decode(summerText));
      File('${dir.path}/bad.json').writeAsStringSync('{');
      ThemeLibrary.clear();
      await ThemePackStore.loadAll();
      expect(ThemeLibrary.packs.map((p) => p.id), ['summer27']);
      await ThemePackStore.remove('summer27');
      expect(ThemeLibrary.packs, isEmpty);
      expect(File('${dir.path}/summer27.json').existsSync(), isFalse);
    });

    testWidgets('the picker offers an imported theme, wears it, and goes back '
        'to Classic when it is removed', (tester) async {
      tester.view.physicalSize = const Size(1080, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      Future<String> stored() async {
        late String name;
        await tester.pump();
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          name = (await db.getSettings()).themeName;
        });
        await tester.pump(const Duration(milliseconds: 400));
        return name;
      }

      await tester.runAsync(
        () => ThemePackStore.install(ThemePack.decode(summerText)),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: ThemePickerSheet()),
          ),
        ),
      );
      await stored();
      expect(find.byKey(const Key('theme-import')), findsOneWidget);

      await tester.tap(find.text('Summer 2027'));
      expect(await stored(), 'pack.summer27');
      await tester.tap(find.text('Dark'));
      expect(await stored(), 'pack.summer27:dark');
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('theme-remove-summer27')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('theme-remove-confirm')));
      expect(await stored(), 'classic:dark');
      await stored();
      expect(find.text('Summer 2027'), findsNothing);
      expect(dir.listSync(), isEmpty);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });

    testWidgets('its shapes paint', (tester) async {
      final pack = ThemePack.decode(summerText);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.of(pack.light, ThemeStyle.classic.shape),
          home: ThemeMotifs(
            motifs: pack.motifs,
            child: const SizedBox(width: 300, height: 200),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byType(ThemeMotifs),
          matching: find.byType(CustomPaint),
        ),
        findsOneWidget,
      );
    });

    final xmasText = File(
      '$site/packs/xpenc-theme-xmas26.json',
    ).readAsStringSync();

    test('every effect in a file is read, and a wrong one left out', () {
      final effects = ThemePack.decode(xmasText).effects!;
      final raw = jsonDecode(xmasText)['effects'] as Map;
      expect(effects.toJson().keys, unorderedEquals(raw.keys));
      expect(effects.fall, hasLength((raw['fall'] as List).length));
      expect(ThemePack.decode(summerText).effects, isNull);

      (raw['fall'] as List).first['count'] = 5000;
      expect(ThemeEffects.read(raw)!.fall, hasLength(effects.fall.length - 1));
    });

    test('New Year opens the hold ring as a skyshot; a style this build '
        'does not know opens it as always', () {
      final text = File(
        '$site/packs/xpenc-theme-newyear27.json',
      ).readAsStringSync();
      final open = ThemePack.decode(text).effects!.ringOpen!;
      expect(open.style, RingOpenStyle.firework);
      expect(open.colors, isNotEmpty);
      expect(ThemePack.decode(xmasText).effects!.ringOpen, isNull);

      final raw = jsonDecode(text)['effects'] as Map;
      raw['ringOpen'] = {
        'style': 'confetti-cannon',
        'colors': ['#FFFFFF'],
      };
      expect(ThemeEffects.read(raw)!.ringOpen, isNull);
      // A theme with nothing but the opening still has effects.
      expect(
        ThemeEffects.read({
          'ringOpen': {
            'style': 'firework',
            'colors': ['#F2C14E'],
          },
        })?.ringOpen,
        isNotNull,
      );
    });

    test('New Year hides amounts behind a fixed row of firecrackers', () {
      final text = File(
        '$site/packs/xpenc-theme-newyear27.json',
      ).readAsStringSync();
      final mask = ThemePack.decode(text).effects!.mask!;
      expect(mask.count, 4);
      expect(mask.parts, isNotEmpty);
      expect(ThemePack.decode(xmasText).effects!.mask, isNull);
      expect(ThemeMask.read({'parts': <Object>[]}), isNull);
      expect(
        ThemeMask.read({
          'parts': [
            {'path': 'M0 0L24 24z', 'color': '#FFFFFF'},
          ],
          'count': 40,
        }),
        isNull,
      );
    });

    test('the skyshot: nothing flies before it cracks, and all of it has '
        'landed by the end', () {
      const before = FireworkOpen.crack - 0.01;
      for (var i = 0; i < 8; i++) {
        expect(FireworkOpen.ball(before, i), 0);
        expect(FireworkOpen.ball(1, i), 1);
      }
      expect(FireworkOpen.cancel(before), 0);
      expect(FireworkOpen.cancel(1), closeTo(1, 1e-9));
      expect(FireworkOpen.label(before), 0);
      expect(FireworkOpen.label(1), 1);
      expect(FireworkOpen.dim(0), 0);
      expect(FireworkOpen.dim(FireworkOpen.crack), 1);
    });

    test('a theme over Ice keeps the ice and brings its own ink', () {
      final pack = ThemePack.decode(xmasText);
      final choice = ThemeChoice.ofPack(pack, ThemeMode.light);
      expect(choice.style, ThemeStyle.glass);
      expect(choice.effectiveMode, ThemeMode.dark);
      final shown = choice.resolve(Brightness.light);
      expect(shown.surfaceHigh, AppPalettes.ice.surfaceHigh);
      expect(shown.accent, pack.dark.accent);
    });

    test('snow leans when pushed, all flies off a fast scroll, and slowly '
        'gathers again', () {
      final motion = SnowMotion.instance..reset();
      void noop() {}
      motion.addListener(noop);
      addTearDown(() => motion.removeListener(noop));
      void run(double seconds) {
        for (var t = 0.0; t < seconds; t += 1 / 60) {
          motion.step(1 / 60);
        }
      }

      motion.push(const Offset(40, 0));
      run(0.1);
      expect(motion.x, greaterThan(3));
      run(5);
      expect(motion.x.abs(), lessThan(0.1));

      // A slow scroll keeps it.
      for (var i = 0; i < 60; i++) {
        motion.scrolled(const Offset(0, 5));
        motion.step(1 / 60);
      }
      expect(motion.depthOf(3), 1);

      for (var i = 0; i < 10; i++) {
        motion.scrolled(const Offset(0, 60));
        motion.step(1 / 60);
      }
      expect(motion.sinceShed, isNotNull);
      run(0.5);
      for (var card = 0; card < 20; card++) {
        expect(motion.depthOf(card), 0);
      }
      run(5);
      expect(motion.depthOf(3), inExclusiveRange(0, 1));
      run(15);
      expect(motion.depthOf(3), 1);
    });

    testWidgets('something springing through a card knocks its snow off and '
        'throws it', (tester) async {
      final motion = SnowMotion.instance..reset();
      addTearDown(motion.reset);
      final pack = ThemePack.decode(
        File('website/themes/packs/xpenc-theme-xmas26.json').readAsStringSync(),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.of(
            pack.dark,
            ThemeStyle.glass.shape,
            effects: pack.effects,
          ),
          home: const Stack(
            children: [
              Positioned(
                left: 100,
                top: 300,
                width: 300,
                height: 100,
                child: SnowyCard(radius: 20, child: SizedBox.expand()),
              ),
            ],
          ),
        ),
      );
      // Goes by well clear of it.
      motion.strikers = const [(Offset(50, 100), 28)];
      motion.step(1 / 60);
      motion.strikers = const [(Offset(90, 100), 28)];
      motion.step(1 / 60);
      expect(motion.clumps, isEmpty);

      // Up through its top edge, to the right.
      motion.strikers = const [(Offset(180, 340), 28)];
      motion.step(1 / 60);
      motion.strikers = const [(Offset(190, 325), 28)];
      motion.step(1 / 60);
      final thrown = motion.clumps.length;
      expect(thrown, greaterThan(5));
      // Only from where it was hit, and the way it was hit.
      for (final c in motion.clumps) {
        expect(c.at.dx, inInclusiveRange(120, 260));
      }
      final mean =
          motion.clumps.fold(Offset.zero, (a, c) => a + c.velocity) /
          thrown.toDouble();
      expect(mean.dx, greaterThan(0));
      expect(mean.dy, lessThan(0));

      // Nothing left there to knock off a second time, and what flew falls.
      motion.strikers = const [(Offset(180, 340), 28)];
      motion.step(1 / 60);
      expect(motion.clumps.length, lessThan(thrown * 1.6));
      motion.strikers = const [];
      for (var i = 0; i < 200; i++) {
        motion.step(1 / 60);
      }
      expect(motion.clumps, isEmpty);
    });

    for (final still in [false, true]) {
      testWidgets('effects ${still ? 'stand still' : 'move'} and never take '
          'a touch', (tester) async {
        final pack = ThemePack.decode(xmasText);
        var taps = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.of(
              pack.light,
              ThemeStyle.classic.shape,
              effects: pack.effects,
            ),
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: still),
              child: Stack(
                children: [
                  Center(
                    child: TextButton(
                      onPressed: () => taps++,
                      child: const Text('Pay'),
                    ),
                  ),
                  const Positioned.fill(child: ThemeEffectsOverlay()),
                ],
              ),
            ),
          ),
        );
        // Long enough for the sleigh to be out.
        for (var i = 0; i < 16; i++) {
          await tester.pump(const Duration(milliseconds: 500));
        }
        expect(tester.hasRunningAnimations, !still);
        await tester.tap(find.text('Pay'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(taps, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });
}
