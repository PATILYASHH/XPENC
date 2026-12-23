import 'dart:math';

import 'package:drift/drift.dart';

import '../core/money.dart';
import 'database.dart';
import 'tables.dart';

/// The decoy ledger a duress PIN opens (GitHub #245): run on the decoy
/// database ([AppDatabase.decoy]), never on the real one.
///
/// It has to pass for the real thing in front of someone who is watching,
/// so: it looks like this phone's XPENC (theme, currency, language, the same
/// lock), it's full of ordinary spending, and it's never the same for two
/// people. Its entries are made up here, at random — a fixed sample would
/// give itself away to anyone who had seen it once.
extension DecoyLedger on AppDatabase {
  /// Gets this (decoy) database ready to be shown in place of the real one,
  /// whose settings are [real]:
  ///
  /// - the first time, it takes on [real]'s settings — look, currency,
  ///   language — and is filled with [days] days of made-up entries;
  /// - every time, it takes on [real]'s lock again (so the lock screen in
  ///   the decoy works, and looks, the same) and made-up entries are added
  ///   for the days since it was last opened, so it never looks abandoned.
  ///
  /// The duress PIN itself, and anything pointing at a real ledger row, is
  /// never copied.
  Future<void> prepareAsDecoyOf(
    SettingRow real, {
    Random? random,
    DateTime? now,
    int days = 75,
  }) async {
    final rng = random ?? Random.secure();
    final today = now ?? DateTime.now();
    final mine = await getSettings();
    if (!mine.onboarded) {
      await transaction(() async {
        await update(settings).write(_settingsFrom(real));
        await _fill(
          rng,
          from: DateTime(today.year, today.month, today.day - days),
          to: today,
          currencyCode: real.currencyCode,
          firstFill: true,
        );
      });
      return;
    }
    await update(settings).write(_lockFrom(real));
    final last = await _lastEntryDate();
    if (last == null) return;
    final from = DateTime(last.year, last.month, last.day + 1);
    // Someone who hasn't opened the decoy for a year gets a few months, not
    // a year's worth at once.
    final earliest = DateTime(today.year, today.month, today.day - 120);
    await transaction(
      () => _fill(
        rng,
        from: from.isBefore(earliest) ? earliest : from,
        to: today,
        currencyCode: real.currencyCode,
        firstFill: false,
      ),
    );
  }

  /// Empties the decoy and fills it again from scratch, next time it opens.
  Future<void> resetDecoy() async {
    await factoryReset();
  }

  /// [real]'s settings for the decoy, the first time: everything except
  /// the duress PIN and what points at the real ledger's rows.
  static SettingsCompanion _settingsFrom(SettingRow real) => real
      .toCompanion(false)
      .copyWith(
        id: const Value(1),
        onboarded: const Value(true),
        failedPasscodeAttempts: const Value(0),
        duressPinHash: const Value(null),
        duressPinSalt: const Value(null),
        duressAction: const Value(DuressAction.decoy),
        quickAddAccountId: const Value(null),
        activeModeId: const Value(null),
        defaultAccountId: const Value(null),
        // Never reads the real bank messages or tells PLANR about bills.
        messageCaptureEnabled: const Value(false),
        shareDuesWithPlanr: const Value(false),
      );

  /// Only [real]'s lock — every later time the decoy opens.
  static SettingsCompanion _lockFrom(SettingRow real) => SettingsCompanion(
    passcodeHash: Value(real.passcodeHash),
    passcodeSalt: Value(real.passcodeSalt),
    passcodeLength: Value(real.passcodeLength),
    biometricEnabled: Value(real.biometricEnabled),
    lockScreenStyle: Value(real.lockScreenStyle),
    pinTimeoutMinutes: Value(real.pinTimeoutMinutes),
    masterPhraseHash: Value(real.masterPhraseHash),
    masterPhraseSalt: Value(real.masterPhraseSalt),
    masterPhraseAttemptThreshold: Value(real.masterPhraseAttemptThreshold),
    unlockMethod: Value(real.unlockMethod),
    totpSecret: Value(real.totpSecret),
    pinUnlockEnabled: Value(real.pinUnlockEnabled),
    masterPhraseUnlockEnabled: Value(real.masterPhraseUnlockEnabled),
    totpUnlockEnabled: Value(real.totpUnlockEnabled),
    keyFileHash: Value(real.keyFileHash),
    keyFileSalt: Value(real.keyFileSalt),
    keyFileUnlockEnabled: Value(real.keyFileUnlockEnabled),
    failedPasscodeAttempts: const Value(0),
  );

  Future<DateTime?> _lastEntryDate() async {
    final latest = transactions.date.max();
    final row = await (selectOnly(
      transactions,
    )..addColumns([latest])).getSingle();
    return row.read(latest);
  }

