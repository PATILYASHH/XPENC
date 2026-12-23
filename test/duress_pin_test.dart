import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/duress_db.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/security/lock_screen.dart';

/// GitHub #245: a duress PIN — typed on the lock screen in place of the
/// real one — opens a decoy ledger, or erases XPENC.
void main() {
  group('duress PIN rules', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('needs a PIN, the same length, and a different one', () async {
      expect(await db.setDuressPin('1111'), isFalse, reason: 'no PIN yet');
      await db.setPasscode('1234');
      expect(await db.setDuressPin('11111'), isFalse, reason: 'length');
      expect(await db.setDuressPin('1234'), isFalse, reason: 'same as PIN');
      expect(await db.setDuressPin('9999'), isTrue);
      expect(await db.verifyDuressPin('9999'), isTrue);
      expect(await db.verifyDuressPin('1234'), isFalse);
      expect(await db.verifyPasscode('9999'), isFalse);
    });

    test('the PIN can never become the duress PIN', () async {
      await db.setPasscode('1234');
      await db.setDuressPin('9999');
      expect(await db.setPasscode('9999'), isFalse);
      expect(await db.verifyPasscode('1234'), isTrue);
    });

    test('a new PIN length, or no PIN, turns the duress PIN off', () async {
      await db.setPasscode('1234');
      await db.setDuressPin('9999');
      await db.setPasscode('5678');
      expect(await db.verifyDuressPin('9999'), isTrue, reason: 'same length');
      await db.setPasscode('567890');
      expect((await db.getSettings()).duressPinHash, isNull);

      await db.setDuressPin('999999');
      await db.clearPasscode();
      expect((await db.getSettings()).duressPinHash, isNull);
    });

    test('never in a backup, and a restore keeps this phone\'s', () async {
      await db.setPasscode('1234');
      await db.setDuressPin('9999');
      await db.setDuressAction(DuressAction.wipe);
      final dump = await db.exportAll();
      final row = (dump['settings'] as List).single as Map;
      expect(row['duress_pin_hash'], isNull);
      expect(row['duress_pin_salt'], isNull);

      await db.clearDuressPin();
      await db.setDuressPin('8888');
      await db.importAll(dump);
      expect(await db.verifyDuressPin('8888'), isTrue);
    });
  });

  group('factoryReset', () {
    test('leaves a fresh install, whatever was there', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db.setPasscode('1234');
      await db.setDuressPin('9999');
      await db.markOnboarded();
      final cash = (await db.watchAccounts().first).first.id;
      final food =
          (await db.watchCategories(CategoryKind.expense).first).first.id;
      await db.addTransaction(
        type: TxType.expense,
        amount: Money.fromRupees(250),
        accountId: cash,
        categoryId: food,
        date: DateTime(2026, 12, 1),
      );
      final person = await db.addPerson('Asha');
      final group = await db.addGroup('Trip');
      await db.setGroupMembers(group, {person});

      await db.factoryReset();

      final s = await db.getSettings();
      expect(s.onboarded, isFalse);
      expect(s.passcodeHash, isNull);
      expect(s.duressPinHash, isNull);
      expect(await db.select(db.transactions).get(), isEmpty);
      expect(await db.select(db.persons).get(), isEmpty);
      final accounts = await db.select(db.accounts).get();
      expect(accounts.map((a) => a.name), ['Cash']);
      expect(await db.select(db.categories).get(), isNotEmpty);
    });
  });

  group('decoy ledger', () {
    late AppDatabase real;
    late AppDatabase decoy;
    setUp(() {
      real = AppDatabase(NativeDatabase.memory());
      decoy = AppDatabase(NativeDatabase.memory());
    });
    tearDown(() async {
      await real.close();
      await decoy.close();
    });

    test(
      'looks like this phone, keeps its lock, and has no duress PIN',
      () async {
        await real.setPasscode('1234');
        await real.setDuressPin('9999');
        await real.setCurrencyCode('USD');
        await real.markOnboarded();
        final now = DateTime(2026, 12, 23, 20);

        await decoy.prepareAsDecoyOf(
          await real.getSettings(),
          random: Random(1),
          now: now,
        );

        final s = await decoy.getSettings();
        expect(s.onboarded, isTrue);
        expect(s.currencyCode, 'USD');
        expect(s.duressPinHash, isNull);
        expect(await decoy.verifyPasscode('1234'), isTrue);

        final txs = await decoy.select(decoy.transactions).get();
        expect(txs.length, greaterThan(40));
        expect(txs.every((t) => !t.date.isAfter(now)), isTrue);
        expect(txs.any((t) => t.type == TxType.income), isTrue);
        // Dollar-sized, not rupee-sized.
        final salary = txs.firstWhere((t) => t.type == TxType.income);
        expect(salary.amount.paise, lessThan(Money.fromRupees(2000).paise));
        final accounts = await decoy.select(decoy.accounts).get();
        expect(accounts.every((a) => !a.currentBalance.isNegative), isTrue);
      },
    );

    test('never the same twice', () async {
      final other = AppDatabase(NativeDatabase.memory());
      addTearDown(other.close);
      final settings = await real.getSettings();
      final now = DateTime(2026, 12, 23, 20);
      await decoy.prepareAsDecoyOf(settings, random: Random(1), now: now);
      await other.prepareAsDecoyOf(settings, random: Random(2), now: now);
      List<int> amounts(List<TransactionRow> t) =>
          t.map((e) => e.amount.paise).toList();
      expect(
        amounts(await decoy.select(decoy.transactions).get()),
        isNot(amounts(await other.select(other.transactions).get())),
      );
    });

    test(
      'catches up on the days it was not opened, and takes a new PIN',
      () async {
        await real.setPasscode('1234');
        final first = DateTime(2026, 10, 1, 20);
        await decoy.prepareAsDecoyOf(
          await real.getSettings(),
          random: Random(3),
          now: first,
        );
        final before = await decoy.select(decoy.transactions).get();

        await real.setPasscode('4321');
        final later = DateTime(2026, 12, 23, 20);
        await decoy.prepareAsDecoyOf(
          await real.getSettings(),
          random: Random(4),
          now: later,
        );
        final after = await decoy.select(decoy.transactions).get();
        expect(after.length, greaterThan(before.length));
        final added = after.where((t) => !before.any((b) => b.id == t.id));
        expect(added.every((t) => t.date.isAfter(first)), isTrue);
        expect(await decoy.verifyPasscode('4321'), isTrue);
      },
    );
  });

  group('lock screen', () {
    late AppDatabase real;
    late AppDatabase decoy;
    setUp(() {
      real = AppDatabase(NativeDatabase.memory());
      decoy = AppDatabase(NativeDatabase.memory());
    });
    tearDown(() async {
      await real.close();
      await decoy.close();
    });

    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<ProviderContainer> pump(
      WidgetTester tester, {
      required VoidCallback onUnlocked,
      ProviderContainer? reuse,
    }) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container =
          reuse ??
          ProviderContainer(
            overrides: [
              realDbProvider.overrideWithValue(real),
              decoyDbProvider.overrideWithValue(decoy),
            ],
          );
      if (reuse == null) addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            // A new lock screen each time, as the app shows on each lock.
            home: LockScreen(key: UniqueKey(), onUnlocked: onUnlocked),
          ),
        ),
      );
      await settle(tester);
      return container;
    }

    Future<void> enterPin(WidgetTester tester, String pin) async {
      for (final d in pin.split('')) {
        await tester.tap(find.text(d).first);
        await tester.pump();
      }
      await settle(tester);
      await settle(tester);
    }

    testWidgets('the duress PIN unlocks into the decoy; the PIN comes back', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await real.setPasscode('1234');
        await real.setDuressPin('9999');
        await real.markOnboarded();
      });
      var unlocks = 0;
      final container = await pump(tester, onUnlocked: () => unlocks++);

      await enterPin(tester, '9999');
      expect(unlocks, 1);
      expect(container.read(decoyActiveProvider), isTrue);
      expect(container.read(dbProvider), same(decoy));
      final decoyTxs = await tester.runAsync(
        () => decoy.select(decoy.transactions).get(),
      );
      expect(decoyTxs, isNotEmpty);

      // Locked again, inside the decoy.
      await pump(tester, onUnlocked: () => unlocks++, reuse: container);
      await enterPin(tester, '1234');
      expect(unlocks, 2);
      expect(container.read(decoyActiveProvider), isFalse);
      expect(container.read(dbProvider), same(real));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('the duress PIN set to erase leaves a fresh install', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await real.setPasscode('1234');
        await real.setDuressPin('9999');
        await real.setDuressAction(DuressAction.wipe);
        await real.markOnboarded();
      });
      var unlocks = 0;
      await pump(tester, onUnlocked: () => unlocks++);

      await enterPin(tester, '9999');
      expect(unlocks, 1);
      final s = await tester.runAsync(() => real.getSettings());
      expect(s!.passcodeHash, isNull);
      expect(s.onboarded, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
