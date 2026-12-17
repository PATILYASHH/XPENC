import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/theme/app_colors.dart';
import 'package:xpenc/core/theme/app_theme.dart';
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
  });
}
