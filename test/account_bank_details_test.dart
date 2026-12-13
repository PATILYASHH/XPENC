import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/accounts/edit_account_sheet.dart';

/// GitHub #253: a bank's name and last 4 digits, left out when it was added
/// (or brought in from another app), can be filled in from Edit account.
void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<AccountRow> account(int id) async =>
      (await db.watchAccounts().first).firstWhere((a) => a.id == id);

  Future<int> bank() => db.addAccount(
    name: 'Salary account',
    type: AccountType.bank,
    colorValue: 0xFF2563EB,
    iconKey: 'bank',
    openingBalance: const Money.zero(),
  );

  group('setAccountBankDetails', () {
    test('sets, then blank clears', () async {
      final id = await bank();
      await db.setAccountBankDetails(id, bankName: ' HDFC ', last4: '1234');
      var a = await account(id);
      expect(a.bankName, 'HDFC');
      expect(a.last4, '1234');

      await db.setAccountBankDetails(id, bankName: '', last4: '');
      a = await account(id);
      expect(a.bankName, isNull);
      expect(a.last4, isNull);
    });

    test('last 4 must be four digits', () async {
      final id = await bank();
      expect(
        () => db.setAccountBankDetails(id, last4: '12a4'),
        throwsArgumentError,
      );
      expect(
        () => db.setAccountBankDetails(id, last4: '123'),
        throwsArgumentError,
      );
    });

    test('a bank message finds the account by the digits added later',
        () async {
      final id = await bank();
      await db.setAccountBankDetails(id, last4: '4321');
      final found = await (db.select(db.accounts)
            ..where((a) => a.last4.equals('4321')))
          .get();
      expect(found.single.id, id);
    });
  });

  Future<void> pump(WidgetTester tester, AccountRow a) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: EditAccountSheet(account: a)),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
  }

  testWidgets('Edit account fills in a bank\'s name and last 4', (
    tester,
  ) async {
    late AccountRow a;
    await tester.runAsync(() async => a = await account(await bank()));
    await pump(tester, a);

    await tester.enterText(
      find.byKey(const Key('edit-account-bank-name')),
      'ICICI',
    );
    await tester.enterText(find.byKey(const Key('edit-account-last4')), '9876');
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();

    late AccountRow saved;
    await tester.runAsync(() async => saved = await account(a.id));
    expect(saved.bankName, 'ICICI');
    expect(saved.last4, '9876');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });

  testWidgets('cash has neither field', (tester) async {
    late AccountRow cash;
    await tester.runAsync(() async {
      cash = (await db.watchAccounts().first).firstWhere(
        (a) => a.type == AccountType.cash,
      );
    });
    await pump(tester, cash);
    expect(find.byKey(const Key('edit-account-bank-name')), findsNothing);
    expect(find.byKey(const Key('edit-account-last4')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });
}
