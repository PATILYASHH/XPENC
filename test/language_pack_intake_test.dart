import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:xpenc/core/l10n/language_pack.dart';
import 'package:xpenc/core/routing/app_router.dart';
import 'package:xpenc/data/category_template_file.dart';
import 'package:xpenc/features/settings/language_pack_intake.dart';

/// "Open with XPENC" on a downloaded file (GitHub #191): a language pack or a
/// category template is recognised; a backup gets pointed to its own screen.
void main() {
  const pack = {
    'xpencLanguagePack': 1,
    'code': 'mr',
    'englishName': 'Marathi',
    'nativeName': 'मराठी',
    'strings': {'Save': 'जतन करा', '{0} left': '{0} शिल्लक'},
  };

  group('classifyOpenedFile', () {
    test('a language pack', () {
      final opened = classifyOpenedFile(jsonEncode(pack));
      expect(opened, isA<OpenedLanguagePack>());
      final p = (opened as OpenedLanguagePack).pack;
      expect(p.code, 'mr');
      expect(p.nativeName, 'मराठी');
      expect(p.strings['Save'], 'जतन करा');
    });

    test('a backup points to Backup & Restore', () {
      final backup = jsonEncode({
        'formatVersion': 3,
        'schemaVersion': 95,
        'exportedAt': '2026-11-14T10:00:00.000',
        'accounts': [],
      });
      final opened = classifyOpenedFile(backup);
      expect(opened, isA<OpenedOtherFile>());
      expect((opened as OpenedOtherFile).message, contains('Backup & Restore'));
    });

    test('a category template', () {
      const file = CategoryTemplateFile(
        name: 'Student',
        income: [],
        expense: [
          TemplateCategory(name: 'Mess', colorValue: 0xFF000000, iconKey: 'x'),
        ],
      );
      final opened = classifyOpenedFile(file.encode());
      expect(opened, isA<OpenedTemplate>());
      expect((opened as OpenedTemplate).file.name, 'Student');
      expect(opened.file.categoryCount, 1);
    });

    test('a damaged category template says why', () {
      final template = jsonEncode({
        'format': CategoryTemplateFile.format,
        'version': 1,
        'name': 'Student',
      });
      final opened = classifyOpenedFile(template);
      expect(opened, isA<OpenedOtherFile>());
      expect(
        (opened as OpenedOtherFile).message,
        'That template has no categories.',
      );
    });

    test("any other JSON — or not JSON at all — isn't a pack", () {
      for (final text in ['{"hello": 1}', 'not json', '']) {
        final opened = classifyOpenedFile(text);
        expect(opened, isA<OpenedOtherFile>(), reason: text);
        expect(
          (opened as OpenedOtherFile).message,
          "That isn't an XPENC language pack.",
        );
      }
    });

    test('a damaged pack says why', () {
      final damaged = jsonEncode({...pack, 'code': 'Marathi!'});
      final opened = classifyOpenedFile(damaged);
      expect((opened as OpenedOtherFile).message, contains('damaged'));
    });
  });

  group('readOpenedFile', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('xpenc_open_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('reads a pack and deletes the cached copy', () async {
      final f = File('${dir.path}/xpenc-language-mr.json')
        ..writeAsStringSync(jsonEncode(pack));
      final opened = await readOpenedFile(f.path);
      expect(opened, isA<OpenedLanguagePack>());
      expect(f.existsSync(), isFalse);
    });

    test('a file too big to be a pack still names a backup', () async {
      final f = File('${dir.path}/XPENCEBACKUP.json');
      final sink = f.openWrite()
        ..write(
          '{"formatVersion":3,"schemaVersion":95,'
          '"exportedAt":"2026-11-14T10:00:00.000","transactions":[',
        );
      // Past maxOpenedFileBytes, so only its start is read.
      final row = '{"note":"${'x' * 1000}"},';
      for (var i = 0; i < maxOpenedFileBytes ~/ row.length + 10; i++) {
        sink.write(row);
      }
      sink.write('{}]}');
      await sink.close();
      final opened = await readOpenedFile(f.path);
      expect((opened as OpenedOtherFile).message, contains('Backup & Restore'));
    });

    test('a missing file never throws', () async {
      final opened = await readOpenedFile('${dir.path}/gone.json');
      expect(opened, isA<OpenedOtherFile>());
    });
  });

  // The files xpenc.in/languages serves, written by tool/l10n/assemble.dart:
  // every pack must import, and the index must point at each one.
  test('every published pack decodes, and the index lists it', () {
    final index =
        jsonDecode(File('website/languages/index.json').readAsStringSync())
            as Map<String, dynamic>;
    expect(index['format'], 'xpenc-language-index');
    final listed = <String>{};
    for (final l in (index['languages'] as List).cast<Map<String, dynamic>>()) {
      if (l['builtIn'] == true) continue;
      final file = File('website/languages/${l['file']}');
      expect(file.existsSync(), isTrue, reason: '${l['file']}');
      final p = LanguagePack.decode(file.readAsStringSync());
      expect(p.code, l['code']);
      expect(p.dropped, 0, reason: '${p.code} has strings that would break');
      // Not the exact size: a Windows checkout may turn its LFs into CRLFs.
      expect(l['bytes'], greaterThan(0));
      // The app's "the rest stays in English" note reads this.
      expect(p.coverage, l['coverage']);
      listed.add(file.uri.pathSegments.last);
    }
    final onDisk = Directory(
      'website/languages/packs',
    ).listSync().whereType<File>().map((f) => f.uri.pathSegments.last).toSet();
    expect(onDisk, listed);
  });

  test("a pack's coverage is optional and must be 0–100", () {
    expect(LanguagePack.decode(jsonEncode(pack)).coverage, isNull);
    expect(
      LanguagePack.decode(jsonEncode({...pack, 'coverage': 3})).coverage,
      3,
    );
    expect(
      LanguagePack.decode(jsonEncode({...pack, 'coverage': 140})).coverage,
      isNull,
    );
    final round = LanguagePack.decode(
      LanguagePack.decode(jsonEncode({...pack, 'coverage': 99})).encode(),
    );
    expect(round.coverage, 99);
  });

  // The bug behind "GoException: no routes for location:
  // content://media/external/downloads/…": Flutter handed the opened file's
  // URI to go_router as a page. Deep linking is off, and a stray location
  // never strands the user on a dead-end error page.
  test('Flutter deep linking is off in the manifest', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(
      RegExp(
        r'android:name="flutter_deeplinking_enabled"\s+android:value="false"',
      ).hasMatch(manifest),
      isTrue,
    );
  });

  // Android hands an activity its launch intent again when it brings XPENC
  // back (from Recents, or after closing it for memory). The sharing plugin
  // reads it during super.onCreate — and asking a second time, or crashing on
  // a file XPENC may no longer read, must not happen.
  test('MainActivity drops a file it was given before', () {
    final activity = File(
      'android/app/src/main/kotlin/com/yash/xpenc/MainActivity.kt',
    ).readAsStringSync();
    final onCreate = activity.substring(
      activity.indexOf('override fun onCreate('),
    );
    final drop = onCreate.indexOf('dropHandledFile(savedInstanceState)');
    expect(drop, isNonNegative);
    expect(drop, lessThan(onCreate.indexOf('super.onCreate(')));
  });

  group('an unknown location', () {
    GoRouter router(String initial) => GoRouter(
      initialLocation: initial,
      onException: ignoreUnknownLocation,
      routes: [
        GoRoute(path: '/dashboard', builder: (_, _) => const Text('home')),
        GoRoute(path: '/settings', builder: (_, _) => const Text('settings')),
      ],
    );

    testWidgets('while open, leaves the user where they were', (tester) async {
      final r = router('/settings');
      addTearDown(r.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: r));
      r.go('content://media/external/downloads/1000184373');
      await tester.pumpAndSettle();
      expect(find.text('settings'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('on a cold start, opens the Dashboard', (tester) async {
      final r = router('content://media/external/downloads/1000184373');
      addTearDown(r.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: r));
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