  /// Made-up entries for every day from [from] to [to] (inclusive).
  Future<void> _fill(
    Random rng, {
    required DateTime from,
    required DateTime to,
    required String currencyCode,
    required bool firstFill,
  }) async {
    final scale = _perRupee[currencyCode] ?? _perRupee['USD']!;
    Money money(num lowInr, num highInr) {
      final inr = lowInr + rng.nextDouble() * (highInr - lowInr);
      final amount = inr * scale;
      // Small currencies in whole units, the rest to the cent — the way
      // people actually type them.
      return Money.fromRupees(
        scale >= 0.5 ? amount.round() : (amount * 100).round() / 100,
      );
    }

    final cash = await _cashAccount();
    var bank = await _bankAccount();
    if (bank == null) {
      if (!firstFill) return;
      bank = await addAccount(
        name: 'Bank',
        type: AccountType.bank,
        colorValue: 0xFF2563EB,
        iconKey: 'bank',
        openingBalance: money(20000, 80000),
      );
      await (update(accounts)..where((a) => a.id.equals(cash))).write(
        AccountsCompanion(openingBalance: Value(money(800, 4000))),
      );
      await recalculateBalances();
    }
    final bankId = bank;
    // Cash in hand, followed as entries go in, so cash spending is always
    // covered — by a trip to the ATM when it runs low, as in real life.
    var cashLeft = (await (select(
      accounts,
    )..where((a) => a.id.equals(cash))).getSingle()).currentBalance;

    final income = await _categoryIds(CategoryKind.income);
    final expense = await _categoryIds(CategoryKind.expense);
    int? cat(Map<String, int> ids, String name) =>
        ids[name] ?? (ids.isEmpty ? null : ids.values.first);

    // Fixed for this decoy (well, this fill): one salary, one rent.
    final salary = money(55000, 95000);
    final rent = money(12000, 24000);
    final billDays = [8 + rng.nextInt(4), 14 + rng.nextInt(6)];

    DateTime at(DateTime day) => DateTime(
      day.year,
      day.month,
      day.day,
      8 + rng.nextInt(14),
      rng.nextInt(60),
    );

    Future<void> spend(
      DateTime day,
      String category,
      Money amount, {
      int? account,
    }) async {
      final when = at(day);
      if (when.isAfter(to)) return;
      final from = account ?? (rng.nextDouble() < 0.7 ? bankId : cash);
      if (from == cash && cashLeft.paise < amount.paise) {
        final withdrawn = money(2000, 6000);
        await addTransaction(
          type: TxType.transfer,
          amount: withdrawn,
          accountId: bankId,
          toAccountId: cash,
          date: when.subtract(const Duration(minutes: 20)),
        );
        cashLeft = cashLeft + withdrawn;
      }
      if (from == cash) cashLeft = Money(cashLeft.paise - amount.paise);
      await addTransaction(
        type: TxType.expense,
        amount: amount,
        accountId: from,
        categoryId: cat(expense, category),
        date: when,
      );
    }

    for (
      var day = DateTime(from.year, from.month, from.day);
      !day.isAfter(to);
      day = DateTime(day.year, day.month, day.day + 1)
    ) {
      if (day.day == 1) {
        final when = DateTime(day.year, day.month, day.day, 9, rng.nextInt(60));
        if (!when.isAfter(to)) {
          await addTransaction(
            type: TxType.income,
            amount: salary,
            accountId: bankId,
            categoryId: cat(income, 'Salary'),
            date: when,
          );
        }
      }
      if (day.day == 4) await spend(day, 'Rent', rent, account: bankId);
      if (billDays.contains(day.day)) {
        await spend(day, 'Bills', money(400, 2500), account: bankId);
      }
      // Everyday spending, at roughly everyday rates.
      if (rng.nextDouble() < 0.55) await spend(day, 'Food', money(90, 850));
      if (rng.nextDouble() < 0.18) {
        await spend(day, 'Groceries', money(350, 2600));
      }
      if (rng.nextDouble() < 0.4) {
        await spend(day, 'Transport', money(40, 450));
      }
      if (rng.nextDouble() < 0.07) {
        await spend(day, 'Shopping', money(450, 3800));
      }
      if (rng.nextDouble() < 0.06) {
        await spend(day, 'Entertainment', money(150, 1200));
      }
      if (rng.nextDouble() < 0.03) {
        await spend(day, 'Health', money(120, 1500));
      }
    }
  }

  Future<int> _cashAccount() async {
    final all = await (select(
      accounts,
    )..where((a) => a.type.equalsValue(AccountType.cash))).get();
    if (all.isNotEmpty) return all.first.id;
    return addAccount(
      name: 'Cash',
      type: AccountType.cash,
      colorValue: 0xFF16A34A,
      iconKey: 'cash',
      openingBalance: const Money.zero(),
    );
  }

  Future<int?> _bankAccount() async {
    final all =
        await (select(accounts)..where(
              (a) =>
                  a.type.equalsValue(AccountType.bank) &
                  a.isArchived.equals(false),
            ))
            .get();
    return all.isEmpty ? null : all.first.id;
  }

  Future<Map<String, int>> _categoryIds(CategoryKind kind) async {
    final rows = await (select(
      categories,
    )..where((c) => c.kind.equalsValue(kind))).get();
    return {for (final c in rows) c.name: c.id};
  }

  /// Roughly how many units of each currency an Indian rupee buys — only to
  /// keep made-up amounts the right size. Anything not listed is treated
  /// like the dollar.
  static const _perRupee = <String, double>{
    'INR': 1,
    'NPR': 1.6,
    'BDT': 1.4,
    'PKR': 3.3,
    'LKR': 3.5,
    'JPY': 1.8,
    'KRW': 16,
    'IDR': 190,
    'VND': 300,
    'HUF': 4.3,
    'NGN': 18,
    'KES': 1.5,
    'RUB': 1.1,
    'PHP': 0.68,
    'THB': 0.42,
    'TRY': 0.4,
    'MXN': 0.21,
    'ZAR': 0.21,
    'CNY': 0.085,
    'BRL': 0.065,
    'AED': 0.044,
    'SAR': 0.045,
    'USD': 0.012,
  };
}
