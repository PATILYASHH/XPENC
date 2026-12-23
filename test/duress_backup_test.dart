import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/features/data_export/app_folder_backups.dart';
import 'package:xpenc/features/data_export/backup_keys.dart';
import 'package:xpenc/features/data_export/backup_service.dart';

/// GitHub #245: the duress decoy's backups touch no real backup file, and
/// "back up, then erase" only ever leaves an encrypted, checked backup.
class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.temp);
  final String temp;

  @override
  Future<String?> getTemporaryPath() async => temp;
}

void main() {
  late AppDatabase db;
  late Directory dir;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    dir = await Directory.systemTemp.createTemp('duress_backup');
    final temp = await Directory('${dir.path}/tmp').create();
    PathProviderPlatform.instance = _FakePathProvider(temp.path);
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test(
    'a decoy backup writes nothing, and deleting one deletes nothing',
    () async {
      final folder = AppFolderBackups(root: () async => dir);
      final real = BackupService(
        db,
        appFolder: folder,
        keys: BackupKeys(root: () async => dir),
      );
      final realRecord = await real.createBackup();
      final realFile = await folder.file(realRecord.fileName);
      final realBytes = await realFile.readAsBytes();

      final decoyDb = AppDatabase(NativeDatabase.memory());
      addTearDown(decoyDb.close);
      final decoy = BackupService(decoyDb, appFolder: folder, decoy: true);
      final decoyRecord = await decoy.createBackup();
      // Same name by date as the real one — which must be untouched.
      expect(decoyRecord.fileName, realRecord.fileName);
      expect(await realFile.readAsBytes(), realBytes);

      await decoy.deleteBackup(decoyRecord);
      expect(await realFile.exists(), isTrue);
      expect(await decoy.resyncFromDevice(), 0);
      await expectLater(
        decoy.restoreBackup(decoyRecord),
        throwsA(isA<ArgumentError>()),
      );
    },
  );

  test(
    'backupAndVerify needs encryption, then leaves a checked backup',
    () async {
      final keys = BackupKeys(root: () async => dir);
      final service = BackupService(
        db,
        appFolder: AppFolderBackups(root: () async => dir),
        keys: keys,
      );
      expect(await service.backupAndVerify(), isFalse, reason: 'not encrypted');

      await service.encryptBackups('correct horse battery', iterations: 1000);
      expect(await service.backupAndVerify(), isTrue);

      // The wipe forgets the key: the backup then needs its password.
      await keys.forgetAll();
      expect(await keys.active(), isNull);
      expect(await BackupKeys(root: () async => dir).active(), isNull);
    },
  );
}
