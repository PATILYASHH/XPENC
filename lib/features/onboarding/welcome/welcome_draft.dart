import 'dart:ui' show Locale;

import '../../../core/countries.dart';
import '../../../core/currency.dart';
import '../../../core/money.dart';
import '../../../data/database.dart';
import '../../../data/tables.dart';

/// An account typed in on the accounts page, not saved yet.
class DraftAccount {
  const DraftAccount({
    required this.type,
    required this.name,
    required this.amount,
    required this.color,
  });

  /// Cash, bank or (credit) card.
  final AccountType type;
  final String name;

  /// What's in it — or, for a card, what's owed on it. Never negative.
  final Money amount;
  final int color;
}

/// Everything picked on the way through the first-run flow. Only the theme
/// and the language are saved as they're tapped, so the pages change with
/// them; the rest waits here for [save] at the very end, and leaving halfway
/// leaves no half-made accounts behind.
class WelcomeDraft {
  WelcomeDraft.suggestedFor(Iterable<Locale> locales)
    : detected = countryForLocales(locales) {
    country = detected;
    currency = detected?.currency;
  }

  /// The country the device's region points at, if we list it.
  final Country? detected;

  AppMode mode = AppMode.medium;
  Country? country;
  Currency? currency;
  final accounts = <DraftAccount>[];

  /// Monthly limits by category id.
  final budgets = <int, Money>{};

  /// Basic has no accounts to set up and no budgets.
  bool get asksForMoney => mode != AppMode.basic;

  Money get budgetTotal =>
      budgets.values.fold(const Money.zero(), (sum, m) => sum + m);

  /// Writes it all at once: either every choice lands or none does, so
  /// trying again after a failure can't add an account twice.
  Future<void> save(AppDatabase db) => db.transaction(() async {
    final currency = this.currency;
    if (currency != null) await db.setCurrencyCode(currency.code);
    final country = this.country;
    if (country != null) await db.setCountry(country.code);
    await db.setAppMode(mode);

    if (asksForMoney) {
      for (final a in accounts) {
        await _saveAccount(db, a);
      }
      for (final MapEntry(:key, :value) in budgets.entries) {
        if (value.isPositive) {
          await db.upsertBudget(categoryId: key, amount: value);
        }
      }
    }
    // Expert is envelope budgeting, so it starts with the envelopes on.
    // Last, so every account made above joins the pool.
    if (mode == AppMode.pro) await db.setRtaEnabled(true);
    await db.markOnboarded();
  });

  Future<void> _saveAccount(AppDatabase db, DraftAccount a) async {
    if (a.type == AccountType.cash) {
      // Every new ledger already has an empty Cash account: fill that one.
      final cash =
          await (db.select(db.accounts)
                ..where((t) => t.type.equalsValue(AccountType.cash))
                ..limit(1))
              .getSingleOrNull();
      if (cash != null) {
        await db.correctAccountOpeningBalance(
          accountId: cash.id,
          openingBalance: a.amount,
        );
        return;
      }
    }
    final card = a.type == AccountType.card;
    await db.addAccount(
      name: a.name,
      type: a.type,
      cardKind: card ? CardKind.credit : null,
      colorValue: a.color,
      iconKey: switch (a.type) {
        AccountType.card => 'card',
        AccountType.bank => 'bank',
        _ => 'cash',
      },
      // What's owed on a card is kept as a negative balance.
      openingBalance: card ? -a.amount : a.amount,
    );
  }
}
