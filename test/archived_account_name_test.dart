import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';

/// GitHub #252: archiving an account must not blank its name on the
/// transactions already logged to it.
void main() {
  test('allAccountMapProvider keeps archived accounts; accountMapProvider '
      'still leaves them out', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [dbProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final id = await db.addAccount(
      name: 'Old bank',
      type: AccountType.bank,
      colorValue: 0xFF336699,
      iconKey: 'bank',
      openingBalance: Money.fromRupees(100),
    );
    await db.archiveAccount(id);

    container.listen(accountsProvider, (_, _) {});
    container.listen(archivedAccountsProvider, (_, _) {});
    await container.read(accountsProvider.future);
    await container.read(archivedAccountsProvider.future);

    expect(container.read(accountMapProvider).containsKey(id), isFalse);
    expect(container.read(allAccountMapProvider)[id]?.name, 'Old bank');
  });
}
