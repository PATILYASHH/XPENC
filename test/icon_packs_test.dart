import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_parsing/path_parsing.dart';
import 'package:xpenc/core/app_icons.dart';
import 'package:xpenc/core/icon_packs/icon_pack.dart';
import 'package:xpenc/core/icon_packs/icon_pack_store.dart';
import 'package:xpenc/core/icon_packs/logo_glyph.dart';
import 'package:xpenc/core/icon_packs/logo_library.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/core/widgets/app_surfaces.dart';
import 'package:xpenc/core/widgets/custom_icon_badge.dart';
import 'package:xpenc/core/widgets/icon_picker_sheet.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/features/settings/language_pack_intake.dart';
import 'package:xpenc/features/settings/logo_packs_screen.dart';

/// GitHub #244: logo packs from xpenc.in/icons — banks, wallets and apps
/// per country, downloaded and opened with XPENC, then picked as an
/// account's or category's icon.
void main() {
  const packsDir = 'website/icons/packs';

  String packText(String id) =>
      File('$packsDir/xpenc-icons-$id.json').readAsStringSync();

  IconPack sample() => IconPack.decode(
    jsonEncode({
      'format': 'xpenc-icon-pack',
      'version': 1,
      'id': 'zz',
      'name': 'Testland',
      'flag': '🏳️',
      'countries': ['ZZ', 'bad'],
      'logos': [
        {
          'id': 'square_bank',
          'name': 'Square Bank',
          'group': 'bank',
          'color': '#112233',
          'path': 'M2 2h20v20H2z',
          'aliases': ['SQB'],
        },
        {
          'id': 'yellow',
          'name': 'Yellow Pay',
          'group': 'pay',
          'color': '#FFEE00',
          'text': 'YP',
        },
        // Each of these is dropped, not fatal:
        {
          'id': 'Bad Id',
          'name': 'x',
          'group': 'bank',
          'color': '#000000',
          'text': 'X',
        },
        {
          'id': 'both',
          'name': 'x',
          'group': 'bank',
          'color': '#000000',
          'text': 'X',
          'path': 'M0 0z',
        },
        {
          'id': 'script',
          'name': 'x',
          'group': 'bank',
          'color': '#000000',
          'path': '<script>',
        },
        {
          'id': 'long_text',
          'name': 'x',
          'group': 'bank',
          'color': '#000000',
          'text': 'ABCDE',
        },
        {
          'id': 'yellow',
          'name': 'Again',
          'group': 'pay',
          'color': '#000000',
          'text': 'Y',
        },
      ],
    }),
  );

  tearDown(LogoLibrary.clear);

  group('the packs on xpenc.in/icons', () {
    final index =
        jsonDecode(File('website/icons/index.json').readAsStringSync()) as Map;

    test('the index lists every pack file, and each one reads in full', () {
      expect(index['format'], 'xpenc-icon-index');
      final listed = (index['packs'] as List).cast<Map>();
      expect(listed.map((p) => p['id']), containsAll(['in', 'global']));
      final files = Directory(
        packsDir,
      ).listSync().map((f) => f.uri.pathSegments.last).toSet();
      expect(
        listed.map((p) => (p['file'] as String).split('/').last).toSet(),
        files,
      );
      for (final entry in listed) {
        final text = File('website/icons/${entry['file']}').readAsStringSync();
        expect(utf8.encode(text).length, entry['bytes'], reason: entry['id']);
        final pack = IconPack.decode(text);
        expect(pack.id, entry['id']);
        expect(pack.dropped, 0, reason: '${pack.id}: a logo failed to read');
        expect(pack.logos.length, entry['count']);
        expect(pack.logos.every((l) => l.group != LogoGroup.other), isTrue);
        for (final l in pack.logos) {
          final key = IconPack.keyFor(pack.id, l.id);
          expect(key.length, lessThanOrEqualTo(40), reason: key);
          // Also stored on a transaction as `icon:<key>`.
          expect(IconPack.parseKey(key), (pack.id, l.id));
        }
      }
    });

    test('every mark parses into a path inside the 24×24 grid', () {
      for (final f in Directory(packsDir).listSync().whereType<File>()) {
        final pack = IconPack.decode(f.readAsStringSync());
        for (final l in pack.logos.where((l) => l.path != null)) {
          final proxy = _BoundsProxy();
          writeSvgPathDataToPath(l.path, proxy);
          expect(proxy.points, greaterThan(2), reason: l.id);
          expect(proxy.max, lessThanOrEqualTo(24.5), reason: l.id);
          expect(proxy.min, greaterThanOrEqualTo(-0.5), reason: l.id);
        }
      }
    });

    test('India has its main banks, UPI apps and shops', () {
      final india = IconPack.decode(packText('in'));
      expect(india.countries, ['IN']);
      final names = india.logos.map((l) => l.name).toSet();
      expect(
        names,
        containsAll([
          'State Bank of India',
          'HDFC Bank',
          'ICICI Bank',
          'Paytm',
          'PhonePe',
          'Google Pay',
          'Flipkart',
          'Swiggy',
          'Zomato',
        ]),
      );
    });
  });

  group('IconPack.decode', () {
    test('keeps good logos and drops broken ones', () {
      final pack = sample();
      expect(pack.logos.map((l) => l.id), ['square_bank', 'yellow']);
      expect(pack.dropped, 5);
      expect(pack.countries, ['ZZ']);
      expect(pack.logos.first.color, 0xFF112233);
      expect(pack.logos.first.aliases, ['SQB']);
      // Round-trips through what the store writes.
      final again = IconPack.decode(pack.encode());
      expect(again.logos.length, 2);
      expect(again.logos.last.text, 'YP');
    });

    test('refuses what isn\'t a pack, and a pack from a newer XPENC', () {
      for (final bad in [
        'not json',
        '{}',
        '{"xpencLanguagePack":1}',
        '{"format":"xpenc-icon-pack","version":1,"id":"IN","name":"x","logos":[]}',
        '{"format":"xpenc-icon-pack","version":1,"id":"in","name":"x","logos":[]}',
      ]) {
        expect(() => IconPack.decode(bad), throwsFormatException, reason: bad);
      }
      expect(
        () => IconPack.decode(
          '{"format":"xpenc-icon-pack","version":2,"id":"in","name":"x","logos":[]}',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('newer XPENC'),
          ),
        ),
      );
    });

    test('a logo key reads back, and nothing else does', () {
      expect(IconPack.parseKey('logo:in.sbi'), ('in', 'sbi'));
      for (final k in [
        null,
        'bank',
        'emoji:🏦',
        'logo:',
        'logo:in',
        'logo:.x',
        'logo:in.',
      ]) {
        expect(IconPack.parseKey(k), isNull, reason: k);
      }
    });
  });

  test('opening a pack file with XPENC is recognised as a logo pack', () {
    final opened = classifyOpenedFile(packText('in'));
    expect(opened, isA<OpenedIconPack>());
    expect((opened as OpenedIconPack).pack.id, 'in');
    final broken = classifyOpenedFile(
      '{"format":"xpenc-icon-pack","version":1}',
    );
    expect(broken, isA<OpenedOtherFile>());
    expect((broken as OpenedOtherFile).message, contains('logo pack'));
  });

  test('installed logos resolve, search and stand in as icons', () {
    const key = 'logo:zz.square_bank';
    expect(AppIcons.isLogo(key), isTrue);
    expect(AppIcons.isKnown(key), isFalse, reason: 'pack not installed');
    expect(AppIcons.labelOf(key), 'Square bank');
    LogoLibrary.add(sample());
    expect(AppIcons.isKnown(key), isTrue);
    expect(AppIcons.labelOf(key), 'Square Bank');
    expect(AppIcons.resolve(key), Icons.account_balance_rounded);
    expect(AppIcons.badgeOf(key), key);
    expect(AppIcons.badgeOf('emoji:🍕'), '🍕');
    expect(AppIcons.badgeOf('coffee'), isNull);
    expect(LogoLibrary.matches(key, 'sqb'), isTrue);
    expect(LogoLibrary.matches(key, 'testland'), isTrue);
    expect(LogoLibrary.matches(key, 'nope'), isFalse);
    expect(LogoLibrary.forCountry('zz')?.id, 'zz');
    expect(LogoLibrary.forCountry('IN'), isNull);
    expect(
      LogoGlyph.inkOn(const Color(0xFFFFEE00)),
      isNot(Colors.white),
      reason: 'a light brand colour gets a dark mark',
    );
  });

  test('the store saves, reloads and removes a pack', () async {
    final dir = await Directory.systemTemp.createTemp('icon_packs');
    IconPackStore.debugDirectory = dir;
    addTearDown(() {
      IconPackStore.debugDirectory = null;
      dir.deleteSync(recursive: true);
    });
    await IconPackStore.install(sample());
    expect(File('${dir.path}/zz.json').existsSync(), isTrue);
    LogoLibrary.clear();
    await IconPackStore.loadAll();
    expect(LogoLibrary.pack('zz')?.logos.length, 2);
    await IconPackStore.remove('zz');
    expect(LogoLibrary.isEmpty, isTrue);
    expect(File('${dir.path}/zz.json').existsSync(), isFalse);
  });

  group('on screen', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> pump(WidgetTester tester, Widget screen) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp(theme: AppTheme.light, home: screen),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    }

    testWidgets('a logo key draws the logo everywhere an icon key goes, and '
        'a letter once its pack is gone', (tester) async {
      LogoLibrary.add(sample());
      await pump(
        tester,
        Scaffold(
          body: Column(
            children: [
              const KeyIcon('logo:zz.yellow', size: 24),
              IconWell.forKey('logo:zz.square_bank', size: 24),
              const CustomIconBadge(value: 'icon:logo:zz.yellow'),
              const CustomIconBadge(value: 'logo:zz.square_bank'),
            ],
          ),
        ),
      );
      expect(find.byType(LogoGlyph), findsNWidgets(4));
      expect(find.text('YP'), findsNWidgets(2));
      expect(find.bySemanticsLabel('Square Bank'), findsWidgets);

      LogoLibrary.remove('zz');
      await tester.pump();
      expect(find.text('YP'), findsNothing);
      expect(
        find.text('Y'),
        findsNWidgets(2),
        reason: 'first letter of yellow',
      );
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    Future<String?> openPicker(
      WidgetTester tester, {
      required bool logos,
    }) async {
      String? picked = 'unset';
      await pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async => picked = await showIconPickerSheet(
                  context,
                  selected: null,
                  allowLogos: logos,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await settle(tester);
      return picked;
    }

    testWidgets('the picker offers Logos only where asked, with a way to get '
        'a pack when none is installed', (tester) async {
      await openPicker(tester, logos: false);
      expect(find.text('Logos'), findsNothing);
      await unmount(tester);

      await openPicker(tester, logos: true);
      await tester.tap(find.text('Logos'));
      await tester.pump();
      expect(find.byKey(const Key('iconPickerGetLogos')), findsOneWidget);
      expect(find.text('Get logo packs'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('an installed logo is found by search and picked as its key', (
      tester,
    ) async {
      LogoLibrary.add(sample());
      String? picked;
      await pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async => picked = await showIconPickerSheet(
                  context,
                  selected: null,
                  allowLogos: true,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await settle(tester);
      await tester.tap(find.text('Logos'));
      await tester.pump();
      expect(find.textContaining('Testland'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('iconPickerSearch')), 'sqb');
      await tester.pump();
      expect(find.byType(LogoGlyph), findsOneWidget);
      await tester.tap(find.byType(LogoGlyph));
      await settle(tester);
      expect(picked, 'logo:zz.square_bank');
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('Settings → Logos lists a pack and removes it', (tester) async {
      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('icon_packs'),
      );
      IconPackStore.debugDirectory = dir;
      addTearDown(() {
        IconPackStore.debugDirectory = null;
        dir!.deleteSync(recursive: true);
      });
      await tester.runAsync(() => IconPackStore.install(sample()));
      await pump(tester, const LogoPacksScreen());
      expect(find.byKey(const Key('logo-pack-zz')), findsOneWidget);
      expect(find.text('More logo packs'), findsOneWidget);

      await tester.tap(find.byKey(const Key('logo-pack-remove-zz')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('logo-pack-remove-confirm')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await settle(tester);
      expect(find.byKey(const Key('logo-pack-zz')), findsNothing);
      expect(find.text('Get logo packs'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  });
}

/// Records how far a path reaches.
class _BoundsProxy extends PathProxy {
  int points = 0;
  double min = double.infinity;
  double max = double.negativeInfinity;

  void _see(double x, double y) {
    points++;
    for (final v in [x, y]) {
      if (v < min) min = v;
      if (v > max) max = v;
    }
  }

  @override
  void moveTo(double x, double y) => _see(x, y);
  @override
  void lineTo(double x, double y) => _see(x, y);
  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => _see(x3, y3);
  @override
  void close() {}
}
