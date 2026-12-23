import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/platform/stored_images.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/add_transaction/receipt_storage.dart';
import 'package:xpenc/features/data_export/app_folder_backups.dart';
import 'package:xpenc/features/data_export/backup_keys.dart';
import 'package:xpenc/features/data_export/backup_service.dart';

/// GitHub #233: receipt photos can travel in a backup, and come back on
/// another phone; new ones are kept small.
class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);
  String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => '$root/docs';
  @override
  Future<String?> getTemporaryPath() async => '$root/tmp';
}

void main() {
  late Directory dir;
  late _FakePathProvider paths;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('receipt_backup');
    paths = _FakePathProvider(dir.path);
    PathProviderPlatform.instance = paths;
  });
  tearDown(() => dir.delete(recursive: true));

  Future<int> withReceipt(AppDatabase db, String ref) async {
    final cash = (await db.watchAccounts().first).first.id;
    final food =
        (await db.watchCategories(CategoryKind.expense).first).first.id;
    return db.addTransaction(
      type: TxType.expense,
      amount: Money.fromRupees(120),
      accountId: cash,
      categoryId: food,
      date: DateTime(2026, 12, 20),
      imagePath: ref,
    );
  }

  BackupService service(AppDatabase db) => BackupService(
    db,
    appFolder: AppFolderBackups(root: () async => Directory('${dir.path}/b')),
    keys: BackupKeys(root: () async => dir),
  );

  test('only with the setting on, and they come back on a new phone', () async {
    final phoneA = AppDatabase(NativeDatabase.memory());
    addTearDown(phoneA.close);
    final photo = Uint8List.fromList(List.generate(500, (i) => i % 251));
    final ref = await StoredImages.store('receipts', photo);
    await withReceipt(phoneA, ref);

    expect(
      (await service(phoneA).backupDump()).containsKey('receipts'),
      isFalse,
    );
    await phoneA.setBackupIncludesReceipts(true);
    final dump = await service(phoneA).backupDump();
    expect((dump['receipts'] as Map).length, 1);

    // A new phone: other storage, where that path doesn't exist.
    paths.root = '${dir.path}/phoneB';
    await File(ref).delete();
    final phoneB = AppDatabase(NativeDatabase.memory());
    addTearDown(phoneB.close);
    await phoneB.importAll(jsonDecode(jsonEncode(dump)));

    final tx = (await phoneB.select(phoneB.transactions).get()).single;
    expect(tx.imagePath, isNot(ref));
    expect(tx.imagePath, startsWith('${dir.path}/phoneB/'));
    expect(await StoredImages.read(tx.imagePath!), photo);
  });

  test(
    'restoring on the same phone leaves its photos where they are',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final ref = await StoredImages.store(
        'receipts',
        Uint8List.fromList([1, 2, 3]),
      );
      await withReceipt(db, ref);
      await db.setBackupIncludesReceipts(true);
      final dump = await service(db).backupDump();
      await db.importAll(jsonDecode(jsonEncode(dump)));
      final tx = (await db.select(db.transactions).get()).single;
      expect(tx.imagePath, ref);
      expect(
        (await Directory('${dir.path}/docs/receipts').list().toList()).length,
        1,
      );
    },
  );

  test('a big photo is shrunk to 1600 px; a small one is left alone', () {
    final big = img.Image(width: 4000, height: 3000);
    // Noisy, like a real photo — a flat colour compresses to nothing.
    var seed = 7;
    for (final p in big) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      final v = 200 + seed % 56;
      p
        ..r = v
        ..g = v
        ..b = v - 10;
    }
    final bigBytes = img.encodePng(big);
    final shrunk = ReceiptStorage.shrinkReceipt(bigBytes)!;
    final decoded = img.decodeJpg(shrunk)!;
    expect(decoded.width, 1600);
    expect(decoded.height, 1200);

    // Never made bigger than it was: re-encoded smaller, or left alone.
    final small = img.encodePng(img.Image(width: 40, height: 30));
    final kept = ReceiptStorage.shrinkReceipt(small);
    if (kept != null) {
      expect(img.decodeJpg(kept)!.width, 40);
      expect(kept.length, lessThan(small.length));
    }
    expect(ReceiptStorage.shrinkReceipt(Uint8List.fromList([1, 2])), isNull);
  });
}
