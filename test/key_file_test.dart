import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:xpenc/core/security/key_file.dart';
import 'package:xpenc/core/security/unlock_method.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/security/key_file_io.dart';
import 'package:xpenc/features/security/lock_screen.dart';

/// GitHub #242: unlocking with a key file.
class _FakePicker extends FilePicker with MockPlatformInterfaceMixin {
  Uint8List? next;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    final bytes = next;
    if (bytes == null) return null;
    return FilePickerResult([
      PlatformFile(name: 'xpenc', size: bytes.length, bytes: bytes),
    ]);
  }
}

void main() {
  Uint8List b(String s) => Uint8List.fromList(utf8.encode(s));

  group('KeyFile', () {
    test('makes 86 printable characters, nothing else, never the same', () {
      final a = KeyFile.generate();
      final text = utf8.decode(a);
      expect(text.length, 86);
      expect(RegExp(r'^[A-Za-z0-9_-]{86}$').hasMatch(text), isTrue);
      expect(utf8.decode(KeyFile.generate()), isNot(text));
    });

    test('tells the key, an edited key, a wrong file and nothing apart', () {
      final key = KeyFile.generate();
      final salt = KeyFile.newSalt();
      final stored = KeyFile.verifier(key, salt, rounds: 1000);
      expect(stored, startsWith(r'pbkdf2-sha256$1000$'));

      expect(KeyFile.check(key, salt, stored), KeyFileCheck.valid);
      final withNewline = Uint8List.fromList([...key, 0x0A]);
      final withBom = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...key]);
      expect(
        KeyFile.check(withNewline, salt, stored),
        KeyFileCheck.formattingDrift,
      );
      expect(
        KeyFile.check(withBom, salt, stored),
        KeyFileCheck.formattingDrift,
      );
      expect(
        KeyFile.check(KeyFile.generate(), salt, stored),
        KeyFileCheck.wrong,
      );
      expect(KeyFile.check(Uint8List(0), salt, stored), KeyFileCheck.unusable);
      // Exact bytes: an edited file never unlocks.
      expect(KeyFile.matches(withNewline, salt, stored), isFalse);
    });

    test('a key file made again from its text still opens', () {
      final key = KeyFile.generate();
      final salt = KeyFile.newSalt();
      final stored = KeyFile.verifier(key, salt, rounds: 1000);
      final remade = b(utf8.decode(key));
      expect(KeyFile.check(remade, salt, stored), KeyFileCheck.valid);
    });

    test('any file works, read as raw bytes', () {
      final binary = Uint8List.fromList(List.generate(300, (i) => i % 256));
      final salt = KeyFile.newSalt();
      final stored = KeyFile.verifier(binary, salt, rounds: 1000);
      expect(KeyFile.check(binary, salt, stored), KeyFileCheck.valid);
    });
  });

  group('database', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<bool> enroll(Uint8List key) async {
      final salt = KeyFile.newSalt();
      return db.setupKeyFile(
        verifier: KeyFile.verifier(key, salt, rounds: 1000),
        salt: salt,
      );
    }

    test('only beside another way in', () async {
      expect(await enroll(KeyFile.generate()), isFalse);
      await db.setPasscode('1234');
      expect(await enroll(KeyFile.generate()), isTrue);
      expect(
        readyUnlockMethods(await db.getSettings()),
        containsAll([UnlockMethod.pin, UnlockMethod.keyFile]),
      );
    });

    test('never in a backup; a restore keeps this phone\'s', () async {
      await db.setPasscode('1234');
      await enroll(KeyFile.generate());
      final mine = (await db.getSettings()).keyFileHash;
      final dump = await db.exportAll();
      final row = (dump['settings'] as List).single as Map;
      expect(row['key_file_hash'], isNull);
      expect(row['key_file_salt'], isNull);
      await db.importAll(jsonDecode(jsonEncode(dump)));
      expect((await db.getSettings()).keyFileHash, mine);
      expect((await db.getSettings()).keyFileUnlockEnabled, isTrue);
    });

    test('turning it off moves the lock screen to another method', () async {
      await db.setPasscode('1234');
      await enroll(KeyFile.generate());
      await db.setPreferredUnlockMethod(UnlockMethod.keyFile);
      await db.clearKeyFile();
      final s = await db.getSettings();
      expect(s.keyFileHash, isNull);
      expect(s.unlockMethod, UnlockMethod.pin);
    });
  });

  testWidgets('the lock screen unlocks with the key file, not another', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    final picker = _FakePicker();
    FilePicker.platform = picker;
    final key = KeyFile.generate();
    await tester.runAsync(() async {
      await db.setPasscode('1234');
      final e = await KeyFileIo.enroll(key);
      await db.setupKeyFile(verifier: e.verifier, salt: e.salt);
      await db.setPreferredUnlockMethod(UnlockMethod.keyFile);
    });
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var unlocked = 0;
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 400)),
        );
        await tester.pump();
      }
    }

    // Loaded before the lock screen opens, as in the app.
    final container = ProviderContainer(
      overrides: [dbProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    final sub = container.listen(settingsProvider, (_, _) {});
    addTearDown(sub.close);
    await tester.runAsync(() => container.read(settingsProvider.future));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: LockScreen(onUnlocked: () => unlocked++),
        ),
      ),
    );
    await settle();
    expect(find.text('Choose key file'), findsOneWidget);

    picker.next = KeyFile.generate();
    await tester.tap(find.text('Choose key file'));
    await settle();
    expect(unlocked, 0);
    expect(find.text("That's not your key file"), findsOneWidget);
    expect((await tester.runAsync(db.getSettings))!.failedPasscodeAttempts, 1);

    picker.next = key;
    await tester.tap(find.text('Choose key file'));
    await settle();
    expect(unlocked, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(db.close);
  });
}
