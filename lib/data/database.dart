import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../core/budget_cycle.dart';
import '../core/routing/bottom_nav_layout.dart';
import '../core/routing/top_bar_buttons.dart';
import '../features/transactions/tx_swipe_action.dart';
import '../core/connector/shared/shared_merge.dart';
import '../core/connector/shared/shared_snapshot.dart';
import '../core/country_features.dart';
import '../core/currency.dart';
import '../core/group_split_math.dart';
import '../core/loan_amortization.dart';
import '../core/money.dart';
import '../core/platform/stored_images.dart';
import '../core/security/passcode.dart';
import '../core/security/totp.dart';
import '../core/security/unlock_method.dart';
import '../core/smart_tags.dart';
import '../features/message_capture/parser/bank_message.dart';
import '../features/message_capture/parser/bank_templates.dart';
import 'currency_conversion.dart';
import 'card_statement.dart';
import 'category_template_file.dart';
import 'tables.dart';
import '../core/l10n/l10n.dart';

part 'database.g.dart';

/// Money movement for a transaction relative to one particular account (or an
/// "own" family of accounts — that account plus any debit card drawing on it).
///
/// - income    → `+amount`  (money in)
/// - expense   → `-amount`  (money out)
/// - personIn  → `+amount`  (a person handed money to you)
/// - personOut → `-amount`  (you handed money to a person)
/// - transfer  → `-amount` when this account (or a debit card on it) is the
///   source, otherwise `+amount` because it is the destination.
Money accountMovement(TransactionRow tx, Set<int> ownIds) => switch (tx.type) {
  TxType.income || TxType.personIn || TxType.correctionIn => tx.amount,
  TxType.expense || TxType.personOut || TxType.correctionOut => -tx.amount,
  TxType.transfer =>
    ownIds.contains(tx.accountId) ? -tx.amount : (tx.toAmount ?? tx.amount),
};

/// The balance right after each of [txns] (by transaction id) — the running
/// balance a bank passbook prints (GitHub #150). Walks forward from
/// [openingBalance] oldest first, ties broken by id, exactly like
/// [AppDatabase.accountStatement], so the app and the PDF statement agree.
/// [txns] must be the account's whole history: a filtered list would give
/// balances that never existed.
Map<int, Money> runningBalances({
  required List<TransactionRow> txns,
  required Set<int> ownIds,
  required Money openingBalance,
}) {
  final ordered = [...txns]
    ..sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });
  var running = openingBalance;
  return {
    for (final tx in ordered) tx.id: running += accountMovement(tx, ownIds),
  };
}

/// The gap between automatic backups for a given schedule. `monthly` is
/// approximated as 30 days — good enough for "about once a month" without
/// pulling in calendar-month arithmetic for what is, after all, just a
/// safety copy, not a bill due date. `onChange`'s "interval" is really a
/// cooldown floor, in minutes rather than days/hours — see
/// [Settings.autoBackupCooldownMinutes].
Duration autoBackupInterval({
  required AutoBackupFrequency frequency,
  int customDays = 0,
  int customHours = 0,
  int cooldownMinutes = 0,
}) => switch (frequency) {
  AutoBackupFrequency.daily => const Duration(days: 1),
  AutoBackupFrequency.monthly => const Duration(days: 30),
  AutoBackupFrequency.custom => Duration(days: customDays, hours: customHours),
  AutoBackupFrequency.onChange => Duration(minutes: cooldownMinutes),
};

/// Whether an automatic backup is due, given the schedule in [settings] and
/// the current time [now]. Pure — no I/O — so every combination of
/// frequency and elapsed time is trivial to test without a database.
///
/// [AutoBackupFrequency.onChange] (GitHub #132) adds one extra gate on top
/// of the usual elapsed-time check: [SettingRow.autoBackupPending] must be
/// set, i.e. something actually changed since the last automatic backup. No
/// event, no backup — a cooldown that has merely elapsed with nothing new
/// to save is not "due".
bool isAutoBackupDue(SettingRow settings, DateTime now) {
  if (!settings.autoBackupEnabled) return false;
  if (settings.autoBackupFrequency == AutoBackupFrequency.onChange &&
      !settings.autoBackupPending) {
    return false;
  }
  final last = settings.lastAutoBackupAt;
  if (last == null) return true; // never run — due immediately
  final interval = autoBackupInterval(
    frequency: settings.autoBackupFrequency,
    customDays: settings.autoBackupCustomDays,
    customHours: settings.autoBackupCustomHours,
    cooldownMinutes: settings.autoBackupCooldownMinutes,
  );
  return !now.isBefore(last.add(interval));
}

/// One priced row of an account statement, already carrying the running
/// balance *after* it posted.
typedef StatementLine = ({
  int transactionId,
  DateTime date,
  String description,

  /// The note typed on the transaction (GitHub #152) — null when there's
  /// none, or it's only the "Gave to …" a lending entry fills in itself.
  String? note,
  Money debit,
  Money credit,
  Money balance,
});

/// Everything needed to render one account's statement for a period.
typedef AccountStatement = ({
  Money openingBalance,
  List<StatementLine> lines,
  Money closingBalance,
});

/// One category's planned-vs-actual line for a budget statement.
typedef BudgetStatementLine = ({
  CategoryRow category,
  Money budgeted,
  Money spent,
});

/// One expense row on a single category's statement — either a normal
/// transaction wholly in that category, or one leg of a split expense, in
/// which case [amount] is that leg's slice, not the whole transaction.
typedef CategoryStatementLine = ({
  DateTime date,
  String description,
  Money amount,
  bool isSplit,
});

/// Everything needed to render one category's budget statement for a month.
typedef CategoryStatement = ({
  CategoryRow category,
  Money budgeted,
  Money spent,
  List<CategoryStatementLine> lines,
});

/// One row of the combined, every-account statement — a real bank-style
/// statement merged date-wise across every account rather than grouped by
/// one. [amount] is always the transaction's own stored (positive) amount;
/// [type] is what tells a reader whether it left, arrived, or just moved
/// between two of the user's own accounts.
typedef CombinedStatementLine = ({
  DateTime date,
  String accountName,
  String type,
  String description,

  /// See [StatementLine.note].
  String? note,
  Money amount,
});

/// [t]'s note for a statement (GitHub #152): trimmed, and null when empty
/// or when it's only the "Gave to …"/"Received from …" a person entry
/// writes for itself — the description already says that.
String? _statementNote(TransactionRow t, String? personName) {
  final note = t.note?.trim();
  if (note == null || note.isEmpty) return null;
  if (t.type == TxType.personOut &&
      note == 'Gave to ${personName ?? 'person'}') {
    return null;
  }
  if (t.type == TxType.personIn &&
      note == 'Received from ${personName ?? 'person'}') {
    return null;
  }
  return note;
}

/// The levels a budget alerts at (GitHub #186) — see [Budgets.alertLevels].
extension BudgetAlertLevels on BudgetRow {
  /// Ascending percents; a budget from before #186 has its one level.
  List<int> get alertLevelsPct =>
      parseBudgetAlertLevels(alertLevels) ?? [alertThresholdPct];
}

/// [Budgets.alertLevels] as numbers: null when not stored, dropping anything
/// that isn't a percent from 1 to 100.
List<int>? parseBudgetAlertLevels(String? stored) {
  if (stored == null) return null;
  final levels = <int>{};
  for (final part in stored.split(',')) {
    final level = int.tryParse(part.trim());
    if (level != null && level >= 1 && level <= 100) levels.add(level);
  }
  return levels.toList()..sort();
}

@DriftDatabase(
  tables: [
    Accounts,
    Categories,
    Transactions,
    Budgets,
    MultiBudgets,
    MultiBudgetCategories,
    Persons,
    PersonEntries,
    Groups,
    GroupMembers,
    GroupExpenses,
    GroupExpenseShares,
    Reminders,
    Settings,
    PendingTxns,
    MerchantRules,
    SenderRules,
    BudgetAlerts,
    RecurringRules,
    Tags,
    TransactionTags,
    RecurringRuleTags,
    PersonEntryTags,
    CustomCurrencies,
    Modes,
    ModeAccounts,
    ModeCategories,
    ModeTags,
    ModeCategoryLimits,
    ModePlannedCosts,
    TagGroups,
    TagGroupTags,
    TransactionSplits,
    TransactionLinks,
    GoalDetails,
    LoanDetails,
    ShoppingLists,
    ShoppingItems,
    BackupRecords,
    Allocations,
    OcrCorrections,
    CreditCardDetails,
    CurrencyRates,
    CategoryTemplates,
    CategoryTemplateItems,
    TransactionTemplates,
    TransactionTemplateTags,
    InvestmentGroups,
    Holdings,
    HoldingEvents,
    DeletedTransactions,
  ],
)
class AppDatabase extends _$AppDatabase {
  // The SQLite filename, NOT a brand. It survived the rename to XPENC on
  // purpose: it is a persistence key no user ever sees, and renaming it would
  // point the app at a fresh, empty database — silently losing the ledger of
  // anyone whose data directory carries over.
  //
  // `shareAcrossIsolates: true`: the quick-add notification's reply handler
  // (see `notification_service.dart`) opens its own `AppDatabase` from a
  // background isolate flutter_local_notifications spawns for it. Without
  // this, two independent connections to the same file race each other —
  // drift's own docs recommend this exact flag for "used on multiple
  // isolates." Every other `AppDatabase()` call (including every test)
  // shares the same default, so the main app gets the same safety for free.
  AppDatabase([QueryExecutor? executor])
    : super(
        executor ??
            driftDatabase(
              name: 'money_manager',
              native: const DriftNativeOptions(shareAcrossIsolates: true),
              // XPENC web: SQLite compiled to WebAssembly, in drift's
              // worker, storing in the browser's own private storage. Both
              // files come from `tool/build_web_db_assets.sh`.
              web: DriftWebOptions(
                sqlite3Wasm: Uri.parse('sqlite3.wasm'),
                driftWorker: Uri.parse('drift_worker.js'),
              ),
            ),
      );

  /// The decoy ledger a duress PIN opens (GitHub #245): the same schema in
  /// a database file of its own, so nothing done in it can reach the real
  /// one. See `duress_db.dart`.
  AppDatabase.decoy()
    : super(
        driftDatabase(
          name: decoyDatabaseName,
          native: const DriftNativeOptions(shareAcrossIsolates: true),
          web: DriftWebOptions(
            sqlite3Wasm: Uri.parse('sqlite3.wasm'),
            driftWorker: Uri.parse('drift_worker.js'),
          ),
        ),
      );

  /// The decoy ledger's SQLite name — plain, like `money_manager`, so a
  /// file listing doesn't announce what it is.
  static const decoyDatabaseName = 'money_manager_2';

  @override
  int get schemaVersion => 123;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createPersonsFriendIndex();
      await _createSharedEntryIndexes();
      await _seed();
      await _seedSenderRules();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(pendingTxns);
        await m.createTable(merchantRules);
        await m.createTable(senderRules);
        await m.createTable(budgetAlerts);
        await _addColumnIfMissing(m, settings, settings.messageCaptureEnabled);
        await _addColumnIfMissing(m, settings, settings.lastMessageScanAt);
        await _addColumnIfMissing(m, settings, settings.notificationsEnabled);
        await _seedSenderRules();
      }
      if (from < 3) {
        await _addColumnIfMissing(m, transactions, transactions.personId);
        await _addColumnIfMissing(
          m,
          personEntries,
          personEntries.transactionId,
        );
        await backfillPersonTransactions();
      }
      if (from < 4) {
        await _addColumnIfMissing(m, settings, settings.themeName);
      }
      if (from < 5) {
        // Additive and nullable: every existing category becomes a
        // top-level one (parentId stays null). Nothing to backfill.
        await _addColumnIfMissing(m, categories, categories.parentId);
      }
      if (from < 6) {
        // Defaults true, so existing users keep seeing their symbol.
        await _addColumnIfMissing(m, settings, settings.showCurrencySymbol);
      }
      if (from < 7) {
        // Additive and nullable: every existing transaction just has no
        // payee. Nothing to backfill.
        await _addColumnIfMissing(m, transactions, transactions.payee);
      }
      if (from < 8) {
        await m.createTable(recurringRules);
        await _addColumnIfMissing(
          m,
          transactions,
          transactions.recurringRuleId,
        );
      }
      if (from < 9) {
        await m.createTable(tags);
        await m.createTable(transactionTags);
      }
      if (from < 10) {
        await m.createTable(transactionSplits);
      }
      if (from < 11) {
        await _addColumnIfMissing(m, transactions, transactions.imagePath);
      }
      if (from < 12) {
        await _addColumnIfMissing(m, personEntries, personEntries.categoryId);
        await _addColumnIfMissing(
          m,
          settings,
          settings.countRepaymentsAsIncome,
        );
      }
      if (from < 14) {
        await _addColumnIfMissing(m, settings, settings.passcodeHash);
        await _addColumnIfMissing(m, settings, settings.passcodeSalt);
        await _addColumnIfMissing(m, settings, settings.biometricEnabled);
      }
      if (from < 15) {
        await _addColumnIfMissing(m, settings, settings.expenseReminderEnabled);
        await _addColumnIfMissing(m, settings, settings.expenseReminderHour);
        await _addColumnIfMissing(m, settings, settings.expenseReminderMinute);
      }
      if (from < 16) {
        await m.createTable(shoppingItems);
      }
      if (from < 17) {
        await m.createTable(shoppingLists);
        await _addColumnIfMissing(m, shoppingItems, shoppingItems.listId);
        await backfillShoppingListIds();
      }
      if (from < 18) {
        await m.createTable(backupRecords);
        await _addColumnIfMissing(m, settings, settings.autoBackupEnabled);
        await _addColumnIfMissing(m, settings, settings.autoBackupFrequency);
        await _addColumnIfMissing(m, settings, settings.autoBackupCustomDays);
        await _addColumnIfMissing(m, settings, settings.autoBackupCustomHours);
        await _addColumnIfMissing(m, settings, settings.lastAutoBackupAt);
        await _addColumnIfMissing(m, settings, settings.backupRetentionDays);
      }
      if (from < 19) {
        await _addColumnIfMissing(m, recurringRules, recurringRules.isEstimate);
        await _addColumnIfMissing(
          m,
          transactions,
          transactions.needsAmountReview,
        );
      }
      if (from < 20) {
        await _addColumnIfMissing(m, settings, settings.preventScreenshots);
      }
      if (from < 21) {
        // A goal used to be a metadata row that merely pointed at — and
        // read the live balance of — some other account. It's now a real
        // account of its own (AccountType.goal), same as Prepaid Balance,
        // funded only by transfers. GoalDetails is the (much smaller)
        // replacement for the old SavingsGoals table, which this step also
        // retires. Nothing else in the schema ever referenced SavingsGoals,
        // so — unlike every migration above it — this one is safe to
        // collapse into a single step instead of replaying each version's
        // history: whatever `from` a database starts at, migrating its
        // savings_goals rows (if the table even exists) straight to the
        // final shape lands on the same result.
        await m.createTable(goalDetails);
        await migrateSavingsGoalsToGoalAccounts();
      }
      if (from < 22) {
        await _addColumnIfMissing(m, budgets, budgets.note);
      }
      if (from < 23) {
        await _addColumnIfMissing(m, accounts, accounts.envelopeMode);
        await m.createTable(allocations);
      }
      if (from < 24) {
        await _addColumnIfMissing(m, settings, settings.passcodeLength);
      }
      if (from < 25) {
        await _addColumnIfMissing(m, transactions, transactions.paymentGroupId);
      }
      if (from < 26) {
        await _addColumnIfMissing(
          m,
          settings,
          settings.notificationQuickAddEnabled,
        );
      }
      if (from < 27) {
        await _addColumnIfMissing(m, settings, settings.quickAddAccountId);
      }
      if (from < 28) {
        await _addColumnIfMissing(m, pendingTxns, pendingTxns.sourceImagePath);
      }
      if (from < 29) {
        await _addColumnIfMissing(m, settings, settings.hideAmounts);
      }
      if (from < 30) {
        await m.createTable(ocrCorrections);
      }
      if (from < 31) {
        await _addColumnIfMissing(m, settings, settings.pinTimeoutMinutes);
      }
      if (from < 32) {
        await m.createTable(recurringRuleTags);
      }
      if (from < 33) {
        await m.createTable(transactionLinks);
      }
      if (from < 34) {
        await _addColumnIfMissing(m, settings, settings.bottomNavSlots);
      }
      if (from < 35) {
        await _addColumnIfMissing(m, goalDetails, goalDetails.categoryId);
      }
      if (from < 36) {
        await m.createTable(loanDetails);
      }
      if (from < 37) {
        await _addColumnIfMissing(m, goalDetails, goalDetails.notes);
      }
      if (from < 38) {
        await _addColumnIfMissing(m, settings, settings.showCalendarDayTotals);
      }
      if (from < 39) {
        await _addColumnIfMissing(m, settings, settings.fontScalePercent);
        await _addColumnIfMissing(m, settings, settings.fontWeightDelta);
        await _addColumnIfMissing(m, settings, settings.fontFamily);
      }
      if (from < 40) {
        await _addColumnIfMissing(m, accounts, accounts.includeInNetWorth);
      }
      if (from < 41) {
        await _addColumnIfMissing(m, settings, settings.masterPhraseHash);
        await _addColumnIfMissing(m, settings, settings.masterPhraseSalt);
        await _addColumnIfMissing(
          m,
          settings,
          settings.masterPhraseAttemptThreshold,
        );
        await _addColumnIfMissing(m, settings, settings.failedPasscodeAttempts);
      }
      if (from < 42) {
        await _addColumnIfMissing(m, settings, settings.showBottomNavLabels);
      }
      if (from < 43) {
        await _addColumnIfMissing(m, settings, settings.extraBottomInset);
      }
      if (from < 44) {
        await _addColumnIfMissing(m, persons, persons.upiId);
        await _addColumnIfMissing(m, persons, persons.phone);
        await _addColumnIfMissing(m, persons, persons.paypal);
        await _addColumnIfMissing(m, settings, settings.myUpiId);
        await _addColumnIfMissing(m, settings, settings.myUpiName);
      }
      if (from < 45) {
        await _addColumnIfMissing(m, settings, settings.holdMenuEnabled);
        await _addColumnIfMissing(m, settings, settings.holdMenuSlots);
      }
      if (from < 46) {
        await m.createTable(groups);
        await m.createTable(groupMembers);
        await m.createTable(groupExpenses);
        await m.createTable(groupExpenseShares);
      }
      if (from < 47) {
        await _addColumnIfMissing(m, recurringRules, recurringRules.note);
      }
      if (from < 48) {
        await _addColumnIfMissing(
          m,
          recurringRules,
          recurringRules.promoAmount,
        );
        await _addColumnIfMissing(
          m,
          recurringRules,
          recurringRules.promoOccurrencesLeft,
        );
      }
      if (from < 49) {
        await _addColumnIfMissing(m, settings, settings.myPaypal);
      }
      if (from < 50) {
        await _addColumnIfMissing(m, persons, persons.venmo);
        await _addColumnIfMissing(m, persons, persons.cashapp);
        await _addColumnIfMissing(m, persons, persons.revolut);
        await _addColumnIfMissing(m, settings, settings.myVenmo);
        await _addColumnIfMissing(m, settings, settings.myCashapp);
        await _addColumnIfMissing(m, settings, settings.myRevolut);
      }
      if (from < 51) {
        await _addColumnIfMissing(m, settings, settings.upiEnabled);
        await _addColumnIfMissing(m, settings, settings.paypalEnabled);
        await _addColumnIfMissing(m, settings, settings.venmoEnabled);
        await _addColumnIfMissing(m, settings, settings.cashappEnabled);
        await _addColumnIfMissing(m, settings, settings.revolutEnabled);
      }
      if (from < 52) {
        await _addColumnIfMissing(m, settings, settings.lockScreenStyle);
      }
      if (from < 53) {
        await _addColumnIfMissing(
          m,
          settings,
          settings.screenshotReminderEnabled,
        );
      }
      if (from < 54) {
        await m.createTable(creditCardDetails);
      }
      if (from < 55) {
        // Adds RecurringRules.toAccountId and loosens categoryId to
        // nullable (a transfer rule carries neither) — SQLite can't
        // relax a NOT NULL via a plain ALTER TABLE, so this recreates the
        // table against the current Dart schema, copying existing rows by
        // column name.
        //
        // `newColumns` must list every column that doesn't exist in the
        // on-disk table *yet*, not just ones "new" as of v55: Drift builds
        // this recreate against today's full Dart table definition, so
        // foreignCurrencyCode/foreignAmount (only added later, in the
        // `from < 59` step below) would otherwise get copied from a column
        // that doesn't exist on a device migrating from below 55 in the
        // same run — "no such column: foreign_currency_code" (GitHub #112).
        // A hand-kept list missed v73's month_of_year the same way (GitHub
        // #145), so it's now derived from what's actually on disk.
        final missing = <GeneratedColumn>[
          for (final column in recurringRules.$columns)
            if (!await _hasColumn(recurringRules.actualTableName, column.name))
              column,
        ];
        await m.alterTable(TableMigration(recurringRules, newColumns: missing));
      }
      if (from < 56) {
        await _addColumnIfMissing(m, settings, settings.moreScreenViewMode);
      }
      if (from < 57) {
        await m.createTable(tagGroups);
        await m.createTable(tagGroupTags);
      }
      if (from < 58) {
        await _addColumnIfMissing(m, settings, settings.frequentIconKeys);
      }
      if (from < 59) {
        // GitHub #85 — a purely informational "originally paid in another
        // currency" annotation on transactions and the auto rules that post
        // them. Both columns on each table are always null together.
        await _addColumnIfMissing(
          m,
          transactions,
          transactions.foreignCurrencyCode,
        );
        await _addColumnIfMissing(m, transactions, transactions.foreignAmount);
        await _addColumnIfMissing(
          m,
          recurringRules,
          recurringRules.foreignCurrencyCode,
        );
        await _addColumnIfMissing(
          m,
          recurringRules,
          recurringRules.foreignAmount,
        );
      }
      if (from < 60) {
        // Multi-currency accounts — see
        // docs/superpowers/specs/2026-09-04-multi-currency-accounts-design.md.
        await m.createTable(currencyRates);
        await _addColumnIfMissing(m, accounts, accounts.currencyCode);
        await _addColumnIfMissing(m, transactions, transactions.currencyCode);
        await _addColumnIfMissing(
          m,
          transactions,
          transactions.fxRateToBaseMicros,
        );
        await _addColumnIfMissing(m, transactions, transactions.toAmount);
        await _addColumnIfMissing(m, transactions, transactions.toCurrencyCode);
        await _addColumnIfMissing(
          m,
          transactions,
          transactions.toFxRateToBaseMicros,
        );
      }
      if (from < 61) {
        // GitHub #100 — a Settings-level switch between the classic Budgets
        // screen and Envelope Mode's Ready to Assign as the primary
        // budgeting system. Neither system's own data changes.
        await _addColumnIfMissing(m, settings, settings.budgetingMode);
      }
      if (from < 62) {
        // GitHub #100 v2 — Budget (the ceiling system) is now always on for
        // everyone; the old Budgets-vs-Envelope choice becomes a single
        // Ready to Assign on/off switch instead. Backfill from the old
        // enum rather than defaulting everyone to off, so an existing
        // Envelope-mode user's accounts don't silently fall out of the pool.
        await _addColumnIfMissing(m, settings, settings.rtaEnabled);
        // GitHub #112: a *typed* `select(settings)` here used the mapper
        // generated for *today's* full schema — every column ever added
        // after v62 (unlock toggles at v64/65, `ussdPayEnabled` at v66, the
        // next one tomorrow) is simply absent from the row data this early
        // in the migration, not null, just missing, so the mapper's `!`
        // threw on a device migrating from below v62 straight to current.
        // Raw SQL for just the one column this step actually needs
        // (`budgeting_mode`, added the step right above and therefore
        // guaranteed to exist here) sidesteps the whole class of bug
        // instead of chasing it column by column.
        final row = await customSelect(
          'SELECT budgeting_mode FROM settings LIMIT 1',
        ).getSingleOrNull();
        if (row?.read<String?>('budgeting_mode') == 'envelope') {
          await update(
            settings,
          ).write(const SettingsCompanion(rtaEnabled: Value(true)));
        }
      }
      if (from < 63) {
        // GitHub #101 — saveable, switchable category templates.
        await m.createTable(categoryTemplates);
        await m.createTable(categoryTemplateItems);
      }
      if (from < 64) {
        // GitHub #104 — choose PIN, master password, or an authenticator
        // app (TOTP) as the app's unlock method, instead of PIN always
        // being it. `unlockMethod` defaults to `pin`, so every existing
        // install keeps today's exact behavior.
        await _addColumnIfMissing(m, settings, settings.unlockMethod);
        await _addColumnIfMissing(m, settings, settings.totpSecret);
      }
      if (from < 65) {
        // Independent on/off toggles per unlock method, OR semantics —
        // replaces both the old single-choice `unlockMethod` (GitHub #104)
        // and the `pinAndTotp` two-factor AND combo (GitHub #111): turning
        // on more than one method now means *any* of them unlocks, with
        // "try another method" on the lock screen to switch between
        // whichever are ready.
        await _addColumnIfMissing(m, settings, settings.pinUnlockEnabled);
        await _addColumnIfMissing(
          m,
          settings,
          settings.masterPhraseUnlockEnabled,
        );
        await _addColumnIfMissing(m, settings, settings.totpUnlockEnabled);
        // Backfill from the old single-choice value so an existing install
        // keeps unlocking exactly the way it already did — including a
        // `pinAndTotp` install, which now has *both* toggles on rather than
        // requiring both (a deliberate loosening from AND to OR; either
        // credential alone unlocks it from here on).
        //
        // `pinUnlockEnabled`'s column default is `true` (right for a *new*
        // row), but a plain `ADD COLUMN` stamps that same default onto
        // every *existing* row too — including ones whose old
        // `unlockMethod` was `masterPhrase` or `totp` alone, which must not
        // suddenly gain PIN as an extra OR'd method. Narrow it back down to
        // just the installs that actually had PIN active before this
        // migration.
        await customStatement(
          "UPDATE settings SET pin_unlock_enabled = 0 "
          "WHERE unlock_method NOT IN ('pin', 'pinAndTotp')",
        );
        await customStatement(
          "UPDATE settings SET master_phrase_unlock_enabled = 1 "
          "WHERE unlock_method = 'masterPhrase'",
        );
        await customStatement(
          "UPDATE settings SET totp_unlock_enabled = 1 "
          "WHERE unlock_method IN ('totp', 'pinAndTotp')",
        );
        // `pinAndTotp` is no longer a valid `UnlockMethod` name — repoint
        // the "which one to show first" column at a value that still is,
        // now that its old AND requirement lives as the OR of the two
        // toggles above.
        await customStatement(
          "UPDATE settings SET unlock_method = 'pin' "
          "WHERE unlock_method = 'pinAndTotp'",
        );
      }
      if (from < 66) {
        // "Pay without internet" (USSD *99#) beta — see settings.ussdPayEnabled.
        await _addColumnIfMissing(m, settings, settings.ussdPayEnabled);
      }
      if (from < 67) {
        // Transaction templates (GitHub #125).
        await m.createTable(transactionTemplates);
        await m.createTable(transactionTemplateTags);
      }
      if (from < 68) {
        // Keep-last-X backups (GitHub #131).
        await _addColumnIfMissing(m, settings, settings.backupRetentionMode);
        await _addColumnIfMissing(m, settings, settings.backupRetentionCount);
      }
      if (from < 69) {
        // Per-transaction icon/emoji, independent of category.
        await _addColumnIfMissing(m, transactions, transactions.customIcon);
      }
      if (from < 70) {
        // Event-triggered auto backups with a cooldown window (GitHub #132).
        await _addColumnIfMissing(
          m,
          settings,
          settings.autoBackupCooldownMinutes,
        );
        await _addColumnIfMissing(m, settings, settings.autoBackupPending);
      }
      if (from < 71) {
        // Importing a phone number + photo from "Pick from contacts" when
        // adding a person.
        await _addColumnIfMissing(m, persons, persons.photoPath);
      }
      if (from < 72) {
        // 3-tier app mode (Basic/Medium/Pro), plus Overflow + Rollover
        // budgets (GitHub #134).
        await _addColumnIfMissing(m, settings, settings.appMode);
        await _addColumnIfMissing(m, budgets, budgets.overflowTargetCategoryId);
        await _addColumnIfMissing(m, budgets, budgets.rolloverEnabled);
        await _addColumnIfMissing(m, budgets, budgets.rolloverDecayPct);

        // Auto-assign existing users a tier so nothing they already use
        // disappears: Pro if any account is already in Envelope Mode, else
        // Medium. Raw SQL rather than a typed `select` since this runs
        // before later migration steps might add columns a typed row
        // mapper for this version would otherwise choke decoding.
        final envelopeRows = await customSelect(
          'SELECT 1 FROM accounts WHERE envelope_mode = 1 LIMIT 1',
        ).get();
        await update(settings).write(
          SettingsCompanion(
            appMode: Value(
              envelopeRows.isNotEmpty ? AppMode.pro : AppMode.medium,
            ),
          ),
        );
      }
      if (from < 73) {
        // Yearly Auto rules, pinning a target month alongside the existing
        // day-of-month anchor.
        await _addColumnIfMissing(
          m,
          recurringRules,
          recurringRules.monthOfYear,
        );
      }
      if (from < 74) {
        // Optional per-account minimum-balance floor, warned about (never
        // enforced) when a transaction would take an account below it.
        await _addColumnIfMissing(m, accounts, accounts.minimumBalance);
      }
      if (from < 75) {
        // Rate-based interest tracking on a loan — reducing-balance EMI
        // split, total-interest projection, prepayment savings. All three
        // nullable, so an existing loan stays in "basic" mode untouched.
        await _addColumnIfMissing(m, loanDetails, loanDetails.interestRatePct);
        await _addColumnIfMissing(m, loanDetails, loanDetails.tenureMonths);
        await _addColumnIfMissing(m, loanDetails, loanDetails.startDate);
      }
      if (from < 76) {
        // Lock screen shortcut for screenshot blocking (GitHub #138).
        await _addColumnIfMissing(
          m,
          settings,
          settings.lockScreenScreenshotShortcut,
        );
      }
      if (from < 77) {
        // Settled tab on Persons — replaces the old silent auto-archive.
        await _addColumnIfMissing(m, persons, persons.isSettled);
        await _addColumnIfMissing(m, groups, groups.isSettled);
      }
      if (from < 78) {
        // Customize dashboard: which widgets, in what order.
        await _addColumnIfMissing(m, settings, settings.dashboardLayout);
      }
      if (from < 79) {
        // NCT — non-capturable transactions (GitHub #143).
        await _addColumnIfMissing(m, transactions, transactions.isNct);
      }
      if (from < 80) {
        // Dashboard Accounts widget: slider or one card (GitHub #164).
        await _addColumnIfMissing(m, settings, settings.dashboardAccountsStyle);
      }
      if (from < 81) {
        // Settings → Colours: money-direction colours and the transaction
        // icon's colour (GitHub #156). All nullable or defaulted, so every
        // existing install keeps today's colours.
        await _addColumnIfMissing(m, settings, settings.incomeColor);
        await _addColumnIfMissing(m, settings, settings.expenseColor);
        await _addColumnIfMissing(m, settings, settings.transferColor);
        await _addColumnIfMissing(m, settings, settings.personColor);
        await _addColumnIfMissing(m, settings, settings.txIconBackground);
        await _addColumnIfMissing(m, settings, settings.txIconColor);
      }
      if (from < 82) {
        // Contacts access asked before — hides contact buttons once it's
        // off (GitHub #167).
        await _addColumnIfMissing(
          m,
          settings,
          settings.contactsPermissionAsked,
        );
      }
      if (from < 83) {
        // Week starts on Sunday or Monday (GitHub #166).
        await _addColumnIfMissing(m, settings, settings.weekStart);
      }
      if (from < 84) {
        // Tags on person entries (GitHub #168).
        await m.createTable(personEntryTags);
      }
      if (from < 85) {
        // Currencies the person makes themselves.
        await m.createTable(customCurrencies);
      }
      if (from < 86) {
        // Modes — a trip or event the app focuses on while it's ON.
        await m.createTable(modes);
        await m.createTable(modeAccounts);
        await m.createTable(modeCategories);
        await m.createTable(modeTags);
        await _addColumnIfMissing(m, transactions, transactions.modeId);
        await _addColumnIfMissing(m, categories, categories.modeId);
        await _addColumnIfMissing(m, tags, tags.modeId);
        await _addColumnIfMissing(m, settings, settings.activeModeId);
      }
      if (from < 87) {
        // Modes v2 — people, allocations, limits, wallet, planned costs.
        await _addColumnIfMissing(m, personEntries, personEntries.modeId);
        await _addColumnIfMissing(
          m,
          transactionTemplates,
          transactionTemplates.modeId,
        );
        await _addColumnIfMissing(m, modeAccounts, modeAccounts.allocation);
        await _addColumnIfMissing(m, modes, modes.dailyLimit);
        await _addColumnIfMissing(m, modes, modes.spendLimit);
        await _addColumnIfMissing(m, modes, modes.walletAccountId);
        await _addColumnIfMissing(m, modes, modes.walletSourceAccountId);
        await _addColumnIfMissing(m, modes, modes.walletAmount);
        await _addColumnIfMissing(m, modes, modes.alerts);
        await m.createTable(modeCategoryLimits);
        await m.createTable(modePlannedCosts);
      }
      if (from < 88) {
        // A goal can show in money in / out (GitHub #173).
        await _addColumnIfMissing(m, goalDetails, goalDetails.showInMoneyInOut);
        // Running balance in account history (GitHub #150).
        await _addColumnIfMissing(m, settings, settings.showRunningBalance);
      }
      if (from < 89) {
        // A person can be linked to a Connector friend.
        await _addColumnIfMissing(m, persons, persons.remoteFriendId);
        await _addColumnIfMissing(m, persons, persons.remoteUsername);
        await _createPersonsFriendIndex();
      }
      if (from < 90) {
        // Share opens on the format sent last.
        await _addColumnIfMissing(m, settings, settings.shareFormat);
      }
      if (from < 91) {
        // A budget can alert at several levels (#186).
        await _addColumnIfMissing(m, budgets, budgets.alertLevels);
      }
      if (from < 92) {
        // A card's bill can pay itself (#183).
        await _addColumnIfMissing(
          m,
          recurringRules,
          recurringRules.payCardStatement,
        );
      }
      if (from < 93) {
        // An entry can be shared with a linked Connector friend.
        await _addColumnIfMissing(m, personEntries, personEntries.sharedRef);
        await _addColumnIfMissing(
          m,
          personEntries,
          personEntries.remoteEntryId,
        );
        await _addColumnIfMissing(m, personEntries, personEntries.sharedStatus);
        await _addColumnIfMissing(
          m,
          personEntries,
          personEntries.sharedAccount,
        );
        await _createSharedEntryIndexes();
      }
      if (from < 94) {
        // An account can hide its Transfer in / out shortcuts (#199).
        await _addColumnIfMissing(m, accounts, accounts.showTransferIn);
        await _addColumnIfMissing(m, accounts, accounts.showTransferOut);
      }
      if (from < 95) {
        // The interface language (#191); null follows the phone.
        await _addColumnIfMissing(m, settings, settings.languageCode);
      }
      // 96 (Local AI's memory) and 97 (`pending_txns.ai_read`) were Local AI,
      // which is gone — see 101. A database coming from before 96 simply
      // never gets either.
      if (from < 98) {
        // An account can be taken off Add Transaction's account strip.
        await _addColumnIfMissing(m, accounts, accounts.showOnAddPage);
      }
      if (from < 99) {
        // Each Dashboard widget's own options (hold a widget to edit).
        await _addColumnIfMissing(m, settings, settings.dashboardWidgetOptions);
      }
      if (from < 100) {
        // Where the user lives — country-specific defaults and voice add.
        await _addColumnIfMissing(m, settings, settings.countryCode);
      }
      if (from < 101) {
        // Local AI was taken out: its memory goes with it. A beta install
        // may still carry `pending_txns.ai_read` — nothing reads it, and
        // its default fills it on every insert, so it can stay.
        await customStatement('DROP TABLE IF EXISTS ai_memories');
        // Bank senders added from the templates people shared on GitHub
        // (#165 HDFC, #211 Federal Bank). Rules already there keep their
        // on/off; there was no way to delete one before this version.
        await _seedSenderRules();
      }
      if (from < 102) {
        // A tag can come pre-picked on every new transaction (#217).
        await _addColumnIfMissing(m, tags, tags.addToNew);
      }
      if (from < 103) {
        // Calendar days can show their amounts instead of dots (#218).
        await _addColumnIfMissing(m, settings, settings.calendarShowsAmounts);
      }
      if (from < 104) {
        // Send dues to PLANR, through Connector.
        await _addColumnIfMissing(m, settings, settings.shareDuesWithPlanr);
      }
      if (from < 105) {
        // Dues reach PLANR by default — the switch was off for a day of beta.
        await customStatement('UPDATE settings SET share_dues_with_planr = 1');
      }
      if (from < 106) {
        // A default account for new transactions (#226); Auto rules every
        // N days, weeks, months or years (#228).
        await _addColumnIfMissing(m, settings, settings.defaultAccountId);
        await _addColumnIfMissing(
          m,
          recurringRules,
          recurringRules.repeatEvery,
        );
      }
      if (from < 107) {
        // Add's "More options" remembers whether it was left open (#218).
        await _addColumnIfMissing(m, settings, settings.addShowsAllFields);
      }
      if (from < 108) {
        // Goals with an interest rate, compounding, a lock-in and an early
        // withdrawal penalty — fixed deposits and the like.
        await _addColumnIfMissing(m, goalDetails, goalDetails.interestRatePct);
        await _addColumnIfMissing(m, goalDetails, goalDetails.compounding);
        await _addColumnIfMissing(m, goalDetails, goalDetails.lockUntil);
        await _addColumnIfMissing(m, goalDetails, goalDetails.earlyPenaltyPct);
      }
      if (from < 109) {
        // Investments: groups, holdings and their price/buy/sell history.
        await m.createTable(investmentGroups);
        await m.createTable(holdings);
        await m.createTable(holdingEvents);
      }
      if (from < 110) {
        // Glass: Liquid Glass or Glassmorphism, and how glassy.
        await _addColumnIfMissing(m, settings, settings.glassStyle);
      }
      if (from < 111) {
        // The top bar's own buttons (GitHub #248).
        await _addColumnIfMissing(m, settings, settings.topBarButtons);
      }
      if (from < 112) {
        // What swiping a transaction does (GitHub #243).
        await _addColumnIfMissing(m, settings, settings.txSwipeActions);
      }
      if (from < 113) {
        // Budgets over several categories (GitHub #229).
        await m.createTable(multiBudgets);
        await m.createTable(multiBudgetCategories);
      }
      if (from < 114) {
        // Spending in the quick-add notification (GitHub #256).
        await _addColumnIfMissing(
          m,
          settings,
          settings.notificationSummaryEnabled,
        );
      }
      if (from < 115) {
        // Trips & events (GitHub #251): the layout of the list, and the
        // "I owe them" entry of a bill a friend paid on a trip now joins
        // the trip like every other share did.
        await _addColumnIfMissing(m, settings, settings.modesViewMode);
        await customStatement(
          'UPDATE person_entries SET mode_id = ('
          'SELECT m.id FROM modes m '
          'JOIN group_expenses ge ON ge.group_id = m.group_id '
          'JOIN group_expense_shares s ON s.group_expense_id = ge.id '
          'WHERE s.person_entry_id = person_entries.id LIMIT 1) '
          'WHERE mode_id IS NULL AND id IN ('
          'SELECT s.person_entry_id FROM group_expense_shares s '
          'JOIN group_expenses ge ON ge.id = s.group_expense_id '
          'JOIN modes m ON m.group_id = ge.group_id '
          'WHERE s.person_entry_id IS NOT NULL)',
        );
      }
      if (from < 116) {
        // Recently deleted, and first-use hints (GitHub #257).
        await m.createTable(deletedTransactions);
        await _addColumnIfMissing(m, settings, settings.seenHints);
        await _addColumnIfMissing(m, settings, settings.calendarHeatmap);
        // The tips are for someone new: an install that's already in use
        // starts with them seen, and can bring them back from the Guide.
        await customStatement(
          "UPDATE settings SET seen_hints = '${firstUseHintIds.join(',')}' "
          "WHERE seen_hints = ''",
        );
      }
      if (from < 117) {
        // Duress PIN (GitHub #245).
        await _addColumnIfMissing(m, settings, settings.duressPinHash);
        await _addColumnIfMissing(m, settings, settings.duressPinSalt);
        await _addColumnIfMissing(m, settings, settings.duressAction);
      }
      if (from < 118) {
        // Receipt photos in backups (GitHub #233).
        await _addColumnIfMissing(m, settings, settings.backupIncludesReceipts);
      }
      if (from < 119) {
        // Key file unlock (GitHub #242).
        await _addColumnIfMissing(m, settings, settings.keyFileHash);
        await _addColumnIfMissing(m, settings, settings.keyFileSalt);
        await _addColumnIfMissing(m, settings, settings.keyFileUnlockEnabled);
      }
      if (from < 120) {
        // Saving up for a planned trip: its goal and Auto rule.
        await _addColumnIfMissing(m, modes, modes.goalAccountId);
        await _addColumnIfMissing(m, modes, modes.savingRuleId);
      }
      if (from < 121) {
        // Budgets with a limit per category, and ones for a year.
        await _addColumnIfMissing(m, multiBudgets, multiBudgets.renewsMonthly);
        await _addColumnIfMissing(
          m,
          multiBudgetCategories,
          multiBudgetCategories.amount,
        );
      }
      if (from < 122) {
        // The fund or coin a holding's live price comes from.
        await _addColumnIfMissing(m, holdings, holdings.priceCode);
        await _addColumnIfMissing(m, holdings, holdings.priceName);
      }
      if (from < 123) {
        // One budget is the main one, and only it alerts by itself.
        await _addColumnIfMissing(m, settings, settings.mainBudgetId);
        await _keepOverAlerts();
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      // Must run before the typed `select(settings)` below — see doc
      // comment on [_repairInvalidUnlockMethod].
      await _repairInvalidUnlockMethod();
      await _repairNullSettingsColumns();
      final hasSettings = await select(settings).get();
      if (hasSettings.isEmpty) {
        await into(settings).insert(const SettingsCompanion());
      }
      // Before anything formats or validates a currency code.
      await _refreshCustomCurrencies();
      // Safety net. `recalculateBalances` now reads only `transactions`, so
      // an entry left without its ledger row (a migration that died halfway,
      // an old backup restored) would quietly stop affecting the balance.
      // This is a no-op once everything is linked.
      await backfillPersonTransactions();
      // Same idea: an old backup restored after this update has no
      // `listId` to import (see `importAll`), which reintroduces the
      // exact orphaned shape the v17 migration repairs.
      await backfillShoppingListIds();
      // And loans: a pre-1.6.5 backup has no `loanDetails` to import.
      await repairLoansWithoutDetails();
    },
  );

  /// One person per Connector friend. A plain index rather than a declared
  /// unique column: SQLite can't add a UNIQUE column to an existing table,
  /// and an index allows any number of unlinked (NULL) people.
  Future<void> _createPersonsFriendIndex() => customStatement(
    'CREATE UNIQUE INDEX IF NOT EXISTS persons_remote_friend_id '
    'ON persons (remote_friend_id)',
  );

  /// One local entry per shared one, either way round. Plain indexes for
  /// the same reason as [_createPersonsFriendIndex].
  Future<void> _createSharedEntryIndexes() async {
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS person_entries_shared_ref '
      'ON person_entries (shared_ref)',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS person_entries_remote_entry_id '
      'ON person_entries (remote_entry_id)',
    );
  }

  /// True if [table] already has a column named [column].
  ///
  /// `Migrator.createTable` already guards itself with `CREATE TABLE IF NOT
  /// EXISTS`, but `Migrator.addColumn` is a bare `ALTER TABLE ADD COLUMN`
  /// with no such guard — SQLite has no `ADD COLUMN IF NOT EXISTS`. If a
  /// database's stored `user_version` ever undercounts its real shape (a
  /// build from the rolling BETA-branch APK channel applied a step under a
  /// version number since reused for something else, a migration died
  /// half-way through a batched step, ...), re-running `addColumn` throws
  /// `duplicate column name` and the app can never open the database again
  /// — see GitHub #49 / #50. [_addColumnIfMissing] makes that a no-op
  /// instead.
  Future<bool> _hasColumn(String table, String column) async {
    final rows = await customSelect(
      "SELECT 1 FROM pragma_table_info('$table') WHERE name = '$column'",
    ).get();
    return rows.isNotEmpty;
  }

  Future<void> _addColumnIfMissing(
    Migrator m,
    TableInfo table,
    GeneratedColumn column,
  ) async {
    if (await _hasColumn(table.actualTableName, column.name)) return;
    await m.addColumn(table, column);
  }

  /// Repairs a `settings.unlock_method`/toggle value the generated row
  /// mapper can't decode: a name outside today's [UnlockMethod] set, or —
  /// the case the first attempt at this (GitHub #112) missed — outright
  /// `NULL`.
  ///
  /// Same rolling-BETA root cause as [_addColumnIfMissing]'s doc: an early
  /// iteration of GitHub #104/#111/#116 could have added `unlock_method`
  /// (or `pin_unlock_enabled`/`master_phrase_unlock_enabled`/
  /// `totp_unlock_enabled`) as nullable, with no default, before the
  /// released migration that added the same column `NOT NULL DEFAULT`. Once
  /// a device already has the column, [_addColumnIfMissing] skips re-adding
  /// it — so that device keeps a nullable column with real `NULL` rows,
  /// forever. `database.g.dart`'s row mapper reads every one of these with
  /// a `!` (non-nullable Dart fields), so `NULL` throws "Null check
  /// operator used on a null value" — not the enum-decode exception the
  /// first fix (PR #114) targeted — crashing every launch before the
  /// settings row can even be read, as "Couldn't open your data" with no
  /// way for the user to recover.
  ///
  /// This runs with raw SQL rather than a typed `select`/`update`, so an
  /// already-bad value is inspected and fixed *before* Drift's generated
  /// mapper ever gets a chance to throw on it.
  Future<void> _repairInvalidUnlockMethod() async {
    if (await _hasColumn('settings', 'unlock_method')) {
      final validNames = UnlockMethod.values.map((e) => e.name).toSet();
      final rows = await customSelect(
        'SELECT DISTINCT unlock_method FROM settings',
      ).get();
      for (final row in rows) {
        final value = row.read<String?>('unlock_method');
        if (value == null) {
          await customUpdate(
            'UPDATE settings SET unlock_method = ? WHERE unlock_method IS NULL',
            variables: [Variable.withString(UnlockMethod.pin.name)],
            updates: {settings},
          );
        } else if (!validNames.contains(value)) {
          await customUpdate(
            'UPDATE settings SET unlock_method = ? WHERE unlock_method = ?',
            variables: [
              Variable.withString(UnlockMethod.pin.name),
              Variable.withString(value),
            ],
            updates: {settings},
          );
        }
      }
    }
    // The three toggles default to "on" only for whichever method already
    // has a credential — same rule the v65 migration itself backfills new
    // rows with — rather than blindly flipping every stale NULL to off,
    // which could silently drop a still-configured method's only way in.
    if (await _hasColumn('settings', 'pin_unlock_enabled')) {
      await customStatement(
        'UPDATE settings SET pin_unlock_enabled = '
        '(passcode_hash IS NOT NULL) WHERE pin_unlock_enabled IS NULL',
      );
    }
    if (await _hasColumn('settings', 'master_phrase_unlock_enabled')) {
      await customStatement(
        'UPDATE settings SET master_phrase_unlock_enabled = '
        '(master_phrase_hash IS NOT NULL) '
        'WHERE master_phrase_unlock_enabled IS NULL',
      );
    }
    if (await _hasColumn('settings', 'totp_unlock_enabled')) {
      await customStatement(
        'UPDATE settings SET totp_unlock_enabled = '
        '(totp_secret IS NOT NULL) WHERE totp_unlock_enabled IS NULL',
      );
    }
  }

  /// Catch-all for the same rolling-BETA root cause as
  /// [_repairInvalidUnlockMethod], for every *other* `settings` column.
  ///
  /// That fix (PR #117) hand-patched only the unlock-method columns because
  /// those were the ones a user had actually hit. But issue #112 kept
  /// recurring afterward (see the issue's comment thread — reports on
  /// commits after #117 had already merged): the same "an early rolling-BETA
  /// build added this NOT NULL column nullable, before the officially
  /// released migration added it NOT NULL DEFAULT, so `_addColumnIfMissing`
  /// leaves it stuck NULL forever" shape applies to *any* column ever added
  /// after the initial schema, not just the unlock-method ones — e.g.
  /// [Settings.rtaEnabled] or [Settings.showCurrencySymbol]. Hand-patching
  /// one column at a time only fixes the specific report that already came
  /// in, leaving the same crash waiting on the next column.
  ///
  /// This walks every `settings` column and, for the ones that are `NOT
  /// NULL` with a plain constant default (which is every column added this
  /// way — see `database.g.dart`), coalesces a stray `NULL` to that default.
  /// It runs *after* [_repairInvalidUnlockMethod] so the smarter
  /// credential-aware defaults above still win for the columns they cover;
  /// this only catches whatever they don't.
  Future<void> _repairNullSettingsColumns() async {
    for (final column in settings.$columns) {
      if (column.$nullable) continue;
      // Safe to call before every column in today's Dart definition has
      // actually been added yet — see the mid-`onUpgrade` call below.
      if (!await _hasColumn('settings', column.name)) continue;
      final defaultValue = column.defaultValue;
      if (defaultValue is! Constant) continue;
      final value = defaultValue.value;
      if (value == null) continue;

      final Variable? variable = switch (value) {
        bool v => Variable.withBool(v),
        int v => Variable.withInt(v),
        String v => Variable.withString(v),
        double v => Variable.withReal(v),
        DateTime v => Variable.withDateTime(v),
        _ => null,
      };
      if (variable == null) continue;

      await customUpdate(
        'UPDATE settings SET "${column.name}" = ? '
        'WHERE "${column.name}" IS NULL',
        variables: [variable],
        updates: {settings},
      );
    }
  }

  /// v2 → v3: person entries used to poke the account balance directly, with no
  /// ledger row. Give each one that moved money a real `personOut`/`personIn`
  /// transaction, then rebuild balances from that single ledger.
  ///
  /// Inserts go in raw — `addTransaction` would adjust the cached balance a
  /// second time on top of what the old code already applied.
  ///
  /// **Idempotent**, and also run on every open (see `beforeOpen`) so an entry
  /// orphaned by a half-finished migration is repaired rather than silently
  /// dropped out of `recalculateBalances`, which now reads only `transactions`.
  Future<int> backfillPersonTransactions() async {
    final entries = await (select(
      personEntries,
    )..where((e) => e.accountId.isNotNull() & e.transactionId.isNull())).get();
    if (entries.isEmpty) return 0;

    for (final e in entries) {
      final person = await (select(
        persons,
      )..where((p) => p.id.equals(e.personId))).getSingleOrNull();

      final txId = await into(transactions).insert(
        TransactionsCompanion.insert(
          type: e.direction == PersonDirection.theyOwe
              ? TxType.personOut
              : TxType.personIn,
          amount: e.amount,
          accountId: e.accountId!,
          personId: Value(e.personId),
          date: e.date,
          note: Value(
            e.note ??
                (e.direction == PersonDirection.theyOwe
                    ? 'Gave to ${person?.name ?? 'person'}'
                    : 'Received from ${person?.name ?? 'person'}'),
          ),
        ),
      );

      await (update(personEntries)..where((x) => x.id.equals(e.id))).write(
        PersonEntriesCompanion(transactionId: Value(txId)),
      );
    }

    // The cache was built from the old two-ledger maths. Rebuild it from the
    // one ledger that now holds every movement.
    await recalculateBalances();
    return entries.length;
  }

  /// Gives a loan account that has lost its [LoanDetails] row a basic one
  /// back (no rate, so EMIs post without an interest split until the loan
  /// is edited). The Loans tab lists loans by that row, so without it a
  /// loan still counts on the Dashboard and in Accounts but is missing from
  /// Loans. Backups exported before 1.6.5 left `loanDetails` out, so
  /// restoring one, by hand or through Connector, brought every loan's
  /// account back without its row.
  ///
  /// The EMI and category come from an Auto rule paying into the loan, if
  /// there is one. The start date is left empty, which falls back to the
  /// account's creation date, as for any loan saved without a date.
  ///
  /// **Idempotent**, and run on every open (see `beforeOpen`) and after
  /// every import, for the same reason as [backfillShoppingListIds].
  Future<int> repairLoansWithoutDetails() async {
    final loans = await (select(
      accounts,
    )..where((a) => a.type.equalsValue(AccountType.loan))).get();
    if (loans.isEmpty) return 0;
    final tracked = {
      for (final d in await select(loanDetails).get()) d.accountId,
    };
    var repaired = 0;
    for (final loan in loans) {
      if (tracked.contains(loan.id)) continue;
      final rule =
          await (select(recurringRules)
                ..where((r) => r.toAccountId.equals(loan.id))
                ..orderBy([(r) => OrderingTerm(expression: r.id)])
                ..limit(1))
              .getSingleOrNull();
      await into(loanDetails).insert(
        LoanDetailsCompanion.insert(
          accountId: Value(loan.id),
          categoryId: Value(rule?.categoryId),
          emiAmount: Value(rule?.amount),
        ),
      );
      repaired++;
    }
    return repaired;
  }

  /// v16 -> v17: a shopping item made before named lists existed has no
  /// list. Moves every orphaned item onto one newly-created default list, so
  /// nothing already on a user's list vanishes.
  ///
  /// **Idempotent** (a second call finds nothing orphaned and does nothing),
  /// and also run on every open (see `beforeOpen`) for the same reason
  /// [backfillPersonTransactions] is: a backup taken before this update has
  /// no `listId` to import, which reintroduces this exact orphaned shape.
  Future<int> backfillShoppingListIds() async {
    final orphaned = await (select(
      shoppingItems,
    )..where((i) => i.listId.isNull())).get();
    if (orphaned.isEmpty) return 0;

    final defaultListId = await into(shoppingLists).insert(
      ShoppingListsCompanion.insert(
        name: 'Shopping List',
        colorValue: 0xFF16A34A,
      ),
    );
    await (update(shoppingItems)..where((i) => i.listId.isNull())).write(
      ShoppingItemsCompanion(listId: Value(defaultListId)),
    );
    return orphaned.length;
  }

  /// v20 -> v21: a goal used to be a metadata row pointing at some other
  /// account and reading its live balance. Raw SQL, not the typed API,
  /// because the `SavingsGoals` Dart table this once was no longer exists —
  /// see the migration step that calls this.
  ///
  /// For each old goal: a new [AccountType.goal] account is seeded with the
  /// linked account's current balance (the same "saved so far" figure the
  /// old UI showed), so the new goal starts already reflecting what the
  /// user was seeing — no transaction is fabricated to explain how it got
  /// there. The linked account itself is left completely untouched.
  ///
  /// Not private: exercised directly in `database_test.dart` against a
  /// hand-seeded `savings_goals` table, since this app has no schema-snapshot
  /// tooling to replay a real v13-v20 database through `onUpgrade`.
  @visibleForTesting
  Future<void> migrateSavingsGoalsToGoalAccounts() async {
    final exists = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name = 'savings_goals'",
    ).getSingleOrNull();
    if (exists == null) return;

    final oldGoals = await customSelect('SELECT * FROM savings_goals').get();
    for (final row in oldGoals) {
      await _createGoalAccountFromLegacy(
        name: row.read<String>('name'),
        colorValue: row.read<int>('color_value'),
        iconKey: row.read<String>('icon_key'),
        isArchived: row.read<bool>('is_archived'),
        createdAt: row.read<DateTime>('created_at'),
        targetAmount: Money(row.read<int>('target_amount')),
        targetDate: row.readNullable<DateTime>('target_date'),
        linkedAccountId: row.read<int>('account_id'),
      );
    }

    await customStatement('DROP TABLE savings_goals');
  }

  /// Shared by the live-database migration above and [importAll]'s handling
  /// of a backup taken before this version — both need to turn one old
  /// "goal that tracks another account" row into a real [AccountType.goal]
  /// account. [openingBalance] (not just [currentBalance]) carries the
  /// snapshot, or [recalculateBalances] — run after every import, and
  /// available any time from Settings — would rebuild this account from an
  /// empty ledger and silently zero it back out.
  Future<void> _createGoalAccountFromLegacy({
    required String name,
    required int colorValue,
    required String iconKey,
    required bool isArchived,
    required DateTime createdAt,
    required Money targetAmount,
    DateTime? targetDate,
    required int linkedAccountId,
  }) async {
    final linked = await (select(
      accounts,
    )..where((a) => a.id.equals(linkedAccountId))).getSingleOrNull();
    final savedSoFar = linked?.currentBalance ?? const Money.zero();

    final goalAccountId = await into(accounts).insert(
      AccountsCompanion.insert(
        name: name,
        type: AccountType.goal,
        colorValue: colorValue,
        iconKey: iconKey,
        openingBalance: savedSoFar,
        currentBalance: savedSoFar,
        isArchived: Value(isArchived),
        createdAt: Value(createdAt),
      ),
    );
    await into(goalDetails).insert(
      GoalDetailsCompanion.insert(
        accountId: Value(goalAccountId),
        targetAmount: targetAmount,
        targetDate: Value(targetDate),
      ),
    );
  }

  Future<void> _seedSenderRules() async {
    for (final r in kSeedSenderRules) {
      await into(senderRules).insert(
        SenderRulesCompanion.insert(senderPattern: r.pattern, bankName: r.bank),
        mode: InsertMode.insertOrIgnore,
      );
    }
  }

  // ── Seed ──────────────────────────────────────────────────────────────────

  Future<void> _seed() async {
    await into(settings).insert(const SettingsCompanion());
    await _seedDefaultAccountsAndCategories();
  }

  /// Just the starting ledger shape — one Cash account plus the default
  /// category set — shared by [_seed] (brand-new database) and
  /// [clearAllData] (an existing database wiped back to a fresh start), so
  /// neither can drift from the other.
  Future<void> _seedDefaultAccountsAndCategories() async {
    // Only Cash is seeded. The user adds their own Bank/Card accounts.
    await into(accounts).insert(
      AccountsCompanion.insert(
        name: 'Cash',
        type: AccountType.cash,
        colorValue: 0xFF16A34A,
        iconKey: 'cash',
        openingBalance: const Money.zero(),
        currentBalance: const Money.zero(),
      ),
    );

    const income = <(String, String, int)>[
      ('Salary', 'salary', 0xFF16A34A),
      ('Profit', 'profit', 0xFF0EA5E9),
      ('Gift', 'gift', 0xFFA855F7),
      ('Cash', 'cash', 0xFF22C55E),
      ('Interest', 'interest', 0xFF14B8A6),
      ('Refund', 'refund', 0xFF64748B),
    ];
    const expense = <(String, String, int)>[
      ('Rent', 'rent', 0xFFDC2626),
      ('Food', 'food', 0xFFF97316),
      ('Groceries', 'groceries', 0xFF84CC16),
      ('Transport', 'transport', 0xFF3B82F6),
      ('Bills', 'bills', 0xFF8B5CF6),
      ('Shopping', 'shopping', 0xFFEC4899),
      ('Health', 'health', 0xFFEF4444),
      ('Entertainment', 'entertainment', 0xFF06B6D4),
      ('EMI', 'emi', 0xFF78716C),
    ];

    var order = 0;
    for (final (name, icon, color) in income) {
      await into(categories).insert(
        CategoriesCompanion.insert(
          name: name,
          kind: CategoryKind.income,
          colorValue: color,
          iconKey: icon,
          sortOrder: Value(order++),
        ),
      );
    }
    order = 0;
    for (final (name, icon, color) in expense) {
      await into(categories).insert(
        CategoriesCompanion.insert(
          name: name,
          kind: CategoryKind.expense,
          colorValue: color,
          iconKey: icon,
          sortOrder: Value(order++),
        ),
      );
    }
  }

  /// Wipes every account, transaction, category, budget, person and
  /// everything else that makes up the ledger, then reseeds the same
  /// defaults a brand-new install gets — a fresh start without an actual
  /// reinstall.
  ///
  /// Preferences (currency, theme, passcode, notification and backup
  /// settings) are left alone — this resets the *data*, not the app around
  /// it. Bank-sender seed rules ([senderRules]) are static reference data,
  /// not user data, and stay too. Backup records are also left alone: they
  /// describe files still sitting in `Download/BACKUP XPENC` on the device,
  /// which this method never touches — forgetting about them here would just
  /// orphan them.
  ///
  /// Deletes go children-before-parents, the same order [importAll] already
  /// established, so foreign keys never reject a delete partway through.
  Future<void> clearAllData() => transaction(() async {
    await _deleteLedger();
    await _seedDefaultAccountsAndCategories();
  });

  /// Erases everything this database holds — the ledger, settings, the
  /// lock and every device-only table — and leaves it as a brand-new
  /// install would be: default settings (not onboarded), Cash and the
  /// default categories. The duress PIN's wipe (GitHub #245).
  ///
  /// Foreign keys are only checked at commit (`defer_foreign_keys`), by
  /// which point every table is empty, so no delete order can trip them.
  /// Then `VACUUM` rewrites the file, so deleted rows don't linger in free
  /// pages where a file-level reader could still find them.
  Future<void> factoryReset() async {
    await transaction(() async {
      await customStatement('PRAGMA defer_foreign_keys = ON');
      for (final table in allTables) {
        await delete(table).go();
      }
      await _seed();
      await _seedSenderRules();
    });
    try {
      await customStatement('VACUUM');
      await customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    } catch (_) {
      // The rows are gone either way; this only tidies the file.
    }
  }

  /// Every row of the ledger, children before parents so no foreign key
  /// rejects a delete partway through. Shared by [clearAllData] and
  /// [importAll] so the two can't drift apart again (they did: groups, loans
  /// and templates were missing from both, so a phone with a group could
  /// neither restore a backup nor start fresh).
  ///
  /// Leaves alone what isn't ledger: settings (only its pointers at
  /// ledger rows are cleared), bank-sender rules, custom currencies, backup
  /// records and OCR corrections.
  Future<void> _deleteLedger() async {
    await update(settings).write(
      const SettingsCompanion(
        quickAddAccountId: Value(null),
        activeModeId: Value(null),
        mainBudgetId: Value(null),
      ),
    );
    // A trip's wallet and goal point at accounts, which go before modes.
    await update(modes).write(
      const ModesCompanion(
        goalAccountId: Value(null),
        savingRuleId: Value(null),
        walletAccountId: Value(null),
        walletSourceAccountId: Value(null),
      ),
    );
    for (final table in ledgerTablesChildrenFirst) {
      await delete(table).go();
    }
  }

  /// The tables [_deleteLedger] empties, in the order it empties them.
  ///
  /// A list rather than a run of deletes so `clear_all_data_test.dart` can
  /// hold it against SQLite's own foreign keys: every table must be here or
  /// knowingly kept, and every table pointing at one here must come before
  /// it. #175 was this drifting — 1.6.4 skipped loans, templates and group
  /// expenses, so "Clear all data" died on `DELETE FROM categories`.
  @visibleForTesting
  List<TableInfo> get ledgerTablesChildrenFirst => [
    // Recently deleted points at nothing: its rows name ids that a fresh
    // start or a restored backup would give to other entries.
    deletedTransactions,
    // Investments point only at each other.
    holdingEvents,
    holdings,
    investmentGroups,
    budgetAlerts,
    pendingTxns,
    merchantRules,
    reminders,
    personEntryTags,
    // Shares point at person entries, transactions and expenses; expenses
    // and members point at groups, persons, accounts and categories.
    groupExpenseShares,
    groupExpenses,
    groupMembers,
    personEntries,
    budgets,
    multiBudgetCategories,
    multiBudgets,
    // Both reference transactions/categories, so they go before either.
    transactionSplits,
    transactionTags,
    // References two transactions, so it goes before that delete too.
    transactionLinks,
    // References accounts and categories, so it goes before both deletes.
    allocations,
    // Reference accounts, categories and tags, so before those deletes.
    goalDetails,
    creditCardDetails,
    loanDetails,
    transactionTemplateTags,
    transactionTemplates,
    categoryTemplateItems,
    categoryTemplates,
    modeAccounts,
    modeCategories,
    modeTags,
    modeCategoryLimits,
    modePlannedCosts,
    transactions,
    // References recurringRules and tags, so it goes before both deletes.
    recurringRuleTags,
    // References accounts/categories, and transactions.recurringRuleId
    // references it back — so it goes after that delete, before these.
    recurringRules,
    persons,
    categories,
    accounts,
    // References tags and tagGroups, so it goes before both deletes.
    tagGroupTags,
    tagGroups,
    tags,
    // Items reference lists, so they go first.
    shoppingItems,
    shoppingLists,
    // Transactions, categories and tags point at modes; modes at groups.
    modes,
    groups,
    currencyRates,
  ];

  /// Before the main budget (schema 123) every named budget alerted on going
  /// over, chosen levels or not. One without levels gets 100%, so it still
  /// speaks up now that such a budget is quiet unless it's the main one.
  Future<void> _keepOverAlerts() => customStatement(
    "UPDATE multi_budgets SET alert_levels = '100' WHERE alert_levels = ''",
  );

  // ── Balance mechanics ─────────────────────────────────────────────────────

  /// Debit cards and UPI instruments hold no balance of their own — they draw
  /// from the bank they are linked to. Resolve to the account that actually
  /// holds the money, so `Bank + Debit Card` can never double-count.
  Future<int> _balanceTarget(int accountId) async {
    final row = await (select(
      accounts,
    )..where((a) => a.id.equals(accountId))).getSingle();
    return row.linkedAccountId ?? row.id;
  }

  Future<void> _adjust(int accountId, Money delta) async {
    if (delta.isZero) return;
    final target = await _balanceTarget(accountId);
    await customUpdate(
      'UPDATE accounts SET current_balance = current_balance + ? WHERE id = ?',
      variables: [Variable.withInt(delta.paise), Variable.withInt(target)],
      updates: {accounts},
    );
  }

  /// Net effect of one transaction on account balances, applied or reversed.
  Future<void> _applyTxEffect(TransactionRow t, {required bool reverse}) async {
    final sign = reverse ? -1 : 1;
    final amt = Money(t.amount.paise * sign);

    switch (t.type) {
      case TxType.income:
      // Money came back from a person (they repaid you, or you borrowed).
      case TxType.personIn:
      case TxType.correctionIn:
        await _adjust(t.accountId, amt);
      case TxType.expense:
      // Money went to a person (you lent, or you repaid them).
      case TxType.personOut:
      case TxType.correctionOut:
        await _adjust(t.accountId, -amt);
      case TxType.transfer:
        await _adjust(t.accountId, -amt);
        final creditAmt = t.toAmount == null
            ? amt
            : Money(t.toAmount!.paise * sign);
        await _adjust(t.toAccountId!, creditAmt);
    }
  }

  /// Shared by [_validateTx] and [_validateRecurringRule] — the foreign
  /// currency annotation (GitHub #85) is optional, but never half-set.
  void _validateForeignCurrency(String? code, Money? amount) {
    if (code == null && amount == null) return;
    if (code == null || amount == null) {
      throw ArgumentError(
        tr(
          'A foreign amount needs a currency, and a foreign currency needs an '
          'amount.',
        ),
      );
    }
    if (!amount.isPositive) {
      throw ArgumentError(tr('Foreign amount must be positive.'));
    }
    if (currencyForCode(code).code != code) {
      throw ArgumentError(tr('Unknown currency code: {0}.', [code]));
    }
  }

  Future<void> _validateTx({
    required TxType type,
    required Money amount,
    required int accountId,
    int? toAccountId,
    int? categoryId,
    int? personId,
    String? payee,
    int? recurringRuleId,
    String? foreignCurrencyCode,
    Money? foreignAmount,
    int? editedFromAccountId,
  }) async {
    _validateForeignCurrency(foreignCurrencyCode, foreignAmount);
    // Zero is a legitimate income/expense (GitHub #87) — a free item, a
    // discount that fully covers the price, a promo month that costs
    // nothing. A transfer or person movement of ₹0 has no real meaning
    // (nothing actually moved), so those stay strictly positive.
    final amountValid = type.isIncomeOrExpense
        ? !amount.isNegative
        : amount.isPositive;
    if (!amountValid) {
      throw ArgumentError(
        type.isIncomeOrExpense
            ? tr('Amount cannot be negative; direction comes from type.')
            : tr('Amount must be positive; direction comes from type.'),
      );
    }
    // Goals and loans are not spendable accounts — they are only ever funded
    // or drawn down by a transfer (or set straight by a balance correction).
    // The one exception: a goal with "Show in Money in / out" on (GitHub
    // #173) takes money in and money out directly. Editing an entry that
    // already sits on a goal keeps working after the switch goes off.
    if (type != TxType.transfer && !type.isCorrection) {
      final account = await (select(
        accounts,
      )..where((a) => a.id.equals(accountId))).getSingleOrNull();
      if (account?.type == AccountType.loan) {
        throw ArgumentError(
          tr(
            'A goal or loan account is not spendable — transfer funds instead.',
          ),
        );
      }
      if (account?.type == AccountType.goal) {
        final allowed =
            type.isIncomeOrExpense &&
            (accountId == editedFromAccountId ||
                await _goalShowsInMoneyInOut(accountId));
        if (!allowed) {
          throw ArgumentError(
            type.isIncomeOrExpense
                ? tr(
                    'Turn on "Show in Money in / out" on this goal to use it '
                    'here — or transfer funds instead.',
                  )
                : tr(
                    'A goal or loan account is not spendable — transfer funds '
                    'instead.',
                  ),
          );
        }
      }
    }
    // An income/expense may name a person too — a person picked as its payee
    // (e.g. money given to a parent that won't come back). That link is only
    // a label: balances come from PersonEntries, so it never counts toward
    // owe/due.
    if (!type.isPersonMovement && !type.isIncomeOrExpense && personId != null) {
      throw ArgumentError(
        tr('Only a person movement or payee names a person.'),
      );
    }
    if (!type.isIncomeOrExpense && payee != null) {
      throw ArgumentError(tr('Only money in or money out can have a payee.'));
    }
    if (!type.isIncomeOrExpense &&
        type != TxType.transfer &&
        recurringRuleId != null) {
      throw ArgumentError(
        tr('Only money in, money out or a transfer can come from a rule.'),
      );
    }
    switch (type) {
      case TxType.transfer:
        if (toAccountId == null) {
          throw ArgumentError(tr('A transfer needs a destination account.'));
        }
        if (toAccountId == accountId) {
          throw ArgumentError(tr('Cannot transfer to the same account.'));
        }
        if (categoryId != null) {
          final from = await (select(
            accounts,
          )..where((a) => a.id.equals(accountId))).getSingleOrNull();
          final to = await (select(
            accounts,
          )..where((a) => a.id.equals(toAccountId))).getSingleOrNull();
          final touchesGoalOrLoan = {
            from?.type,
            to?.type,
          }.any((t) => t == AccountType.goal || t == AccountType.loan);
          if (!touchesGoalOrLoan) {
            throw ArgumentError(
              tr('Only a goal or loan contribution can carry a category.'),
            );
          }
        }
      case TxType.personOut:
      case TxType.personIn:
        if (personId == null) {
          throw ArgumentError(tr('A person movement must name the person.'));
        }
        if (categoryId != null) {
          throw ArgumentError(
            tr(
              'Lending is not spending — a person movement carries no category.',
            ),
          );
        }
        if (toAccountId != null) {
          throw ArgumentError(tr('Only transfers have a destination account.'));
        }
      case TxType.income:
      case TxType.expense:
        if (toAccountId != null) {
          throw ArgumentError(tr('Only transfers have a destination account.'));
        }
      case TxType.correctionIn:
      case TxType.correctionOut:
        if (categoryId != null || personId != null || toAccountId != null) {
          throw ArgumentError(
            tr('A balance correction only names its account and amount.'),
          );
        }
    }
  }

  // ── Transactions ──────────────────────────────────────────────────────────

  /// Best-effort: a receipt photo missing from disk (moved, already gone, a
  /// restored backup pointing at a path that never existed on this device) is
  /// never a reason to fail the transaction write it's attached to.
  Future<void> _deleteReceiptFile(String? path) async {
    if (path == null) return;
    await StoredImages.delete(path);
  }

  /// Resolves what [accountId] should stamp onto a transaction posted on
  /// [date]: `(null, null)` for a parent-currency account, or its currency
  /// code plus the rate snapshot for a foreign-currency one. Throws if the
  /// account is foreign-currency but no rate has been entered yet as of
  /// that date — silently falling back to 1:1 would quietly corrupt every
  /// downstream total, so this fails loudly instead and the UI is
  /// responsible for steering the user to the Currency settings screen
  /// first.
  Future<(String?, int?)> _resolveTxCurrency(
    int accountId,
    DateTime date,
  ) async {
    final account = await (select(
      accounts,
    )..where((a) => a.id.equals(accountId))).getSingle();
    final code = account.currencyCode;
    if (code == null) return (null, null);
    final rate = await latestRate(code, asOf: date);
    if (rate == null) {
      throw ArgumentError(
        tr(
          'No exchange rate set for {0} yet — add one in Settings > '
          'Currency before posting this transaction.',
          [code],
        ),
      );
    }
    return (code, rate.rateToBaseMicros);
  }

  Future<int> addTransaction({
    required TxType type,
    required Money amount,
    required int accountId,
    int? toAccountId,
    int? categoryId,
    int? personId,
    required DateTime date,
    String? note,
    String? payee,
    int? recurringRuleId,
    String? imagePath,
    bool needsAmountReview = false,
    String? foreignCurrencyCode,
    Money? foreignAmount,
    String? customIcon,
    bool isNct = false,
    // The mode (trip) this joins — see [Transactions.modeId]. Only hand-entry
    // call sites pass it; nothing here infers it from the active mode.
    int? modeId,
    // Interest credited to a goal (see [addGoalInterest]): money in on a
    // goal, allowed whether or not "Show in Money in / out" is on.
    bool goalInterest = false,
  }) async {
    await _validateTx(
      type: type,
      amount: amount,
      accountId: accountId,
      toAccountId: toAccountId,
      categoryId: categoryId,
      personId: personId,
      payee: payee,
      recurringRuleId: recurringRuleId,
      foreignCurrencyCode: foreignCurrencyCode,
      foreignAmount: foreignAmount,
      editedFromAccountId: goalInterest && type == TxType.income
          ? accountId
          : null,
    );

    final (sourceCode, sourceRate) = await _resolveTxCurrency(accountId, date);

    String? toCode;
    int? toRate;
    Money? toAmt;
    if (type == TxType.transfer && toAccountId != null) {
      final resolved = await _resolveTxCurrency(toAccountId, date);
      toCode = resolved.$1;
      toRate = resolved.$2;
      if (toCode != sourceCode) {
        final sourceBase = sourceCode == null
            ? amount
            : convertUsingRate(amount, sourceRate!);
        toAmt = toCode == null
            ? sourceBase
            : Money((sourceBase.paise * currencyRateScale) ~/ toRate!);
      }
    }

    return transaction(() async {
      final id = await into(transactions).insert(
        TransactionsCompanion.insert(
          type: type,
          amount: amount,
          accountId: accountId,
          toAccountId: Value(toAccountId),
          categoryId: Value(categoryId),
          personId: Value(personId),
          date: date,
          note: Value(note),
          payee: Value(payee),
          recurringRuleId: Value(recurringRuleId),
          imagePath: Value(imagePath),
          needsAmountReview: Value(needsAmountReview),
          // Set in the same insert, never after: a list watching the ledger
          // must not get one frame of this row unfrosted.
          isNct: Value(isNct),
          foreignCurrencyCode: Value(foreignCurrencyCode),
          foreignAmount: Value(foreignAmount),
          currencyCode: Value(sourceCode),
          fxRateToBaseMicros: Value(sourceRate),
          toAmount: Value(toAmt),
          toCurrencyCode: Value(toCode),
          toFxRateToBaseMicros: Value(toRate),
          customIcon: Value(customIcon),
          modeId: Value(modeId),
        ),
      );
      final row = await (select(
        transactions,
      )..where((t) => t.id.equals(id))).getSingle();
      await _applyTxEffect(row, reverse: false);
      return id;
    });
  }

  /// Posts one expense split across several accounts at once — e.g. ₹25
  /// from the bank, ₹5 cash, ₹0.80 from a prepaid balance, for one ₹30.80
  /// purchase. Each [legs] entry becomes its own ordinary transaction row,
  /// all sharing a `paymentGroupId` — see the doc on
  /// `Transactions.paymentGroupId`. Returns every leg's id, first leg
  /// (the group's anchor) first.
  ///
  /// Expense-only and deliberately kept apart from [TransactionSplits]
  /// (which splits one expense across *categories* instead of accounts) —
  /// combining both at once is a 2-D matrix this app doesn't offer yet.
  Future<List<int>> addHybridPaymentTransaction({
    required List<({int accountId, Money amount})> legs,
    int? categoryId,
    required DateTime date,
    String? note,
    String? payee,
    int? personId,
    String? imagePath,
    String? customIcon,
    bool isNct = false,
    int? modeId,
  }) async {
    if (legs.length < 2) {
      throw ArgumentError(tr('A split payment needs at least two accounts.'));
    }
    for (final leg in legs) {
      await _validateTx(
        type: TxType.expense,
        amount: leg.amount,
        accountId: leg.accountId,
        categoryId: categoryId,
        personId: personId,
        payee: payee,
      );
    }

    return transaction(() async {
      final ids = <int>[];
      for (final leg in legs) {
        // The receipt (if any) is attached to the anchor leg only — the
        // rest are plain money movements with nothing more to say. Same
        // reasoning for the custom icon.
        final isAnchor = ids.isEmpty;
        ids.add(
          await into(transactions).insert(
            TransactionsCompanion.insert(
              type: TxType.expense,
              amount: leg.amount,
              accountId: leg.accountId,
              categoryId: Value(categoryId),
              date: date,
              note: Value(note),
              payee: Value(payee),
              personId: Value(personId),
              imagePath: Value(isAnchor ? imagePath : null),
              customIcon: Value(isAnchor ? customIcon : null),
              // Every leg: each one names the same payee and note.
              isNct: Value(isNct),
              // Every leg too — the payment is in the mode as a whole.
              modeId: Value(modeId),
            ),
          ),
        );
      }

      // Every leg — including the anchor itself — points at the first
      // leg's id, so "every row in this group" is one equality filter with
      // no separate id space to track.
      final groupId = ids.first;
      await (update(transactions)..where((t) => t.id.isIn(ids))).write(
        TransactionsCompanion(paymentGroupId: Value(groupId)),
      );

      for (final id in ids) {
        final row = await (select(
          transactions,
        )..where((t) => t.id.equals(id))).getSingle();
        await _applyTxEffect(row, reverse: false);
      }
      return ids;
    });
  }

  /// Posts a cash expense where part of the change received lands in a
  /// different account instead of back in the paying one — e.g. paying with
  /// a banknote and the coins received as change go into a separate "Coins"
  /// account (see GitHub #55). [amount] is the real cost of the purchase
  /// (never the amount handed over) — the change leg is an ordinary
  /// transfer of [changeAmount] out of [accountId] into [changeAccountId],
  /// linked to the expense via `paymentGroupId` the same way a hybrid
  /// payment's legs are. Returns `[expenseId, changeId]`.
  Future<List<int>> addExpenseWithChange({
    required Money amount,
    required int accountId,
    int? categoryId,
    required int changeAccountId,
    required Money changeAmount,
    required DateTime date,
    String? note,
    String? payee,
    int? personId,
    String? imagePath,
    String? customIcon,
    int? modeId,
  }) async {
    if (changeAccountId == accountId) {
      throw ArgumentError(tr('Change must go to a different account.'));
    }
    await _validateTx(
      type: TxType.expense,
      amount: amount,
      accountId: accountId,
      categoryId: categoryId,
      personId: personId,
      payee: payee,
    );
    await _validateTx(
      type: TxType.transfer,
      amount: changeAmount,
      accountId: accountId,
      toAccountId: changeAccountId,
    );

    return transaction(() async {
      final expenseId = await into(transactions).insert(
        TransactionsCompanion.insert(
          type: TxType.expense,
          amount: amount,
          accountId: accountId,
          categoryId: Value(categoryId),
          date: date,
          note: Value(note),
          payee: Value(payee),
          personId: Value(personId),
          imagePath: Value(imagePath),
          customIcon: Value(customIcon),
          modeId: Value(modeId),
        ),
      );
      final changeId = await into(transactions).insert(
        TransactionsCompanion.insert(
          type: TxType.transfer,
          amount: changeAmount,
          accountId: accountId,
          toAccountId: Value(changeAccountId),
          date: date,
          modeId: Value(modeId),
        ),
      );

      final ids = [expenseId, changeId];
      // Same anchor-points-at-itself shape as a hybrid payment's legs — see
      // the doc on [Transactions.paymentGroupId].
      await (update(transactions)..where((t) => t.id.isIn(ids))).write(
        TransactionsCompanion(paymentGroupId: Value(expenseId)),
      );

      for (final id in ids) {
        final row = await (select(
          transactions,
        )..where((t) => t.id.equals(id))).getSingle();
        await _applyTxEffect(row, reverse: false);
      }
      return ids;
    });
  }

  /// Every leg of the split payment [transactionId] belongs to, itself
  /// included — empty for an ordinary, ungrouped transaction.
  Future<List<TransactionRow>> paymentGroupLegs(int transactionId) async {
    final row = await (select(
      transactions,
    )..where((t) => t.id.equals(transactionId))).getSingleOrNull();
    final groupId = row?.paymentGroupId;
    if (groupId == null) return const [];
    return (select(
      transactions,
    )..where((t) => t.paymentGroupId.equals(groupId))).get();
  }

  // ── Transaction links (GitHub #64) ──────────────────────────────────────

  /// Every transaction manually linked to [transactionId], either direction
  /// — see [TransactionLinks].
  Future<List<TransactionRow>> linkedTransactions(int transactionId) async {
    final rows =
        await (select(transactionLinks)..where(
              (l) =>
                  l.transactionAId.equals(transactionId) |
                  l.transactionBId.equals(transactionId),
            ))
            .get();
    if (rows.isEmpty) return const [];
    final otherIds = rows.map(
      (r) => r.transactionAId == transactionId
          ? r.transactionBId
          : r.transactionAId,
    );
    return (select(transactions)..where((t) => t.id.isIn(otherIds))).get();
  }

  Stream<List<TransactionLinkRow>> watchTransactionLinks() =>
      select(transactionLinks).watch();

  /// Links [aId] and [bId] together, both directions at once — tapping
  /// either transaction's link chip reaches the other. Linking an
  /// already-linked pair again is a silent no-op rather than a duplicate-row
  /// error, since the picker has no way to know a link already exists.
  Future<void> addTransactionLink(int aId, int bId) async {
    if (aId == bId) {
      throw ArgumentError(tr('A transaction cannot be linked to itself.'));
    }
    final lo = aId < bId ? aId : bId;
    final hi = aId < bId ? bId : aId;
    await into(transactionLinks).insert(
      TransactionLinksCompanion.insert(transactionAId: lo, transactionBId: hi),
      mode: InsertMode.insertOrIgnore,
    );
    // A refund linked to its purchase moves to the purchase's budget
    // period (GitHub #201): every spend watcher reads links, so re-run them.
    markTablesUpdated({transactions});
  }

  /// Removes the link between [aId] and [bId], if any.
  Future<void> removeTransactionLink(int aId, int bId) async {
    final lo = aId < bId ? aId : bId;
    final hi = aId < bId ? bId : aId;
    await (delete(transactionLinks)..where(
          (l) => l.transactionAId.equals(lo) & l.transactionBId.equals(hi),
        ))
        .go();
    markTablesUpdated({transactions});
  }

  /// Refunds (GitHub #201) — money in under a money-out category, so it
  /// gives back to that category's budget — each mapped to the date of the
  /// purchase it is linked to, the earliest if several. A refund linked to
  /// a purchase counts in that purchase's budget period, wherever the money
  /// itself landed; one with no link counts on its own date.
  Future<Map<int, DateTime>> refundPurchaseDates() async {
    final links = await select(transactionLinks).get();
    if (links.isEmpty) return const {};
    final ids = {
      for (final l in links) ...[l.transactionAId, l.transactionBId],
    };
    final rows = {
      for (final t in await (select(
        transactions,
      )..where((t) => t.id.isIn(ids))).get())
        t.id: t,
    };
    final kinds = {
      for (final c in await select(categories).get()) c.id: c.kind,
    };
    return refundHomeDates(links: links, transactions: rows, kinds: kinds);
  }

  /// [refundPurchaseDates]' rule on rows already in hand — also what the
  /// in-memory providers use, so every screen agrees.
  static Map<int, DateTime> refundHomeDates({
    required Iterable<TransactionLinkRow> links,
    required Map<int, TransactionRow> transactions,
    required Map<int, CategoryKind> kinds,
  }) {
    final out = <int, DateTime>{};
    void consider(TransactionRow? refund, TransactionRow? purchase) {
      if (refund == null || purchase == null) return;
      if (!isRefund(refund, kinds)) return;
      if (purchase.type != TxType.expense) return;
      final had = out[refund.id];
      if (had == null || purchase.date.isBefore(had)) {
        out[refund.id] = purchase.date;
      }
    }

    for (final l in links) {
      final a = transactions[l.transactionAId];
      final b = transactions[l.transactionBId];
      consider(a, b);
      consider(b, a);
    }
    return out;
  }

  /// Money in under a money-out category — a refund (GitHub #201). It
  /// reduces that category's spending in budgets and category totals, but
  /// stays money in for balances and Money in/out totals.
  static bool isRefund(TransactionRow t, Map<int, CategoryKind> kinds) =>
      t.type == TxType.income &&
      t.categoryId != null &&
      kinds[t.categoryId] == CategoryKind.expense;

  /// Deletes a transaction, putting its balance back. Unless [keep] is
  /// false, it goes to Recently deleted first (GitHub #257) — see
  /// [restoreDeletedTransaction] — and its receipt photo stays until it's
  /// gone from there for good. Returns its Recently deleted id, or null when
  /// not kept.
  ///
  /// [keep] is false where the delete is part of something else going —
  /// a person's entry, a group's expense, a pending capture undone: a
  /// transaction restored without its owner would claim a debt was settled
  /// or a bill was split.
  Future<int?> deleteTransaction(int id, {bool keep = true}) {
    return transaction(() async {
      final row = await (select(
        transactions,
      )..where((t) => t.id.equals(id))).getSingle();

      // A person movement belongs to that person's ledger. Deleting only the
      // money row would reverse the balance while still claiming the debt was
      // settled. Refuse, and send the user to the person instead.
      // (`deletePersonEntry` removes its entry first, so it never trips this.)
      final owner = await (select(
        personEntries,
      )..where((e) => e.transactionId.equals(id))).getSingleOrNull();
      if (owner != null) {
        throw ArgumentError(
          tr('This belongs to a person. Delete it from their page instead.'),
        );
      }

      // Recently deleted keeps all it takes to put it back as it was —
      // read before the deletes below drop or unhook any of it.
      int? trashId;
      if (keep) {
        final payload = <String, Object?>{
          'v': 1,
          'tx': _snapshotOf(row),
          'tags': [
            for (final t in await (select(
              transactionTags,
            )..where((t) => t.transactionId.equals(id))).get())
              _snapshotOf(t),
          ],
          'splits': [
            for (final t in await (select(
              transactionSplits,
            )..where((t) => t.transactionId.equals(id))).get())
              _snapshotOf(t),
          ],
          'links': [
            for (final t in await (select(transactionLinks)..where(
                  (l) => l.transactionAId.equals(id) |
                      l.transactionBId.equals(id),
                ))
                .get())
              _snapshotOf(t),
          ],
          'reminders': await (select(reminders)
                ..where((r) => r.transactionId.equals(id)))
              .map((r) => r.id)
              .get(),
          'plannedCosts': await (select(modePlannedCosts)
                ..where((c) => c.transactionId.equals(id)))
              .map((c) => c.id)
              .get(),
          'pending': await (select(pendingTxns)
                ..where((t) => t.createdTransactionId.equals(id)))
              .map((t) => t.id)
              .get(),
          'legs': await (select(transactions)
                ..where((t) => t.paymentGroupId.equals(id)))
              .map((t) => t.id)
              .get(),
          'shares': await (select(groupExpenseShares)
                ..where((s) => s.transactionId.equals(id)))
              .map((s) => s.id)
              .get(),
        };
        trashId = await into(deletedTransactions).insert(
          DeletedTransactionsCompanion.insert(
            transactionId: id,
            payload: jsonEncode(payload),
            deletedAt: DateTime.now(),
          ),
        );
      }

      await _applyTxEffect(row, reverse: true);

      // Other rows point at this transaction. Clear those references first or
      // the foreign key constraint fires and the delete throws — leaving the
      // money reversed but the row still there.
      await (update(reminders)..where((r) => r.transactionId.equals(id))).write(
        const RemindersCompanion(transactionId: Value(null)),
      );
      // A mode's planned cost goes back to unpaid.
      await (update(modePlannedCosts)..where((c) => c.transactionId.equals(id)))
          .write(const ModePlannedCostsCompanion(transactionId: Value(null)));
      await (update(pendingTxns)
            ..where((t) => t.createdTransactionId.equals(id)))
          .write(const PendingTxnsCompanion(createdTransactionId: Value(null)));
      // Deleting a hybrid-payment group's anchor leg must not orphan the
      // other legs' foreign key — ungroup them instead. They stay exactly
      // as valid, ordinary transactions on their own.
      await (update(transactions)..where((t) => t.paymentGroupId.equals(id)))
          .write(const TransactionsCompanion(paymentGroupId: Value(null)));
      // A tag link (or split line) is meaningless without its transaction —
      // drop the rows outright rather than nulling a reference, unlike the
      // two updates above.
      await (delete(
        transactionTags,
      )..where((t) => t.transactionId.equals(id))).go();
      await (delete(
        transactionSplits,
      )..where((s) => s.transactionId.equals(id))).go();
      // A manual link is meaningless once one side is gone — same hard
      // delete as the tag/split rows above, not a null-out.
      await (delete(transactionLinks)..where(
            (l) => l.transactionAId.equals(id) | l.transactionBId.equals(id),
          ))
          .go();
      // Kept in Recently deleted, the photo waits until it's gone from there.
      if (!keep) await _deleteReceiptFile(row.imagePath);

      await (delete(transactions)..where((t) => t.id.equals(id))).go();
      return trashId;
    });
  }

  // ── Recently deleted (GitHub #257) ─────────────────────────────────────

  /// How many days a deleted transaction can still be put back.
  static const recentlyDeletedDays = 30;

  /// [row] as its columns, JSON-safe — the same form a backup stores, so
  /// [_insertSnapshot] puts it back the way [importAll] does.
  static Map<String, Object?> _snapshotOf(Insertable<dynamic> row) => row
      .toColumns(false)
      .map((k, v) => MapEntry(k, _jsonSafe((v as Variable).value)));

  Future<void> _insertSnapshot<T extends Table, D>(
    TableInfo<T, D> table,
    Map<String, Object?> row,
  ) async {
    final columns = table.columnsByName;
    final values = <String, Expression<Object>>{};
    for (final entry in row.entries) {
      final column = columns[entry.key];
      // A column this build no longer has — skip it, as a restore does.
      if (column == null) continue;
      values[entry.key] = Variable(_fromJson(entry.value, column.type));
    }
    await into(table).insert(RawValuesInsertable<D>(values));
  }

  /// Newest first.
  Stream<List<DeletedTransactionRow>> watchRecentlyDeleted() =>
      (select(deletedTransactions)
            ..orderBy([(d) => OrderingTerm.desc(d.deletedAt)]))
          .watch();

  /// Puts a deleted transaction back exactly as it was — same id, so links
  /// to it from elsewhere still hold — and its balance with it, then its
  /// tags, split lines, links, and what had pointed at it.
  ///
  /// Throws an [ArgumentError] with a reason to show when it can't: its
  /// account or category has been deleted since. A person, trip or Auto
  /// rule that's gone is simply let go of; so is a tag or link whose other
  /// end is gone.
  Future<void> restoreDeletedTransaction(int trashId) => transaction(() async {
    final trash = await (select(
      deletedTransactions,
    )..where((d) => d.id.equals(trashId))).getSingleOrNull();
    if (trash == null) return;
    final payload = jsonDecode(trash.payload) as Map<String, dynamic>;
    final tx = Map<String, Object?>.from(payload['tx'] as Map);
    final id = tx['id'] as int;

    Future<bool> exists<T extends Table, D>(
      TableInfo<T, D> table,
      Object? rowId,
    ) async {
      if (rowId is! int) return false;
      final hit = await customSelect(
        'SELECT 1 FROM ${table.actualTableName} WHERE id = ?',
        variables: [Variable.withInt(rowId)],
      ).getSingleOrNull();
      return hit != null;
    }

    // Already back (a second tap on Undo): just tidy up.
    if (await exists(transactions, id)) {
      await (delete(
        deletedTransactions,
      )..where((d) => d.id.equals(trashId))).go();
      return;
    }
    if (!await exists(accounts, tx['account_id']) ||
        (tx['to_account_id'] != null &&
            !await exists(accounts, tx['to_account_id']))) {
      throw ArgumentError(
        tr("Its account has been deleted, so it can't be put back."),
      );
    }
    final splits = [
      for (final s in (payload['splits'] as List? ?? const []))
        Map<String, Object?>.from(s as Map),
    ];
    if ((tx['category_id'] != null &&
            !await exists(categories, tx['category_id'])) ||
        !(await Future.wait([
          for (final s in splits) exists(categories, s['category_id']),
        ])).every((ok) => ok)) {
      throw ArgumentError(
        tr("Its category has been deleted, so it can't be put back."),
      );
    }
    for (final (key, table) in <(String, TableInfo)>[
      ('person_id', persons),
      ('mode_id', modes),
      ('recurring_rule_id', recurringRules),
      ('payment_group_id', transactions),
    ]) {
      if (tx[key] != null && !await exists(table, tx[key])) tx[key] = null;
    }

    await _insertSnapshot(transactions, tx);
    final row = await (select(
      transactions,
    )..where((t) => t.id.equals(id))).getSingle();
    await _applyTxEffect(row, reverse: false);

    for (final s in splits) {
      await _insertSnapshot(transactionSplits, s);
    }
    for (final t in (payload['tags'] as List? ?? const [])) {
      final tag = Map<String, Object?>.from(t as Map);
      if (await exists(tags, tag['tag_id'])) {
        await _insertSnapshot(transactionTags, tag);
      }
    }
    for (final l in (payload['links'] as List? ?? const [])) {
      final link = Map<String, Object?>.from(l as Map);
      final other = link['transaction_a_id'] == id
          ? link['transaction_b_id']
          : link['transaction_a_id'];
      if (await exists(transactions, other)) {
        await _insertSnapshot(transactionLinks, link);
      }
    }

    List<int> idsOf(String key) => [
      for (final v in (payload[key] as List? ?? const []))
        if (v is int) v,
    ];
    // Only what's still unhooked — a reminder paid again since keeps that.
    final reminderIds = idsOf('reminders');
    if (reminderIds.isNotEmpty) {
      await (update(reminders)..where(
            (r) => r.id.isIn(reminderIds) & r.transactionId.isNull(),
          ))
          .write(RemindersCompanion(transactionId: Value(id)));
    }
    final costIds = idsOf('plannedCosts');
    if (costIds.isNotEmpty) {
      await (update(modePlannedCosts)..where(
            (c) => c.id.isIn(costIds) & c.transactionId.isNull(),
          ))
          .write(ModePlannedCostsCompanion(transactionId: Value(id)));
    }
    final pendingIds = idsOf('pending');
    if (pendingIds.isNotEmpty) {
      await (update(pendingTxns)..where(
            (t) => t.id.isIn(pendingIds) & t.createdTransactionId.isNull(),
          ))
          .write(PendingTxnsCompanion(createdTransactionId: Value(id)));
    }
    final legIds = idsOf('legs');
    if (legIds.isNotEmpty) {
      await (update(transactions)..where(
            (t) => t.id.isIn(legIds) & t.paymentGroupId.isNull(),
          ))
          .write(TransactionsCompanion(paymentGroupId: Value(id)));
    }
    final shareIds = idsOf('shares');
    if (shareIds.isNotEmpty) {
      await (update(groupExpenseShares)..where(
            (s) => s.id.isIn(shareIds) & s.transactionId.isNull(),
          ))
          .write(GroupExpenseSharesCompanion(transactionId: Value(id)));
    }

    await (delete(
      deletedTransactions,
    )..where((d) => d.id.equals(trashId))).go();
  });

  /// Removes [trashIds] from Recently deleted for good, receipt photos too.
  Future<void> deleteForever(Iterable<int> trashIds) async {
    final ids = trashIds.toList();
    if (ids.isEmpty) return;
    final rows = await (select(
      deletedTransactions,
    )..where((d) => d.id.isIn(ids))).get();
    await (delete(deletedTransactions)..where((d) => d.id.isIn(ids))).go();
    for (final r in rows) {
      final tx = (jsonDecode(r.payload) as Map)['tx'] as Map?;
      final photo = tx?['image_path'];
      if (photo is String) await _deleteReceiptFile(photo);
    }
  }

  /// Empties Recently deleted.
  Future<void> emptyRecentlyDeleted() async => deleteForever(
    await (selectOnly(
      deletedTransactions,
    )..addColumns([deletedTransactions.id]))
        .map((r) => r.read(deletedTransactions.id)!)
        .get(),
  );

  /// Lets go of what's been in Recently deleted longer than
  /// [recentlyDeletedDays]. Returns how many went.
  Future<int> purgeRecentlyDeleted({DateTime? now}) async {
    final cutoff = (now ?? DateTime.now()).subtract(
      const Duration(days: recentlyDeletedDays),
    );
    final old = await (select(
      deletedTransactions,
    )..where((d) => d.deletedAt.isSmallerThanValue(cutoff))).get();
    await deleteForever(old.map((d) => d.id));
    return old.length;
  }

  Future<void> updateTransaction({
    required int id,
    required TxType type,
    required Money amount,
    required int accountId,
    int? toAccountId,
    int? categoryId,
    int? personId,
    required DateTime date,
    String? note,
    String? payee,
    String? imagePath,
    String? foreignCurrencyCode,
    Money? foreignAmount,
    String? customIcon,
    bool? isNct,
  }) async {
    final before = await (select(
      transactions,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    await _validateTx(
      type: type,
      amount: amount,
      accountId: accountId,
      toAccountId: toAccountId,
      categoryId: categoryId,
      personId: personId,
      payee: payee,
      foreignCurrencyCode: foreignCurrencyCode,
      foreignAmount: foreignAmount,
      editedFromAccountId: before?.accountId,
    );

    return transaction(() async {
      final old = await (select(
        transactions,
      )..where((t) => t.id.equals(id))).getSingle();
      await _applyTxEffect(old, reverse: true);
      // The caller always hands over the complete intended receipt, same as
      // note/payee — a changed or removed one leaves the old file orphaned
      // unless it's cleaned up here.
      if (old.imagePath != null && old.imagePath != imagePath) {
        await _deleteReceiptFile(old.imagePath);
      }

      await (update(transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(
          type: Value(type),
          amount: Value(amount),
          accountId: Value(accountId),
          toAccountId: Value(toAccountId),
          categoryId: Value(categoryId),
          personId: Value(personId),
          date: Value(date),
          note: Value(note),
          imagePath: Value(imagePath),
          payee: Value(payee),
          updatedAt: Value(DateTime.now()),
          // Editing and saving *is* the confirmation — whatever amount is
          // typed here is now the real one, estimate or not.
          needsAmountReview: const Value(false),
          foreignCurrencyCode: Value(foreignCurrencyCode),
          foreignAmount: Value(foreignAmount),
          customIcon: Value(customIcon),
          isNct: isNct == null ? const Value.absent() : Value(isNct),
        ),
      );

      final fresh = await (select(
        transactions,
      )..where((t) => t.id.equals(id))).getSingle();
      await _applyTxEffect(fresh, reverse: false);
    });
  }

  /// Marks [id] as an NCT (non-capturable) transaction, or clears it — see
  /// [Transactions.isNct]. Moves no money, so no balance needs touching.
  Future<void> setTransactionNct(int id, bool value) =>
      (update(transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(isNct: Value(value)),
      );

  /// Renames every expense that named [from] to [to] instead. If [to] already
  /// names another payee, this merges the two — they simply share a name.
  Future<void> renamePayee({required String from, required String to}) {
    final trimmed = to.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError(tr('Payee name cannot be empty.'));
    }
    return (update(transactions)..where((t) => t.payee.equals(from))).write(
      TransactionsCompanion(payee: Value(trimmed)),
    );
  }

  /// "Connect to person" on a payee: every income/expense that named [payee]
  /// now points at [personId] and takes their name, so the payee and the
  /// person read as one everywhere. Still only a label — never touches the
  /// person's owe/due balance (see [_validateTx]).
  Future<void> connectPayeeToPerson({
    required String payee,
    required int personId,
  }) => transaction(() async {
    final person = await (select(
      persons,
    )..where((p) => p.id.equals(personId))).getSingle();
    await (update(transactions)..where(
          (t) =>
              t.payee.equals(payee) &
              t.type.isInValues(const [TxType.income, TxType.expense]),
        ))
        .write(
          TransactionsCompanion(
            personId: Value(personId),
            payee: Value(person.name),
          ),
        );
  });

  /// Undoes [connectPayeeToPerson]: the payee name stays on every row, the
  /// person link goes. Person movements (lending/borrowing) and a repayment
  /// counted as income are owned by a person entry and are left alone.
  Future<void> disconnectPersonPayee(int personId) => transaction(() async {
    final owned = {
      for (final e in await (select(
        personEntries,
      )..where((e) => e.personId.equals(personId))).get())
        if (e.transactionId != null) e.transactionId!,
    };
    await (update(transactions)..where(
          (t) =>
              t.personId.equals(personId) &
              t.type.isInValues(const [TxType.income, TxType.expense]) &
              t.id.isNotIn(owned),
        ))
        .write(const TransactionsCompanion(personId: Value(null)));
  });

  // ── Tags ──────────────────────────────────────────────────────────────────

  Stream<List<TagRow>> watchTags() => (select(
    tags,
  )..orderBy([(t) => OrderingTerm(expression: t.name)])).watch();

  Future<int> addTag({
    required String name,
    required int colorValue,
    bool addToNew = false,
  }) => into(tags).insert(
    TagsCompanion.insert(
      name: name,
      colorValue: colorValue,
      addToNew: Value(addToNew),
    ),
  );

  /// [addToNew] left out keeps what the tag had.
  Future<void> updateTag({
    required int id,
    required String name,
    required int colorValue,
    bool? addToNew,
  }) => (update(tags)..where((t) => t.id.equals(id))).write(
    TagsCompanion(
      name: Value(name),
      colorValue: Value(colorValue),
      addToNew: addToNew == null ? const Value.absent() : Value(addToNew),
    ),
  );

  /// The tags every new transaction starts with (GitHub #217): everyday
  /// tags switched to "Add to new transactions". A mode's own tags never —
  /// [ModeTags] starts a mode's transactions.
  Future<Set<int>> startingTagIds() async => {
    for (final t in await (select(
      tags,
    )..where((t) => t.addToNew.equals(true) & t.modeId.isNull())).get())
      t.id,
  };

  /// A tag is never "in use" the way an account or category is — dropping it
  /// just untags whatever carried it, nothing about those transactions
  /// changes. So, unlike categories/accounts/persons, this is a hard delete
  /// with no archive step.
  /// Removes [id] from everything it's on first — every link table points
  /// at it, and the foreign key refuses the delete while any row does.
  Future<void> deleteTag(int id) => transaction(() async {
    await (delete(transactionTags)..where((t) => t.tagId.equals(id))).go();
    await (delete(
      transactionTemplateTags,
    )..where((t) => t.tagId.equals(id))).go();
    await (delete(recurringRuleTags)..where((t) => t.tagId.equals(id))).go();
    await (delete(tagGroupTags)..where((t) => t.tagId.equals(id))).go();
    await (delete(personEntryTags)..where((t) => t.tagId.equals(id))).go();
    await (delete(modeTags)..where((t) => t.tagId.equals(id))).go();
    await (delete(tags)..where((t) => t.id.equals(id))).go();
  });

  /// Bulk move: every transaction in [transactionIds] swaps tag [fromTagId]
  /// for [toTagId] (kept just once if it already had it). Goes through
  /// [setTransactionTags], so a smart target resolves for each date and a
  /// person entry's mirror follows. Returns how many transactions moved.
  Future<int> moveTransactionsToTag({
    required Set<int> transactionIds,
    required int fromTagId,
    required int toTagId,
  }) => transaction(() async {
    if (fromTagId == toTagId) return 0;
    var moved = 0;
    for (final id in transactionIds) {
      final current = (await tagIdsForTransaction(id)).toSet();
      if (!current.remove(fromTagId)) continue;
      await setTransactionTags(id, {...current, toTagId});
      moved++;
    }
    return moved;
  });

  /// Every tag link, across every transaction — composed with [watchTags] by
  /// the provider layer to build a `transactionId -> tags` map without a
  /// query per row.
  Stream<List<TransactionTagRow>> watchAllTransactionTags() =>
      select(transactionTags).watch();

  Future<List<int>> tagIdsForTransaction(int transactionId) async {
    final rows = await (select(
      transactionTags,
    )..where((t) => t.transactionId.equals(transactionId))).get();
    return rows.map((r) => r.tagId).toList();
  }

  /// Replaces every tag on [transactionId] with exactly [tagIds] — the whole
  /// set is rewritten each save rather than diffed, since the picker always
  /// hands over the complete selection.
  ///
  /// A person entry's ledger row carries a mirror of the entry's own tags
  /// (see [PersonEntryTags]); tagging it from Transactions updates the
  /// entry too, so the two never disagree.
  ///
  /// A smart tag in [tagIds] lands as the plain tag it reads on the
  /// transaction's date (see [resolveSmartTags]).
  Future<void> setTransactionTags(int transactionId, Set<int> tagIds) {
    return transaction(() async {
      final row = await transactionById(transactionId);
      final resolved = row == null
          ? tagIds
          : await resolveSmartTags(tagIds, row.date);
      await _writeTransactionTags(transactionId, resolved);
      final entry = await (select(
        personEntries,
      )..where((e) => e.transactionId.equals(transactionId))).getSingleOrNull();
      if (entry != null) await _writePersonEntryTags(entry.id, resolved);
    });
  }

  /// [tagIds] with each smart tag (GitHub #189, see [SmartTags]) swapped for
  /// the plain tag its pattern reads on [date]. An existing tag of that name
  /// is reused whatever its case, so a hand-made "december" keeps getting
  /// used; otherwise one is made in the smart tag's colour and mode. Smart
  /// tags themselves never sit on a transaction or person entry.
  Future<Set<int>> resolveSmartTags(Set<int> tagIds, DateTime date) async {
    if (tagIds.isEmpty) return tagIds;
    final all = [...await select(tags).get()];
    final byId = {for (final t in all) t.id: t};
    final out = <int>{};
    for (final id in tagIds) {
      final tag = byId[id];
      if (tag == null || !SmartTags.isSmart(tag.name)) {
        out.add(id);
        continue;
      }
      final name = SmartTags.resolve(tag.name, date);
      final lower = name.toLowerCase();
      final existing = all
          .where((t) => t.name.toLowerCase() == lower)
          .firstOrNull;
      if (existing != null) {
        out.add(existing.id);
        continue;
      }
      final newId = await into(tags).insert(
        TagsCompanion.insert(
          name: name,
          colorValue: tag.colorValue,
          modeId: Value(tag.modeId),
        ),
      );
      all.add(
        TagRow(
          id: newId,
          name: name,
          colorValue: tag.colorValue,
          modeId: tag.modeId,
          // What a smart tag reads as is a plain tag: it starts nothing.
          addToNew: false,
        ),
      );
      out.add(newId);
    }
    return out;
  }

  /// The reverse of [resolveSmartTags], for something meant to be reused:
  /// a plain tag that a smart tag reads as on [date] becomes that smart tag
  /// again — "December" on a December transaction saved as a template goes
  /// back to "{month}", so the template keeps following the date. Only
  /// smart tags offered in [modeId] (everyday ones, or that mode's own)
  /// are considered.
  Future<Set<int>> _smartenTagIds(
    Iterable<int> tagIds,
    DateTime date, {
    int? modeId,
  }) async {
    final all = await select(tags).get();
    final byId = {for (final t in all) t.id: t};
    final smart = [
      for (final t in all)
        if (SmartTags.isSmart(t.name) &&
            (t.modeId == null || t.modeId == modeId))
          t,
    ]..sort((a, b) => a.id.compareTo(b.id));
    return {
      for (final id in tagIds)
        if (byId[id] case final tag?)
          smart
                  .where(
                    (s) =>
                        SmartTags.resolve(s.name, date).toLowerCase() ==
                        tag.name.toLowerCase(),
                  )
                  .firstOrNull
                  ?.id ??
              id
        else
          id,
    };
  }

  Future<void> _writeTransactionTags(int transactionId, Set<int> tagIds) async {
    await (delete(
      transactionTags,
    )..where((t) => t.transactionId.equals(transactionId))).go();
    for (final tagId in tagIds) {
      await into(transactionTags).insert(
        TransactionTagsCompanion.insert(
          transactionId: transactionId,
          tagId: tagId,
        ),
      );
    }
  }

  Future<void> _writePersonEntryTags(int entryId, Set<int> tagIds) async {
    await (delete(
      personEntryTags,
    )..where((t) => t.entryId.equals(entryId))).go();
    for (final tagId in tagIds) {
      await into(
        personEntryTags,
      ).insert(PersonEntryTagsCompanion.insert(entryId: entryId, tagId: tagId));
    }
  }

  /// Tags on [entryId], and on its linked ledger row when it moved money.
  /// Smart tags resolve against the entry's date.
  Future<void> _tagPersonEntry(
    int entryId,
    int? transactionId,
    Set<int> tagIds,
  ) async {
    final entry = await (select(
      personEntries,
    )..where((e) => e.id.equals(entryId))).getSingleOrNull();
    final resolved = entry == null
        ? tagIds
        : await resolveSmartTags(tagIds, entry.date);
    await _writePersonEntryTags(entryId, resolved);
    if (transactionId != null) {
      await _writeTransactionTags(transactionId, resolved);
    }
  }

  /// Every person-entry tag link — composed into an `entryId -> tags` map
  /// by the provider layer, like [watchAllTransactionTags].
  Stream<List<PersonEntryTagRow>> watchAllPersonEntryTags() =>
      select(personEntryTags).watch();

  Future<Set<int>> tagIdsForPersonEntry(int entryId) async {
    final rows = await (select(
      personEntryTags,
    )..where((t) => t.entryId.equals(entryId))).get();
    return {for (final r in rows) r.tagId};
  }

  // ── Tag groups ───────────────────────────────────────────────────────────
  //
  // A shortcut for [TagPickerSheet]: pick one group and every tag in it gets
  // selected at once, instead of hunting each one down individually every
  // time the same combination is used (GitHub #92). A group is never itself
  // written to a transaction — only the [Tags] it names are.

  Stream<List<TagGroupRow>> watchTagGroups() => (select(
    tagGroups,
  )..orderBy([(g) => OrderingTerm(expression: g.name)])).watch();

  Future<int> addTagGroup({required String name, required int colorValue}) =>
      into(
        tagGroups,
      ).insert(TagGroupsCompanion.insert(name: name, colorValue: colorValue));

  Future<void> updateTagGroup({
    required int id,
    required String name,
    required int colorValue,
  }) => (update(tagGroups)..where((g) => g.id.equals(id))).write(
    TagGroupsCompanion(name: Value(name), colorValue: Value(colorValue)),
  );

  /// Same hard-delete shape as [deleteTag]: a group is only ever a picker
  /// shortcut, so dropping it touches no transaction — just its own tag list.
  Future<void> deleteTagGroup(int id) => transaction(() async {
    await (delete(tagGroupTags)..where((t) => t.groupId.equals(id))).go();
    await (delete(tagGroups)..where((g) => g.id.equals(id))).go();
  });

  /// Every group's tag link, across every group — composed with
  /// [watchTagGroups] by the provider layer, same shape as
  /// [watchAllTransactionTags].
  Stream<List<TagGroupTagRow>> watchAllTagGroupTags() =>
      select(tagGroupTags).watch();

  Future<List<int>> tagIdsForGroup(int groupId) async {
    final rows = await (select(
      tagGroupTags,
    )..where((t) => t.groupId.equals(groupId))).get();
    return rows.map((r) => r.tagId).toList();
  }

  /// Replaces every tag in [groupId] with exactly [tagIds] — same
  /// whole-set-rewrite shape as [setTransactionTags].
  Future<void> setTagGroupTags(int groupId, Set<int> tagIds) {
    return transaction(() async {
      await (delete(
        tagGroupTags,
      )..where((t) => t.groupId.equals(groupId))).go();
      for (final tagId in tagIds) {
        await into(
          tagGroupTags,
        ).insert(TagGroupTagsCompanion.insert(groupId: groupId, tagId: tagId));
      }
    });
  }

  // ── Transaction templates ────────────────────────────────────────────────
  //
  // A saved prefill for the ➕ flow (GitHub #125), always created from an
  // existing transaction — there is no separate "build one from scratch"
  // form. Picking one (on Type it, or a PC's ➕ sheet) just prefills
  // AddTransactionScreen the same way duplicating a transaction does.

  /// Everyday templates — a mode's own (see [TransactionTemplates.modeId])
  /// only show inside it.
  Stream<List<TransactionTemplateRow>> watchTransactionTemplates() =>
      (select(transactionTemplates)
            ..where((t) => t.modeId.isNull())
            ..orderBy([
              (t) => OrderingTerm(
                expression: t.createdAt,
                mode: OrderingMode.desc,
              ),
            ]))
          .watch();

  Future<TransactionTemplateRow?> transactionTemplateById(int id) => (select(
    transactionTemplates,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<int>> tagIdsForTemplate(int templateId) async {
    final rows = await (select(
      transactionTemplateTags,
    )..where((t) => t.templateId.equals(templateId))).get();
    return rows.map((r) => r.tagId).toList();
  }

  /// Snapshots [transactionId]'s type/amount/account/category/note/payee/
  /// tags into a new template named [name]. Refuses a person movement (or a
  /// repayment counted as income) and a split expense — neither has a shape
  /// this table, or [AddTransactionScreen], can represent.
  Future<int> createTemplateFromTransaction({
    required int transactionId,
    required String name,
    // Made inside a mode, the template belongs to it.
    int? modeId,
  }) async {
    final row = await transactionById(transactionId);
    if (row == null) throw ArgumentError(tr('Transaction not found.'));

    final isPersonLinked =
        row.type.isPersonMovement ||
        (row.type.isIncomeOrExpense && await isPersonLinkedTransaction(row.id));
    if (isPersonLinked) {
      throw ArgumentError(tr("This can't be turned into a template."));
    }
    final splits = await splitsForTransaction(transactionId);
    if (splits.isNotEmpty) {
      throw ArgumentError(
        tr("A split transaction can't be turned into a template yet."),
      );
    }

    // A date tag a smart tag made goes back to being that smart tag, so the
    // template keeps following the date (GitHub #189).
    final tagIds = await _smartenTagIds(
      await tagIdsForTransaction(transactionId),
      row.date,
      modeId: modeId,
    );
    return transaction(() async {
      final id = await into(transactionTemplates).insert(
        TransactionTemplatesCompanion.insert(
          name: name,
          type: row.type,
          amount: row.amount,
          accountId: row.accountId,
          toAccountId: Value(row.toAccountId),
          categoryId: Value(row.categoryId),
          note: Value(row.note),
          payee: Value(row.payee),
          modeId: Value(modeId),
        ),
      );
      for (final tagId in tagIds) {
        await into(transactionTemplateTags).insert(
          TransactionTemplateTagsCompanion.insert(templateId: id, tagId: tagId),
        );
      }
      return id;
    });
  }

  /// Rewrites a saved template in place (GitHub #205) — name, type, amount,
  /// accounts, category, payee, note and tags — so changing one no longer
  /// means deleting it and saving a new one from a transaction. Its mode
  /// and creation date stay as they were. Refuses what [AddTransactionScreen]
  /// would refuse for a real transaction: a transfer without two different
  /// accounts, or a negative amount.
  Future<void> updateTransactionTemplate({
    required int id,
    required String name,
    required TxType type,
    required Money amount,
    required int accountId,
    int? toAccountId,
    int? categoryId,
    String? note,
    String? payee,
    Iterable<int> tagIds = const [],
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError(tr('Give the template a name.'));
    }
    if (type != TxType.expense &&
        type != TxType.income &&
        type != TxType.transfer) {
      throw ArgumentError(tr("This can't be turned into a template."));
    }
    final isTransfer = type == TxType.transfer;
    if (isTransfer ? !amount.isPositive : amount.isNegative) {
      throw ArgumentError(tr('Enter a valid amount'));
    }
    if (isTransfer && (toAccountId == null || toAccountId == accountId)) {
      throw ArgumentError(
        tr('Transfer must be between two different accounts'),
      );
    }
    String? clean(String? s, [int? max]) {
      final t = s?.trim();
      if (t == null || t.isEmpty) return null;
      return max != null && t.length > max ? t.substring(0, max) : t;
    }

    await transaction(() async {
      final updated =
          await (update(
            transactionTemplates,
          )..where((t) => t.id.equals(id))).write(
            TransactionTemplatesCompanion(
              name: Value(
                cleanName.length > 60 ? cleanName.substring(0, 60) : cleanName,
              ),
              type: Value(type),
              amount: Value(amount),
              accountId: Value(accountId),
              toAccountId: Value(isTransfer ? toAccountId : null),
              categoryId: Value(isTransfer ? null : categoryId),
              note: Value(clean(note)),
              payee: Value(isTransfer ? null : clean(payee, 80)),
            ),
          );
      if (updated == 0) throw ArgumentError(tr('Template not found'));
      await (delete(
        transactionTemplateTags,
      )..where((t) => t.templateId.equals(id))).go();
      for (final tagId in tagIds.toSet()) {
        await into(transactionTemplateTags).insert(
          TransactionTemplateTagsCompanion.insert(templateId: id, tagId: tagId),
        );
      }
    });
  }

  Future<void> deleteTransactionTemplate(int id) => transaction(() async {
    await (delete(
      transactionTemplateTags,
    )..where((t) => t.templateId.equals(id))).go();
    await (delete(transactionTemplates)..where((t) => t.id.equals(id))).go();
  });

  // ── Savings goals ────────────────────────────────────────────────────────
  //
  // A goal is a real [AccountType.goal] account — see [GoalDetails]. Archive
  // and delete reuse [archiveAccount] / [deleteAccount]; funding or drawing
  // one down is an ordinary transfer via [addTransaction], not a method here.

  Stream<List<GoalDetailRow>> watchGoalDetails() => select(goalDetails).watch();

  Stream<GoalDetailRow?> watchGoalDetail(int accountId) => (select(
    goalDetails,
  )..where((g) => g.accountId.equals(accountId))).watchSingleOrNull();

  /// Creates the goal account and its target/deadline row together, always
  /// starting at zero. The "turn an existing account into a goal" flow funds
  /// it afterward with a real [addTransaction] transfer — this never
  /// fabricates a starting balance.
  Future<int> addGoal({
    required String name,
    required Money targetAmount,
    DateTime? targetDate,
    required int colorValue,
    required String iconKey,
    int? categoryId,
    String? notes,
    double? interestRatePct,
    GoalCompounding? compounding,
    DateTime? lockUntil,
    double? earlyPenaltyPct,
  }) {
    if (!targetAmount.isPositive) {
      throw ArgumentError(tr('Target amount must be greater than zero.'));
    }
    _validateGoalInterest(interestRatePct, earlyPenaltyPct);
    return transaction(() async {
      final accountId = await into(accounts).insert(
        AccountsCompanion.insert(
          name: name,
          type: AccountType.goal,
          colorValue: colorValue,
          iconKey: iconKey,
          openingBalance: const Money.zero(),
          currentBalance: const Money.zero(),
        ),
      );
      await into(goalDetails).insert(
        GoalDetailsCompanion.insert(
          accountId: Value(accountId),
          targetAmount: targetAmount,
          targetDate: Value(targetDate),
          categoryId: Value(categoryId),
          notes: Value(notes),
          interestRatePct: Value(interestRatePct),
          compounding: Value(interestRatePct == null ? null : compounding),
          lockUntil: Value(lockUntil),
          earlyPenaltyPct: Value(lockUntil == null ? null : earlyPenaltyPct),
        ),
      );
      return accountId;
    });
  }

  void _validateGoalInterest(double? ratePct, double? penaltyPct) {
    if (ratePct != null && (ratePct <= 0 || ratePct > 100)) {
      throw ArgumentError(tr('Enter a rate between 0 and 100%.'));
    }
    if (penaltyPct != null &&
        (penaltyPct < 0 || (ratePct != null && penaltyPct > ratePct))) {
      throw ArgumentError(
        tr("The early withdrawal penalty can't be more than the rate."),
      );
    }
  }

  /// Interest a goal has been credited — a deposit's quarterly payout, a
  /// scheme's yearly interest. Posts real income into the goal, so its
  /// balance and income totals move together, the same as interest landing
  /// in a bank account. The goal page only *estimates* interest; this is
  /// the one way it becomes money.
  Future<int> addGoalInterest({
    required int goalAccountId,
    required Money amount,
    required DateTime date,
    int? categoryId,
    String? note,
  }) async {
    if (!amount.isPositive) {
      throw ArgumentError(tr('Enter an amount greater than zero.'));
    }
    final account = await (select(
      accounts,
    )..where((a) => a.id.equals(goalAccountId))).getSingleOrNull();
    if (account?.type != AccountType.goal) {
      throw ArgumentError(tr('Interest can only be recorded on a goal.'));
    }
    return addTransaction(
      type: TxType.income,
      amount: amount,
      accountId: goalAccountId,
      categoryId: categoryId,
      date: date,
      note: note ?? tr('Interest'),
      goalInterest: true,
    );
  }

  /// Never touches the account's balance — only a transfer does that.
  Future<void> updateGoal({
    required int accountId,
    required String name,
    required Money targetAmount,
    DateTime? targetDate,
    required int colorValue,
    required String iconKey,
    int? categoryId,
    String? notes,
    double? interestRatePct,
    GoalCompounding? compounding,
    DateTime? lockUntil,
    double? earlyPenaltyPct,
  }) {
    if (!targetAmount.isPositive) {
      throw ArgumentError(tr('Target amount must be greater than zero.'));
    }
    _validateGoalInterest(interestRatePct, earlyPenaltyPct);
    return transaction(() async {
      await (update(accounts)..where((a) => a.id.equals(accountId))).write(
        AccountsCompanion(
          name: Value(name),
          colorValue: Value(colorValue),
          iconKey: Value(iconKey),
        ),
      );
      await (update(
        goalDetails,
      )..where((g) => g.accountId.equals(accountId))).write(
        GoalDetailsCompanion(
          targetAmount: Value(targetAmount),
          targetDate: Value(targetDate),
          categoryId: Value(categoryId),
          notes: Value(notes),
          interestRatePct: Value(interestRatePct),
          compounding: Value(interestRatePct == null ? null : compounding),
          lockUntil: Value(lockUntil),
          earlyPenaltyPct: Value(lockUntil == null ? null : earlyPenaltyPct),
        ),
      );
    });
  }

  /// "Show in Money in / out" (GitHub #173) — never touches a balance; it
  /// only decides whether money in / out may post against the goal.
  Future<void> setGoalShowInMoneyInOut(int accountId, bool show) =>
      (update(goalDetails)..where((g) => g.accountId.equals(accountId))).write(
        GoalDetailsCompanion(showInMoneyInOut: Value(show)),
      );

  Future<bool> _goalShowsInMoneyInOut(int accountId) async =>
      (await (select(
            goalDetails,
          )..where((g) => g.accountId.equals(accountId))).getSingleOrNull())
          ?.showInMoneyInOut ??
      false;

  // ── Loans ─────────────────────────────────────────────────────────────────

  Stream<List<LoanDetailRow>> watchLoanDetails() => select(loanDetails).watch();

  Future<LoanDetailRow?> getLoanDetail(int accountId) => (select(
    loanDetails,
  )..where((l) => l.accountId.equals(accountId))).getSingleOrNull();

  /// [emiAmount] when left blank (`null`) is auto-computed from
  /// [interestRatePct]/[tenureMonths] when both are given — never the other
  /// way around, so a manually-entered EMI is never silently recalculated.
  static Money? _resolvedEmi({
    required Money principal,
    required Money? emiAmount,
    required double? interestRatePct,
    required int? tenureMonths,
  }) {
    if (emiAmount != null) return emiAmount;
    if (interestRatePct == null || tenureMonths == null || tenureMonths <= 0) {
      return null;
    }
    return LoanAmortization.calculateEmi(
      principal: principal,
      annualRatePct: interestRatePct,
      tenureMonths: tenureMonths,
    );
  }

  Future<int> addLoan({
    required String name,
    required Money principal,
    required int colorValue,
    required String iconKey,
    int? categoryId,
    Money? emiAmount,
    double? interestRatePct,
    int? tenureMonths,
    DateTime? startDate,
    int? autoPayFromAccountId,
    DateTime? autoPayStartsOn,
  }) {
    if (!principal.isPositive) {
      throw ArgumentError(tr('Principal must be greater than zero.'));
    }
    final negative = Money.fromPaise(-principal.paise);
    final resolvedEmi = _resolvedEmi(
      principal: principal,
      emiAmount: emiAmount,
      interestRatePct: interestRatePct,
      tenureMonths: tenureMonths,
    );
    if (autoPayFromAccountId != null && resolvedEmi == null) {
      throw ArgumentError(tr('Enter the monthly EMI to set up auto-pay.'));
    }
    return transaction(() async {
      final accountId = await into(accounts).insert(
        AccountsCompanion.insert(
          name: name,
          type: AccountType.loan,
          colorValue: colorValue,
          iconKey: iconKey,
          openingBalance: negative,
          currentBalance: negative,
        ),
      );
      await into(loanDetails).insert(
        LoanDetailsCompanion.insert(
          accountId: Value(accountId),
          categoryId: Value(categoryId),
          emiAmount: Value(resolvedEmi),
          interestRatePct: Value(interestRatePct),
          tenureMonths: Value(tenureMonths),
          startDate: Value(startDate),
        ),
      );
      // "Auto-pay EMI" from the loan editor — an ordinary transfer Auto rule,
      // created in the same transaction so a loan never ends up half set up.
      if (autoPayFromAccountId != null) {
        await addRecurringRule(
          name: '$name EMI',
          kind: CategoryKind.expense,
          amount: resolvedEmi!,
          accountId: autoPayFromAccountId,
          toAccountId: accountId,
          frequency: RecurringFrequency.monthly,
          startsOn: autoPayStartsOn ?? DateTime.now(),
        );
      }
      return accountId;
    });
  }

  Future<void> updateLoan({
    required int accountId,
    required String name,
    required int colorValue,
    required String iconKey,
    int? categoryId,
    Money? emiAmount,
    double? interestRatePct,
    int? tenureMonths,
    DateTime? startDate,
  }) {
    return transaction(() async {
      await (update(accounts)..where((a) => a.id.equals(accountId))).write(
        AccountsCompanion(
          name: Value(name),
          colorValue: Value(colorValue),
          iconKey: Value(iconKey),
        ),
      );
      final loan = await (select(
        accounts,
      )..where((a) => a.id.equals(accountId))).getSingle();
      final principal = Money.fromPaise(-loan.openingBalance.paise);
      await (update(
        loanDetails,
      )..where((l) => l.accountId.equals(accountId))).write(
        LoanDetailsCompanion(
          categoryId: Value(categoryId),
          emiAmount: Value(
            _resolvedEmi(
              principal: principal,
              emiAmount: emiAmount,
              interestRatePct: interestRatePct,
              tenureMonths: tenureMonths,
            ),
          ),
          interestRatePct: Value(interestRatePct),
          tenureMonths: Value(tenureMonths),
          startDate: Value(startDate),
        ),
      );
    });
  }

  /// Posts an EMI (or advance) payment that can split between real interest
  /// and principal — an Indian home-loan borrower's EMI is mostly interest
  /// early on, and only the principal portion should ever reduce what
  /// [_loanProgressOf] reports as outstanding. [interestAmount] (when
  /// positive) posts as an ordinary [TxType.expense] — it never touches the
  /// loan account — while the remainder ([amount] minus it) posts as the
  /// same [TxType.transfer] into the loan account that a plain payment has
  /// always been. `interestAmount == null` (or zero) reproduces that old
  /// plain-transfer behaviour exactly. Both legs, when both exist, are
  /// linked by `paymentGroupId` the same way [addExpenseWithChange] links
  /// its legs. Returns the interest leg's id first (if any), then the
  /// transfer leg's id (if any) — see GitHub issue from a home-loan user who
  /// needs interest tracked apart from principal.
  Future<List<int>> addLoanPayment({
    required int sourceAccountId,
    required int loanAccountId,
    required Money amount,
    Money? interestAmount,
    int? interestCategoryId,
    int? transferCategoryId,
    required DateTime date,
    String? note,
  }) async {
    if (!amount.isPositive) {
      throw ArgumentError(tr('Enter an amount greater than zero.'));
    }
    final interest = (interestAmount != null && interestAmount.isPositive)
        ? interestAmount
        : null;
    if (interest != null && interest.paise > amount.paise) {
      throw ArgumentError(
        tr('Interest cannot be more than the total payment.'),
      );
    }
    if (interest != null && interestCategoryId == null) {
      throw ArgumentError(tr('Pick a category for the interest portion.'));
    }
    final principal = interest == null
        ? amount
        : Money.fromPaise(amount.paise - interest.paise);

    if (principal.isPositive) {
      await _validateTx(
        type: TxType.transfer,
        amount: principal,
        accountId: sourceAccountId,
        toAccountId: loanAccountId,
        categoryId: transferCategoryId,
      );
    }
    if (interest != null) {
      await _validateTx(
        type: TxType.expense,
        amount: interest,
        accountId: sourceAccountId,
        categoryId: interestCategoryId,
      );
    }

    return transaction(
      () => _postLoanPaymentLegs(
        sourceAccountId: sourceAccountId,
        loanAccountId: loanAccountId,
        principal: principal,
        interest: interest,
        interestCategoryId: interestCategoryId,
        transferCategoryId: transferCategoryId,
        date: date,
        note: note,
      ),
    );
  }

  /// Inserts a loan payment's one or two linked legs — an optional
  /// [interest] expense plus the [principal] transfer into [loanAccountId]
  /// — links them by `paymentGroupId` when both exist, tags every leg with
  /// [tagIds], and applies their balance effects. Must run inside
  /// [transaction]. The shared insert step behind both [addLoanPayment]
  /// (interest typed by hand) and [_postRecurringOccurrence] (interest
  /// computed from the loan's own [LoanDetails.interestRatePct]) — they
  /// differ only in how they arrive at [interest], never in how it's
  /// posted. Returns the interest leg's id first (if any), then the
  /// transfer leg's id (if any).
  Future<List<int>> _postLoanPaymentLegs({
    required int sourceAccountId,
    required int loanAccountId,
    required Money principal,
    Money? interest,
    int? interestCategoryId,
    int? transferCategoryId,
    required DateTime date,
    String? note,
    String? payee,
    int? recurringRuleId,
    Set<int> tagIds = const {},
  }) async {
    final ids = <int>[];
    if (interest != null && interest.isPositive) {
      ids.add(
        await into(transactions).insert(
          TransactionsCompanion.insert(
            type: TxType.expense,
            amount: interest,
            accountId: sourceAccountId,
            categoryId: Value(interestCategoryId),
            date: date,
            note: Value(note),
            payee: Value(payee),
            recurringRuleId: Value(recurringRuleId),
          ),
        ),
      );
    }
    if (principal.isPositive) {
      ids.add(
        await into(transactions).insert(
          TransactionsCompanion.insert(
            type: TxType.transfer,
            amount: principal,
            accountId: sourceAccountId,
            toAccountId: Value(loanAccountId),
            categoryId: Value(transferCategoryId),
            date: date,
            note: Value(note),
            recurringRuleId: Value(recurringRuleId),
          ),
        ),
      );
    }

    if (ids.length > 1) {
      await (update(transactions)..where((t) => t.id.isIn(ids))).write(
        TransactionsCompanion(paymentGroupId: Value(ids.first)),
      );
    }

    if (tagIds.isNotEmpty) {
      for (final id in ids) {
        await setTransactionTags(id, tagIds);
      }
    }

    for (final id in ids) {
      final row = await (select(
        transactions,
      )..where((t) => t.id.equals(id))).getSingle();
      await _applyTxEffect(row, reverse: false);
    }
    return ids;
  }

  /// The category an auto-posted EMI's interest expense lands under: the
  /// loan's own, else the rule's, else the built-in "EMI" expense category
  /// (recreated if the user deleted it). A loan's category is optional, and
  /// this path skips [_validateTx], so without the fallback the interest
  /// leg would post as an uncategorised expense.
  Future<int> _emiInterestCategoryId(
    LoanDetailRow loan,
    RecurringRuleRow rule,
  ) async {
    final chosen = loan.categoryId ?? rule.categoryId;
    if (chosen != null) return chosen;
    final existing =
        await (select(categories)
              ..where(
                (c) =>
                    c.kind.equalsValue(CategoryKind.expense) &
                    c.iconKey.equals('emi') &
                    c.isArchived.equals(false),
              )
              ..orderBy([(c) => OrderingTerm.asc(c.id)])
              ..limit(1))
            .getSingleOrNull();
    if (existing != null) return existing.id;
    return into(categories).insert(
      CategoriesCompanion.insert(
        name: 'EMI',
        kind: CategoryKind.expense,
        colorValue: 0xFF78716C,
        iconKey: 'emi',
      ),
    );
  }

  // ── Credit card statements (GitHub #91) ─────────────────────────────────

  Future<CreditCardDetailRow?> getCreditCardDetails(int accountId) => (select(
    creditCardDetails,
  )..where((c) => c.accountId.equals(accountId))).getSingleOrNull();

  Stream<CreditCardDetailRow?> watchCreditCardDetails(int accountId) => (select(
    creditCardDetails,
  )..where((c) => c.accountId.equals(accountId))).watchSingleOrNull();

  /// Every credit card currently tracking a statement cycle — what
  /// [NotificationService.syncCreditCardReminders] schedules a due-date
  /// notification for on every app open/resume.
  Future<List<CreditCardDetailRow>> allCreditCardDetails() =>
      select(creditCardDetails).get();

  /// Turns statement/due-date tracking on (or updates it) for a credit card
  /// account. [accountId] must already be a [CardKind.credit] account —
  /// this never creates the account itself, unlike [addLoan].
  Future<void> upsertCreditCardDetails({
    required int accountId,
    required int statementDay,
    required int dueDay,
    int notifyDaysBefore = 3,
  }) async {
    if (statementDay < 1 || statementDay > 31 || dueDay < 1 || dueDay > 31) {
      throw ArgumentError(tr('Pick a day between 1 and 31.'));
    }
    final account = await (select(
      accounts,
    )..where((a) => a.id.equals(accountId))).getSingleOrNull();
    if (account == null ||
        account.type != AccountType.card ||
        account.cardKind != CardKind.credit) {
      throw ArgumentError(
        tr('Only a credit card can track a statement cycle.'),
      );
    }
    await into(creditCardDetails).insertOnConflictUpdate(
      CreditCardDetailsCompanion.insert(
        accountId: Value(accountId),
        statementDay: statementDay,
        dueDay: dueDay,
        notifyDaysBefore: Value(notifyDaysBefore),
      ),
    );
    // A bill that pays itself (#183) moves with the due day.
    await (update(recurringRules)..where(
          (r) =>
              r.payCardStatement.equals(true) & r.toAccountId.equals(accountId),
        ))
        .write(
          RecurringRulesCompanion(
            dayOfMonth: Value(dueDay),
            nextDueDate: Value(
              creditCardNextDueDate(
                today: DateTime.now(),
                statementDay: statementDay,
                dueDay: dueDay,
              ),
            ),
            notifyDaysBefore: Value(notifyDaysBefore),
          ),
        );
  }

  /// Turns tracking back off — the card itself is untouched, only the
  /// cycle it was reporting against.
  Future<void> deleteCreditCardDetails(int accountId) => transaction(() async {
    // Paying "the statement" means nothing without one.
    await setCardAutoPay(cardId: accountId, fromAccountId: null);
    await (delete(
      creditCardDetails,
    )..where((c) => c.accountId.equals(accountId))).go();
  });

  /// The rule that pays [cardId]'s statement by itself (GitHub #183), if
  /// it has one — see [setCardAutoPay].
  Stream<RecurringRuleRow?> watchCardAutoPayRule(int cardId) =>
      (select(recurringRules)
            ..where(
              (r) =>
                  r.payCardStatement.equals(true) &
                  r.toAccountId.equals(cardId),
            )
            ..limit(1))
          .watchSingleOrNull();

  /// Pays [cardId]'s statement automatically from [fromAccountId] on each
  /// due date (GitHub #183) — whatever's left of it then, nothing if it's
  /// been paid — or stops, when [fromAccountId] is null.
  ///
  /// It's an Auto rule, a monthly transfer on the card's due day with
  /// [RecurringRules.payCardStatement] set, so it warns before it pays and
  /// can be skipped, paid early or paused like any other. The card must
  /// track its statement cycle.
  Future<void> setCardAutoPay({required int cardId, int? fromAccountId}) =>
      transaction(() async {
        final existing =
            await (select(recurringRules)..where(
                  (r) =>
                      r.payCardStatement.equals(true) &
                      r.toAccountId.equals(cardId),
                ))
                .get();
        if (fromAccountId == null) {
          for (final r in existing) {
            await deleteRecurringRule(r.id);
          }
          return;
        }
        final detail = await (select(
          creditCardDetails,
        )..where((c) => c.accountId.equals(cardId))).getSingleOrNull();
        if (detail == null) {
          throw ArgumentError(
            tr(
              "Turn on the card's statement tracking first — that's when the "
              'bill is due.',
            ),
          );
        }
        await _validateTransferTarget(
          accountId: fromAccountId,
          toAccountId: cardId,
          categoryId: null,
        );
        if (existing.isNotEmpty) {
          await (update(
            recurringRules,
          )..where((r) => r.id.equals(existing.first.id))).write(
            RecurringRulesCompanion(
              accountId: Value(fromAccountId),
              isActive: const Value(true),
            ),
          );
          for (final r in existing.skip(1)) {
            await deleteRecurringRule(r.id);
          }
          return;
        }
        final card = await (select(
          accounts,
        )..where((a) => a.id.equals(cardId))).getSingle();
        final name = '${card.name} bill';
        await into(recurringRules).insert(
          RecurringRulesCompanion.insert(
            name: name.length > 60 ? name.substring(0, 60) : name,
            kind: CategoryKind.expense,
            amount: await _cardLeftToPay(cardId, DateTime.now()),
            accountId: fromAccountId,
            toAccountId: Value(cardId),
            frequency: RecurringFrequency.monthly,
            dayOfMonth: Value(detail.dueDay),
            nextDueDate: creditCardNextDueDate(
              today: DateTime.now(),
              statementDay: detail.statementDay,
              dueDay: detail.dueDay,
            ),
            notifyDaysBefore: Value(detail.notifyDaysBefore),
            payCardStatement: const Value(true),
          ),
        );
      });

  /// What's left of [cardId]'s statement as of [date] — its whole balance
  /// owed, if it doesn't track a statement cycle.
  Future<Money> _cardLeftToPay(int cardId, DateTime date) async {
    final card = await (select(
      accounts,
    )..where((a) => a.id.equals(cardId))).getSingle();
    final detail = await (select(
      creditCardDetails,
    )..where((c) => c.accountId.equals(cardId))).getSingleOrNull();
    if (detail == null) {
      return card.currentBalance.isNegative
          ? -card.currentBalance
          : const Money.zero();
    }
    final txs =
        await (select(transactions)..where(
              (t) => t.accountId.equals(cardId) | t.toAccountId.equals(cardId),
            ))
            .get();
    return cardStatementOf(
      card: card,
      txs: txs,
      today: date,
      statementDay: detail.statementDay,
      dueDay: detail.dueDay,
    ).leftToPay;
  }

  /// The last real day of [year]/[month] if [day] overshoots it (e.g. the
  /// 31st in a 30-day month) — the same snapping [nextOccurrence] applies
  /// to a monthly [RecurringRules] rule.
  static DateTime _snappedDayInMonth(int year, int month, int day) {
    var y = year;
    var m = month;
    while (m > 12) {
      m -= 12;
      y++;
    }
    while (m < 1) {
      m += 12;
      y--;
    }
    final lastDay = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, day > lastDay ? lastDay : day);
  }

  /// The current open statement period as of [today] — from the day after
  /// the last close through the upcoming (or just-passed-today) close.
  static ({DateTime start, DateTime end}) creditCardStatementPeriod({
    required DateTime today,
    required int statementDay,
  }) {
    final day = DateTime(today.year, today.month, today.day);
    var end = _snappedDayInMonth(day.year, day.month, statementDay);
    if (end.isBefore(day)) {
      end = _snappedDayInMonth(day.year, day.month + 1, statementDay);
    }
    final start = _snappedDayInMonth(
      end.year,
      end.month - 1,
      statementDay,
    ).add(const Duration(days: 1));
    return (start: start, end: end);
  }

  /// The next date payment is due, as of [today]. Whether the due date
  /// lands in the same month as a statement close or the month after is
  /// derived by comparing the two days-of-month, not stored: if [dueDay]
  /// comes after [statementDay] within a month, the bill is due that same
  /// month; otherwise it rolls into the next one (e.g. close on the 28th,
  /// due on the 20th means the 20th *after* that close, not before it).
  static DateTime creditCardNextDueDate({
    required DateTime today,
    required int statementDay,
    required int dueDay,
  }) {
    final day = DateTime(today.year, today.month, today.day);
    // Two cycles back is always enough headroom to find the first due date
    // on or after `day`, whatever statementDay/dueDay turn out to be.
    var closeYear = day.year;
    var closeMonth = day.month - 2;
    while (true) {
      final close = _snappedDayInMonth(closeYear, closeMonth, statementDay);
      final dueMonthOffset = dueDay > statementDay ? 0 : 1;
      final due = _snappedDayInMonth(
        close.year,
        close.month + dueMonthOffset,
        dueDay,
      );
      if (!due.isBefore(day)) return due;
      closeMonth++;
    }
  }

  /// One-time correction for a goal whose "saved so far" figure is wrong,
  /// not a general balance editor — [updateGoal] above still holds for
  /// everything else ("only a transfer" touches a goal's balance).
  ///
  /// The v20→v21 migration (`_createGoalAccountFromLegacy`) seeded a
  /// migrated goal's `openingBalance` from its old linked account's whole
  /// balance, with no transaction to explain how it got there — for anyone
  /// who hadn't actually saved that much, the goal opened "already funded"
  /// with no way to fix it in-app (see GitHub #44). This lets the user set
  /// the correct starting figure directly, then rebuilds `currentBalance`
  /// from it the same way any other ledger change does.
  Future<void> correctGoalOpeningBalance({
    required int accountId,
    required Money openingBalance,
  }) {
    if (openingBalance.isNegative) {
      throw ArgumentError(tr('Starting amount cannot be negative.'));
    }
    return transaction(() async {
      final account = await (select(
        accounts,
      )..where((a) => a.id.equals(accountId))).getSingleOrNull();
      if (account == null || account.type != AccountType.goal) {
        throw ArgumentError(tr('This account is not a goal.'));
      }
      await (update(accounts)..where((a) => a.id.equals(accountId))).write(
        AccountsCompanion(openingBalance: Value(openingBalance)),
      );
      await recalculateBalances();
    });
  }

  // ── Shopping lists ───────────────────────────────────────────────────────

  Stream<List<ShoppingListRow>> watchShoppingLists() => (select(
    shoppingLists,
  )..orderBy([(l) => OrderingTerm(expression: l.createdAt)])).watch();

  Future<int> addShoppingList({
    required String name,
    required int colorValue,
  }) => into(
    shoppingLists,
  ).insert(ShoppingListsCompanion.insert(name: name, colorValue: colorValue));

  Future<void> updateShoppingList({
    required int id,
    required String name,
    required int colorValue,
  }) => (update(shoppingLists)..where((l) => l.id.equals(id))).write(
    ShoppingListsCompanion(name: Value(name), colorValue: Value(colorValue)),
  );

  /// Deletes the list and everything on it. A shopping list has no ledger
  /// meaning to preserve the way a category or account does, so unlike
  /// those, this is a hard delete straight through.
  Future<void> deleteShoppingList(int id) => transaction(() async {
    await (delete(shoppingItems)..where((i) => i.listId.equals(id))).go();
    await (delete(shoppingLists)..where((l) => l.id.equals(id))).go();
  });

  // ── Shopping list items ──────────────────────────────────────────────────

  Stream<List<ShoppingItemRow>> watchShoppingItems(int listId) =>
      (select(shoppingItems)
            ..where((i) => i.listId.equals(listId))
            ..orderBy([
              (i) => OrderingTerm(expression: i.isChecked),
              (i) => OrderingTerm(
                expression: i.createdAt,
                mode: OrderingMode.desc,
              ),
            ]))
          .watch();

  /// Every item across every list, for the lists overview's item counts —
  /// grouping happens client-side rather than with N separate queries.
  Stream<List<ShoppingItemRow>> watchAllShoppingItems() =>
      select(shoppingItems).watch();

  Future<int> addShoppingItem({
    required int listId,
    required String name,
    Money? estimatedAmount,
  }) => into(shoppingItems).insert(
    ShoppingItemsCompanion.insert(
      listId: Value(listId),
      name: name,
      estimatedAmount: Value(estimatedAmount),
    ),
  );

  Future<void> updateShoppingItem({
    required int id,
    required String name,
    Money? estimatedAmount,
  }) => (update(shoppingItems)..where((i) => i.id.equals(id))).write(
    ShoppingItemsCompanion(
      name: Value(name),
      estimatedAmount: Value(estimatedAmount),
    ),
  );

  Future<void> setShoppingItemChecked(int id, bool checked) =>
      (update(shoppingItems)..where((i) => i.id.equals(id))).write(
        ShoppingItemsCompanion(isChecked: Value(checked)),
      );

  Future<void> deleteShoppingItem(int id) =>
      (delete(shoppingItems)..where((i) => i.id.equals(id))).go();

  /// Clears every checked-off item on one list — the usual "done, empty the
  /// list" action once a shopping trip is over.
  Future<void> clearCheckedShoppingItems(int listId) => (delete(
    shoppingItems,
  )..where((i) => i.listId.equals(listId) & i.isChecked.equals(true))).go();

  // ── Persons ───────────────────────────────────────────────────────────────

  /// `theyOwe` = you handed money over (account goes **down**, they owe you more).
  /// `iOwe`    = you received money (account goes **up**, you owe them more).
  ///
  /// When [accountId] is given the money really moved, so a real ledger row is
  /// created (`personOut` / `personIn`). That row moves the balance and shows up
  /// in Transactions and in the account's history — money is never seen to
  /// vanish. It still never counts as income or expense: lending is not
  /// spending, and being repaid is not earning.
  ///
  /// [categoryId] is the one deliberate exception — "Mark as repaid" (see
  /// [Settings.countRepaymentsAsIncome]). Only valid on an `iOwe` entry that
  /// moves real money: the linked row posts as ordinary [TxType.income] under
  /// that category instead of [TxType.personIn], so the repayment counts in
  /// every income total the normal way. Every other entry keeps `categoryId`
  /// null, exactly as before.
  ///
  /// With no [accountId] the entry only records who owes whom, and no balance
  /// changes.
  Future<int> addPersonEntry({
    required int personId,
    required PersonDirection direction,
    required Money amount,
    required DateTime date,
    DateTime? dueDate,
    int? accountId,
    String? note,
    int? categoryId,
    Set<int> tagIds = const {},
    int? modeId,
  }) {
    if (!amount.isPositive) {
      throw ArgumentError(tr('Amount must be positive.'));
    }
    if (categoryId != null) {
      if (direction != PersonDirection.iOwe) {
        throw ArgumentError(tr('Only a repayment can be counted as money in.'));
      }
      if (accountId == null) {
        throw ArgumentError(
          tr('A repayment counted as money in must move money.'),
        );
      }
    }
    return transaction(() async {
      int? txId;
      if (accountId != null) {
        final person = await (select(
          persons,
        )..where((p) => p.id.equals(personId))).getSingleOrNull();
        final asRepaymentIncome =
            categoryId != null && direction == PersonDirection.iOwe;
        txId = await addTransaction(
          // theyOwe -> you gave money away. iOwe -> money came to you, either
          // as a fresh loan or (marked) a repayment counted as income.
          type: asRepaymentIncome
              ? TxType.income
              : direction == PersonDirection.theyOwe
              ? TxType.personOut
              : TxType.personIn,
          amount: amount,
          accountId: accountId,
          categoryId: asRepaymentIncome ? categoryId : null,
          personId: personId,
          date: date,
          modeId: modeId,
          note:
              note ??
              (direction == PersonDirection.theyOwe
                  ? 'Gave to ${person?.name ?? 'person'}'
                  : 'Received from ${person?.name ?? 'person'}'),
        );
      }

      final entryId = await into(personEntries).insert(
        PersonEntriesCompanion.insert(
          personId: personId,
          direction: direction,
          amount: amount,
          date: date,
          dueDate: Value(dueDate),
          accountId: Value(accountId),
          transactionId: Value(txId),
          note: Value(note),
          categoryId: Value(categoryId),
          modeId: Value(modeId),
        ),
      );
      await _tagPersonEntry(entryId, txId, tagIds);
      await _syncSettledPerson(personId);
      return entryId;
    });
  }

  /// One payment shared with one person (GitHub #218): [total] left
  /// [accountId] and [theirShare] of it was theirs. My part posts as an
  /// ordinary expense under [categoryId]; theirs as a "they owe me" entry
  /// paid from the same account, through [addPersonEntry]. So the account
  /// drops by [total], spending counts only my part, and they owe
  /// [theirShare] — the same split [addGroupExpense] makes for a trip, with
  /// no group needed. Their share must leave me a part of my own; all of it
  /// theirs is plain lending.
  Future<({int expenseId, int personEntryId})> addExpenseSplitWithPerson({
    required Money total,
    required Money theirShare,
    required int personId,
    required int accountId,
    required int categoryId,
    required DateTime date,
    String? note,
    String? payee,
    int? payeePersonId,
    String? imagePath,
    String? customIcon,
  }) {
    if (!theirShare.isPositive || theirShare.paise >= total.paise) {
      throw ArgumentError(
        tr('Their share must be more than zero and less than the total.'),
      );
    }
    return transaction(() async {
      final expenseId = await addTransaction(
        type: TxType.expense,
        amount: total - theirShare,
        accountId: accountId,
        categoryId: categoryId,
        date: date,
        note: note,
        payee: payee,
        personId: payee == null ? null : payeePersonId,
        imagePath: imagePath,
        customIcon: customIcon,
      );
      final label = note ?? payee;
      final personEntryId = await addPersonEntry(
        personId: personId,
        direction: PersonDirection.theyOwe,
        amount: theirShare,
        date: date,
        accountId: accountId,
        note: label == null
            ? tr('Their share of a split payment')
            : tr('Their share of {0}', [label]),
      );
      return (expenseId: expenseId, personEntryId: personEntryId);
    });
  }

  Future<void> deletePersonEntry(int id) {
    return transaction(() async {
      final row = await (select(
        personEntries,
      )..where((e) => e.id.equals(id))).getSingle();
      // Drop the entry first: it references the transaction we are about to
      // delete, and the foreign key would reject the delete. Its tag links
      // point at it in turn, so they go before it.
      await (delete(personEntryTags)..where((t) => t.entryId.equals(id))).go();
      await (delete(personEntries)..where((e) => e.id.equals(id))).go();
      // Deleting the ledger row reverses the money.
      if (row.transactionId != null) {
        await deleteTransaction(row.transactionId!, keep: false);
      }
      await _syncSettledPerson(row.personId);
    });
  }

  /// Edits an existing entry in place, keeping its id and history position.
  ///
  /// Whatever ledger row it was linked to is always rebuilt from scratch
  /// rather than patched — the direction, account and repayment flag can all
  /// change between calls, which can also change the linked row's *type*
  /// (`personOut` ↔ `personIn` ↔ `income`), so patching in place would need
  /// to duplicate every rule [addPersonEntry] already encodes. Same
  /// validation as [addPersonEntry].
  Future<void> updatePersonEntry({
    required int id,
    required PersonDirection direction,
    required Money amount,
    required DateTime date,
    DateTime? dueDate,
    int? accountId,
    String? note,
    int? categoryId,
    Set<int>? tagIds,
  }) {
    if (!amount.isPositive) {
      throw ArgumentError(tr('Amount must be positive.'));
    }
    if (categoryId != null) {
      if (direction != PersonDirection.iOwe) {
        throw ArgumentError(tr('Only a repayment can be counted as money in.'));
      }
      if (accountId == null) {
        throw ArgumentError(
          tr('A repayment counted as money in must move money.'),
        );
      }
    }
    return transaction(() async {
      final existing = await (select(
        personEntries,
      )..where((e) => e.id.equals(id))).getSingle();
      // Null keeps what the entry already has. Read before the old ledger
      // row (and its tag mirror) is deleted below.
      final tags = tagIds ?? await tagIdsForPersonEntry(id);

      // Detach before deleting: deleteTransaction refuses to delete a
      // transaction a person entry still points to (see deleteTransaction).
      // The rebuilt row stays in whatever mode the old one was in.
      int? keptModeId = existing.modeId;
      if (existing.transactionId != null) {
        final oldTxId = existing.transactionId!;
        keptModeId =
            (await (select(
              transactions,
            )..where((t) => t.id.equals(oldTxId))).getSingleOrNull())?.modeId ??
            keptModeId;
        await (update(personEntries)..where((e) => e.id.equals(id))).write(
          const PersonEntriesCompanion(transactionId: Value(null)),
        );
        await deleteTransaction(oldTxId, keep: false);
      }

      int? txId;
      if (accountId != null) {
        final person = await (select(
          persons,
        )..where((p) => p.id.equals(existing.personId))).getSingleOrNull();
        final asRepaymentIncome =
            categoryId != null && direction == PersonDirection.iOwe;
        txId = await addTransaction(
          type: asRepaymentIncome
              ? TxType.income
              : direction == PersonDirection.theyOwe
              ? TxType.personOut
              : TxType.personIn,
          amount: amount,
          accountId: accountId,
          categoryId: asRepaymentIncome ? categoryId : null,
          personId: existing.personId,
          date: date,
          modeId: keptModeId,
          note:
              note ??
              (direction == PersonDirection.theyOwe
                  ? 'Gave to ${person?.name ?? 'person'}'
                  : 'Received from ${person?.name ?? 'person'}'),
        );
      }

      await (update(personEntries)..where((e) => e.id.equals(id))).write(
        PersonEntriesCompanion(
          direction: Value(direction),
          amount: Value(amount),
          date: Value(date),
          dueDate: Value(dueDate),
          accountId: Value(accountId),
          transactionId: Value(txId),
          note: Value(note),
          categoryId: Value(categoryId),
        ),
      );
      // The rebuilt ledger row starts bare — carry the tags onto it.
      await _tagPersonEntry(id, txId, tags);
      await _syncSettledPerson(existing.personId);
    });
  }

  /// After a person's ledger changes, takes them back out of the Settled
  /// tab once they owe (or are owed) again. Never archives or settles
  /// anyone by itself — reaching zero only triggers the "Settled / Archive
  /// / Keep here" prompt in the UI (see `SettledPromptListener`). Cascades
  /// to every group they belong to, the same way.
  Future<void> _syncSettledPerson(int personId) async {
    final person = await (select(
      persons,
    )..where((p) => p.id.equals(personId))).getSingleOrNull();
    if (person == null) return;
    if (person.isSettled && !(await _personBalance(personId)).isZero) {
      await unsettlePerson(personId);
    }

    final memberships = await (select(
      groupMembers,
    )..where((m) => m.personId.equals(personId))).get();
    for (final membership in memberships) {
      await _syncSettledGroup(membership.groupId);
    }
  }

  /// Same idea as [_syncSettledPerson], for a group: out of Settled once
  /// any member's amount in *this group* is non-zero — the same figures the
  /// group screen shows ([allocateGroupDues]). A member's unrelated
  /// individual dues never pull a settled group back out.
  Future<void> _syncSettledGroup(int groupId) async {
    final group = await (select(
      groups,
    )..where((g) => g.id.equals(groupId))).getSingleOrNull();
    if (group == null || !group.isSettled) return;
    final members = await (select(
      groupMembers,
    )..where((m) => m.groupId.equals(groupId))).get();
    for (final member in members) {
      final dues = await _groupDuesForPerson(member.personId);
      if (!(dues[groupId] ?? const Money.zero()).isZero) {
        await unsettleGroup(groupId);
        return;
      }
    }
  }

  Future<Money> _personBalance(int personId) async {
    final rows = await (select(
      personEntries,
    )..where((e) => e.personId.equals(personId))).get();
    return _netOf(rows);
  }

  /// Which group created each group-born [PersonEntries] row — entry id →
  /// group id, via the [GroupExpenseShares] that link them. An entry missing
  /// here is an individual one (a loan, a repayment). Feeds
  /// [allocateGroupDues], which works out each member's group amount.
  Stream<Map<int, int>> watchPersonEntryGroupIds() {
    final query = select(groupExpenseShares).join([
      innerJoin(
        groupExpenses,
        groupExpenses.id.equalsExp(groupExpenseShares.groupExpenseId),
      ),
    ])..where(groupExpenseShares.personEntryId.isNotNull());
    return query.watch().map(
      (rows) => {
        for (final r in rows)
          r.readTable(groupExpenseShares).personEntryId!: r
              .readTable(groupExpenses)
              .groupId,
      },
    );
  }

  /// Which group created each group-born [Transactions] row — transaction id
  /// → group id. Covers my own share's expense (when I paid) and the money
  /// movement behind a group-born [PersonEntries] row (when it has one).
  /// Lets any transaction list tag a row with the group it came from.
  Stream<Map<int, int>> watchTransactionGroupIds() {
    final query = select(groupExpenseShares).join([
      innerJoin(
        groupExpenses,
        groupExpenses.id.equalsExp(groupExpenseShares.groupExpenseId),
      ),
      leftOuterJoin(
        personEntries,
        personEntries.id.equalsExp(groupExpenseShares.personEntryId),
      ),
    ]);
    return query.watch().map((rows) {
      final out = <int, int>{};
      for (final r in rows) {
        final groupId = r.readTable(groupExpenses).groupId;
        final shareTx = r.readTable(groupExpenseShares).transactionId;
        final entryTx = r.readTableOrNull(personEntries)?.transactionId;
        if (shareTx != null) out[shareTx] = groupId;
        if (entryTx != null) out[entryTx] = groupId;
      }
      return out;
    });
  }

  /// Every share row of every expense in group [groupId] — tracked and
  /// untracked alike, so the "who owes whom" view can see debts between
  /// two other members that never became a [PersonEntries] row.
  Stream<List<GroupExpenseShareRow>> watchGroupExpenseShares(int groupId) {
    final query = select(groupExpenseShares).join([
      innerJoin(
        groupExpenses,
        groupExpenses.id.equalsExp(groupExpenseShares.groupExpenseId),
      ),
    ])..where(groupExpenses.groupId.equals(groupId));
    return query.watch().map(
      (rows) => [for (final r in rows) r.readTable(groupExpenseShares)],
    );
  }

  /// [personId]'s amount in each group they have shares in, repayments
  /// applied group-first — see [allocateGroupDues].
  Future<Map<int, Money>> _groupDuesForPerson(int personId) async {
    final groupOf = await watchPersonEntryGroupIds().first;
    final rows = await (select(
      personEntries,
    )..where((e) => e.personId.equals(personId))).get();
    return allocateGroupDues([
      for (final e in rows)
        (
          id: e.id,
          date: e.date,
          signed: e.direction == PersonDirection.theyOwe ? e.amount : -e.amount,
          groupId: groupOf[e.id],
        ),
    ]);
  }

  /// `+` they owe you, `-` you owe them.
  Stream<Money> watchPersonBalance(int personId) {
    return (select(
      personEntries,
    )..where((e) => e.personId.equals(personId))).watch().map(_netOf);
  }

  Stream<Map<int, Money>> watchAllPersonBalances() {
    return select(personEntries).watch().map((rows) {
      final byPerson = <int, List<PersonEntryRow>>{};
      for (final r in rows) {
        byPerson.putIfAbsent(r.personId, () => []).add(r);
      }
      return byPerson.map((k, v) => MapEntry(k, _netOf(v)));
    });
  }

  static Money _netOf(List<PersonEntryRow> rows) => rows.fold(
    const Money.zero(),
    (sum, e) => e.direction == PersonDirection.theyOwe
        ? sum + e.amount
        : sum - e.amount,
  );

  // ── Repair ────────────────────────────────────────────────────────────────

  /// The ledger is the source of truth; `currentBalance` is only a cache.
  /// Rebuild every balance from scratch. Safe to run any time.
  ///
  /// Only `transactions` is read. Person movements create a `personOut` /
  /// `personIn` row, so counting `person_entries` here as well would
  /// double-count every loan.
  Future<void> recalculateBalances() {
    return transaction(() async {
      final accs = await select(accounts).get();
      final targetOf = {for (final a in accs) a.id: a.linkedAccountId ?? a.id};

      final running = <int, Money>{
        for (final a in accs)
          if (a.linkedAccountId == null) a.id: a.openingBalance,
      };

      void bump(int accountId, Money delta) {
        final t = targetOf[accountId]!;
        running[t] = (running[t] ?? const Money.zero()) + delta;
      }

      for (final t in await select(transactions).get()) {
        switch (t.type) {
          case TxType.income:
          case TxType.personIn:
          case TxType.correctionIn:
            bump(t.accountId, t.amount);
          case TxType.expense:
          case TxType.personOut:
          case TxType.correctionOut:
            bump(t.accountId, -t.amount);
          case TxType.transfer:
            bump(t.accountId, -t.amount);
            bump(t.toAccountId!, t.toAmount ?? t.amount);
        }
      }

      for (final a in accs) {
        final value = a.linkedAccountId == null
            ? (running[a.id] ?? const Money.zero())
            : const Money.zero(); // instruments hold nothing
        await (update(accounts)..where((x) => x.id.equals(a.id))).write(
          AccountsCompanion(currentBalance: Value(value)),
        );
      }
    });
  }

  // ── Currency rates ───────────────────────────────────────────────────────

  /// The most recent rate for [currencyCode] at or before [asOf] (defaults
  /// to now) — `null` if none has been entered yet as of that date. This is
  /// what a transaction snapshots at post time, and what a live figure
  /// (Net Worth) resolves with `asOf` left at its default.
  Future<CurrencyRateRow?> latestRate(String currencyCode, {DateTime? asOf}) {
    final cutoff = asOf ?? DateTime.now();
    return (select(currencyRates)
          ..where(
            (r) =>
                r.currencyCode.equals(currencyCode) &
                r.effectiveAt.isSmallerOrEqualValue(cutoff),
          )
          ..orderBy([
            (r) => OrderingTerm(
              expression: r.effectiveAt,
              mode: OrderingMode.desc,
            ),
          ])
          ..limit(1))
        .getSingleOrNull();
  }

  /// Records a new rate. Always an insert, never an update — see
  /// [CurrencyRates]'s doc for why history must never be overwritten.
  Future<int> addCurrencyRate({
    required String currencyCode,
    required int rateToBaseMicros,
    required DateTime effectiveAt,
  }) {
    if (rateToBaseMicros <= 0) {
      throw ArgumentError(tr('Rate must be positive.'));
    }
    if (currencyForCode(currencyCode).code != currencyCode) {
      throw ArgumentError(tr('Unknown currency code: {0}.', [currencyCode]));
    }
    return into(currencyRates).insert(
      CurrencyRatesCompanion.insert(
        currencyCode: currencyCode,
        rateToBaseMicros: rateToBaseMicros,
        effectiveAt: effectiveAt,
      ),
    );
  }

  /// One row per currency that has ever had a rate entered, each the most
  /// recent — the list the Currency settings screen renders. Folds in Dart
  /// rather than SQL, same style as [recalculateBalances]/[watchNetWorth].
  Stream<List<CurrencyRateRow>> watchCurrentRates() =>
      select(currencyRates).watch().map((rows) {
        final latest = <String, CurrencyRateRow>{};
        for (final r in rows) {
          final existing = latest[r.currencyCode];
          if (existing == null || r.effectiveAt.isAfter(existing.effectiveAt)) {
            latest[r.currencyCode] = r;
          }
        }
        final list = latest.values.toList()
          ..sort((a, b) => a.currencyCode.compareTo(b.currencyCode));
        return list;
      });

  // ── Queries ───────────────────────────────────────────────────────────────

  // Ordered as the user arranged them (#190); accounts never arranged all
  // share order 0 and fall back to oldest first.
  Stream<List<AccountRow>> watchAccounts() =>
      (select(accounts)
            ..where((a) => a.isArchived.equals(false))
            ..orderBy([
              (a) => OrderingTerm(expression: a.sortOrder),
              (a) => OrderingTerm(expression: a.id),
            ]))
          .watch();

  /// Accounts that actually hold money. Debit cards / UPI excluded.
  Stream<List<AccountRow>> watchBalanceHoldingAccounts() =>
      (select(accounts)
            ..where(
              (a) => a.isArchived.equals(false) & a.linkedAccountId.isNull(),
            )
            ..orderBy([
              (a) => OrderingTerm(expression: a.sortOrder),
              (a) => OrderingTerm(expression: a.id),
            ]))
          .watch();

  /// Total money — every account that holds money: cash, bank, cards,
  /// goals, loans. Instruments (debit cards) never double-count. It is the
  /// real total (GitHub #198): [Accounts.includeInNetWorth] no longer takes
  /// an account out of it — that switch picks the accounts in
  /// [watchAvailableBalance] instead.
  ///
  /// A foreign-currency account's balance is converted using **today's**
  /// rate, not a snapshot — Net Worth is a "right now" figure, unlike a
  /// transaction's historical [TransactionBaseValue.baseAmount]. If no rate
  /// has been entered for its currency yet, its raw balance is added
  /// unconverted rather than dropping it or throwing, so an incomplete
  /// Currency setup never breaks the dashboard.
  Stream<Money> watchNetWorth() =>
      watchBalanceHoldingAccounts().asyncMap((rows) async {
        var total = const Money.zero();
        for (final a in rows) {
          total += await _balanceInBase(a);
        }
        return total;
      });

  /// Available balance (GitHub #198): only the accounts the user counts as
  /// spendable — [Accounts.includeInNetWorth] on, picked in Settings >
  /// Customize Dashboard. A pocket kept for later (a goal, a second bank)
  /// switched off still counts in [watchNetWorth], the real total.
  Stream<Money> watchAvailableBalance() =>
      watchBalanceHoldingAccounts().asyncMap((rows) async {
        var total = const Money.zero();
        for (final a in rows) {
          if (!a.includeInNetWorth) continue;
          total += await _balanceInBase(a);
        }
        return total;
      });

  /// [watchNetWorth] split in two (GitHub #183): what you own — every
  /// account in credit — and what you owe — every one in debt, a card's
  /// bill or a loan, as a positive amount. Split by each balance's sign,
  /// not its account type, so an overpaid card counts as owned and an
  /// overdrawn bank as owed. `assets - liabilities` is always the net worth
  /// — every account, like [watchNetWorth].
  Stream<({Money assets, Money liabilities})> watchAssetsAndLiabilities() =>
      watchBalanceHoldingAccounts().asyncMap((rows) async {
        var assets = const Money.zero();
        var liabilities = const Money.zero();
        for (final a in rows) {
          final balance = await _balanceInBase(a);
          if (balance.isNegative) {
            liabilities -= balance;
          } else {
            assets += balance;
          }
        }
        return (assets: assets, liabilities: liabilities);
      });

  /// [a]'s balance in the parent currency at today's rate — or as it is,
  /// when no rate has been entered for its currency (see [watchNetWorth]).
  Future<Money> _balanceInBase(AccountRow a) async {
    if (a.currencyCode == null) return a.currentBalance;
    final rate = await latestRate(a.currencyCode!);
    return rate == null
        ? a.currentBalance
        : convertUsingRate(a.currentBalance, rate.rateToBaseMicros);
  }

  /// Shows or hides the Transfer in / Transfer out shortcuts on [id]'s page
  /// (GitHub #199) — e.g. a vending machine's prepaid balance can be topped
  /// up but never moved anywhere else.
  Future<void> setAccountTransferShortcuts(
    int id, {
    required bool transferIn,
    required bool transferOut,
  }) => (update(accounts)..where((a) => a.id.equals(id))).write(
    AccountsCompanion(
      showTransferIn: Value(transferIn),
      showTransferOut: Value(transferOut),
    ),
  );

  /// Puts [id] on Add Transaction's account strip, or takes it off — see
  /// [Accounts.showOnAddPage].
  Future<void> setAccountShownOnAddPage(int id, bool shown) =>
      (update(accounts)..where((a) => a.id.equals(id))).write(
        AccountsCompanion(showOnAddPage: Value(shown)),
      );

  /// Flips whether [id]'s balance counts toward [watchNetWorth] — the toggle
  /// behind Settings > Customize Dashboard.
  Future<void> setAccountIncludeInNetWorth(int id, bool value) =>
      (update(accounts)..where((a) => a.id.equals(id))).write(
        AccountsCompanion(includeInNetWorth: Value(value)),
      );

  /// Everyday categories of [kind] — a mode's own ones (see
  /// [Categories.modeId]) are only offered inside that mode.
  Stream<List<CategoryRow>> watchCategories(CategoryKind kind) =>
      (select(categories)
            ..where(
              (c) =>
                  c.kind.equalsValue(kind) &
                  c.isArchived.equals(false) &
                  c.modeId.isNull(),
            )
            ..orderBy([(c) => OrderingTerm(expression: c.sortOrder)]))
          .watch();

  /// The subcategories of [kind] picked most over the last [days] days,
  /// most used first (the latest use breaks a tie), at most [limit] — the
  /// category picker's Frequent row (GitHub #218). Top-level categories
  /// are one tap away already, and archived ones aren't offered.
  Future<List<int>> frequentSubcategoryIds(
    CategoryKind kind, {
    int days = 90,
    int limit = 4,
    DateTime? now,
  }) async {
    final since = (now ?? DateTime.now()).subtract(Duration(days: days));
    final uses = transactions.id.count();
    final latest = transactions.date.max();
    final q =
        selectOnly(transactions).join([
            innerJoin(
              categories,
              categories.id.equalsExp(transactions.categoryId),
            ),
          ])
          ..addColumns([transactions.categoryId, uses, latest])
          ..where(
            transactions.date.isBiggerOrEqualValue(since) &
                categories.parentId.isNotNull() &
                categories.kind.equalsValue(kind) &
                categories.isArchived.equals(false),
          )
          ..groupBy([transactions.categoryId])
          ..orderBy([OrderingTerm.desc(uses), OrderingTerm.desc(latest)])
          ..limit(limit);
    return [for (final r in await q.get()) r.read(transactions.categoryId)!];
  }

  Stream<List<TransactionRow>> watchTransactions({int? limit}) {
    final q = select(transactions)
      ..orderBy([
        (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
        (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
      ]);
    if (limit != null) q.limit(limit);
    return q.watch();
  }

  Stream<List<TransactionRow>> watchTransactionsBetween(
    DateTime start,
    DateTime end,
  ) =>
      (select(transactions)
            ..where((t) => t.date.isBetweenValues(start, end))
            ..orderBy([
              (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
              (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
            ]))
          .watch();

  /// Income and expense only. Transfers are excluded **by definition** — they
  /// move your own money between your own accounts. [startDay] is
  /// `Settings.budgetStartDay` — 1 for an ordinary calendar month, or a
  /// payday-anchored cycle otherwise (see `budget_cycle.dart`).
  Stream<({Money income, Money expense})> watchMonthTotals(
    DateTime month,
    int startDay,
  ) {
    final period = budgetPeriodFor(month, startDay);
    return watchTransactionsBetween(period.start, period.end).map((rows) {
      var income = const Money.zero();
      var expense = const Money.zero();
      for (final t in rows) {
        if (t.type == TxType.income) income += t.amount;
        if (t.type == TxType.expense) expense += t.amount;
      }
      return (income: income, expense: expense);
    });
  }

  /// The date of the first entry — on [accountId] (either side of a
  /// transfer) when given — or null when there's none. What "All time"
  /// starts at on a statement (GitHub #260), rather than year 1900.
  Future<DateTime?> firstTransactionDate({int? accountId}) async {
    final first = transactions.date.min();
    final q = selectOnly(transactions)..addColumns([first]);
    if (accountId != null) {
      q.where(
        transactions.accountId.equals(accountId) |
            transactions.toAccountId.equals(accountId),
      );
    }
    return (await q.getSingle()).read(first);
  }

  /// One-shot income/expense/category-breakdown snapshot for an arbitrary
  /// range — the data behind the Income & Expense Report PDF. [watchMonthTotals]
  /// takes a month + startDay and resolves the period itself; a report covers
  /// whatever exact range the Stats screen is showing (month, year, or a
  /// custom-cycle month), so it's the caller's job to resolve that first.
  Future<({Money income, Money expense, Map<int, Money> expenseByCategory})>
  reportTotals(DateTime start, DateTime end) async {
    final rows = await watchTransactionsBetween(start, end).first;
    var income = const Money.zero();
    var expense = const Money.zero();
    for (final t in rows) {
      if (t.type == TxType.income) income += t.amount;
      if (t.type == TxType.expense) expense += t.amount;
    }
    // Every expense, mode or not — the report's categories must add up to
    // its expense line.
    final expenseByCategory = await watchSpendByCategory(
      start,
      end,
      includeModes: true,
    ).first;
    return (
      income: income,
      expense: expense,
      expenseByCategory: expenseByCategory,
    );
  }

  /// Spend per category for a period. Transfers excluded; expenses only.
  /// A split expense (see [TransactionSplits]) has no [Transactions.categoryId]
  /// of its own — its amount is attributed per split line instead, so it
  /// still counts correctly toward budgets and every category breakdown.
  ///
  /// A mode's (trip's) spending is left out unless [includeModes]: budgets
  /// don't count it, and breakdowns show each mode as one slice of its own.
  Stream<Map<int, Money>> watchSpendByCategory(
    DateTime start,
    DateTime end, {
    bool includeModes = false,
  }) => watchTransactionsBetween(start, end).asyncMap((rows) async {
    final out = <int, Money>{};
    void add(int categoryId, Money amount) =>
        out[categoryId] = (out[categoryId] ?? const Money.zero()) + amount;
    final kinds = {
      for (final c in await select(categories).get()) c.id: c.kind,
    };
    final refundHome = await refundPurchaseDates();
    bool inWindow(DateTime d) => !d.isBefore(start) && !d.isAfter(end);
    for (final t in rows) {
      if (!includeModes && t.modeId != null) continue;
      // A refund gives back to its category (GitHub #201) — in this period,
      // unless it's linked to a purchase from another one.
      if (isRefund(t, kinds)) {
        final home = refundHome[t.id];
        if (home != null && !inWindow(home)) continue;
        add(t.categoryId!, Money.fromPaise(-t.amount.paise));
        continue;
      }
      if (t.type == TxType.expense) {
        if (t.categoryId != null) {
          out[t.categoryId!] =
              (out[t.categoryId!] ?? const Money.zero()) + t.amount;
          continue;
        }
        for (final s in await splitsForTransaction(t.id)) {
          out[s.categoryId] =
              (out[s.categoryId] ?? const Money.zero()) + s.amount;
        }
        continue;
      }
      // A categorized transfer into/from a goal or loan counts toward
      // that category's budget progress (GitHub #75).
      if (t.type == TxType.transfer && t.categoryId != null) {
        out[t.categoryId!] =
            (out[t.categoryId!] ?? const Money.zero()) + t.amount;
      }
    }
    // Refunds that landed in another period but are linked to a purchase
    // in this one.
    for (final e in refundHome.entries) {
      if (!inWindow(e.value)) continue;
      final t = await transactionById(e.key);
      if (t == null || inWindow(t.date)) continue;
      if (!includeModes && t.modeId != null) continue;
      add(t.categoryId!, Money.fromPaise(-t.amount.paise));
    }
    return out;
  });

  // ── Split expenses ───────────────────────────────────────────────────────

  Future<List<TransactionSplitRow>> splitsForTransaction(int transactionId) =>
      (select(
        transactionSplits,
      )..where((s) => s.transactionId.equals(transactionId))).get();

  Stream<List<TransactionSplitRow>> watchAllTransactionSplits() =>
      select(transactionSplits).watch();

  /// Replaces every split line on [transactionId] with exactly [splits] — the
  /// whole set is rewritten each save, same as [setTransactionTags]. An empty
  /// list just clears the splits (the transaction reverts to a single,
  /// ordinary category chosen elsewhere). A non-empty list must sum to the
  /// transaction's own [Transactions.amount], or the split would silently
  /// invent or lose money in every category breakdown that reads it.
  Future<void> setTransactionSplits(
    int transactionId,
    List<({int categoryId, Money amount})> splits,
  ) {
    return transaction(() async {
      if (splits.isNotEmpty) {
        final tx = await (select(
          transactions,
        )..where((t) => t.id.equals(transactionId))).getSingle();
        final sum = splits.fold(const Money.zero(), (s, e) => s + e.amount);
        if (sum != tx.amount) {
          throw ArgumentError(
            tr(
              'Split amounts ({0}) must add up to the transaction '
              'total ({1}).',
              [sum.paise, tx.amount.paise],
            ),
          );
        }
      }
      await (delete(
        transactionSplits,
      )..where((s) => s.transactionId.equals(transactionId))).go();
      for (final s in splits) {
        await into(transactionSplits).insert(
          TransactionSplitsCompanion.insert(
            transactionId: transactionId,
            categoryId: s.categoryId,
            amount: s.amount,
          ),
        );
      }
    });
  }

  Stream<SettingRow> watchSettings() => select(settings).watchSingle();

  Future<void> markOnboarded() async {
    await update(
      settings,
    ).write(const SettingsCompanion(onboarded: Value(true)));
  }

  // ── Accounts CRUD ─────────────────────────────────────────────────────────

  Future<int> addAccount({
    required String name,
    required AccountType type,
    CardKind? cardKind,
    int? linkedAccountId,
    String? bankName,
    String? last4,
    required int colorValue,
    required String iconKey,
    required Money openingBalance,
    String? currencyCode,
  }) {
    if (type == AccountType.card && cardKind == null) {
      throw ArgumentError(tr('A card must be credit or debit.'));
    }
    if (cardKind == CardKind.debit && linkedAccountId == null) {
      throw ArgumentError(
        tr('A debit card must be linked to the bank account it draws from.'),
      );
    }
    // An instrument (debit card) holds no balance, and no currency, of its
    // own — it always mirrors the account it draws from.
    final opening = linkedAccountId == null
        ? openingBalance
        : const Money.zero();
    final resolvedCurrencyCode = linkedAccountId == null ? currencyCode : null;
    if (resolvedCurrencyCode != null &&
        currencyForCode(resolvedCurrencyCode).code != resolvedCurrencyCode) {
      throw ArgumentError(
        tr('Unknown currency code: {0}.', [resolvedCurrencyCode]),
      );
    }

    return transaction(() async {
      // GitHub #100 v2 — while Ready to Assign is on, every account joins
      // the shared pool automatically, including a new one; there's no
      // separate "turn on" step to remember.
      final envelopeByDefault = (await getSettings()).rtaEnabled;
      // A new account joins the end of the order the user arranged (#190),
      // not the front of it.
      final last = accounts.sortOrder.max();
      final lastOrder = await (selectOnly(
        accounts,
      )..addColumns([last])).map((r) => r.read(last)).getSingle();
      return into(accounts).insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          sortOrder: Value((lastOrder ?? -1) + 1),
          cardKind: Value(cardKind),
          linkedAccountId: Value(linkedAccountId),
          bankName: Value(bankName),
          last4: Value(last4),
          colorValue: colorValue,
          currencyCode: Value(resolvedCurrencyCode),
          iconKey: iconKey,
          openingBalance: opening,
          currentBalance: opening,
          envelopeMode: Value(envelopeByDefault),
        ),
      );
    });
  }

  /// Puts [orderedIds] in that order, for the Dashboard and Accounts
  /// (#190). They may be only some of the accounts — the ones the Dashboard
  /// shows, without the debit cards that mirror a bank — so the rest keep
  /// their places: [orderedIds] fill the positions they held between them,
  /// in the new order, and every account is then numbered afresh.
  Future<void> reorderAccounts(List<int> orderedIds) => transaction(() async {
    final all =
        await (select(accounts)..orderBy([
              (a) => OrderingTerm(expression: a.sortOrder),
              (a) => OrderingTerm(expression: a.id),
            ]))
            .get();
    final moving = orderedIds.toSet();
    final next = orderedIds.iterator;
    final order = [
      for (final a in all)
        if (moving.contains(a.id) && next.moveNext()) next.current else a.id,
    ];
    await batch((b) {
      for (var i = 0; i < order.length; i++) {
        b.update(
          accounts,
          AccountsCompanion(sortOrder: Value(i)),
          where: (a) => a.id.equals(order[i]),
        );
      }
    });
  });

  /// GitHub #88 / #158 — the account fields offered for editing after
  /// creation: name, icon and colour. Purely how it looks — type, currency
  /// and balance stay fixed, since past transactions were recorded against
  /// them. Trims and rejects a blank name, same rule [addAccount] leaves to
  /// the UI layer today; enforced here too since this is the only path that
  /// bypasses the add sheet's own validation.
  Future<void> updateAccountDetails(
    int id, {
    required String name,
    required String iconKey,
    required int colorValue,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError(tr('Give the account a name.'));
    }
    return (update(accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        name: Value(trimmed),
        iconKey: Value(iconKey),
        colorValue: Value(colorValue),
      ),
    );
  }

  /// Sets or clears the bank name and last 4 digits of an existing account
  /// (GitHub #253) — left out when it was added, or an account brought in
  /// from another app. Blank clears; last 4 must be exactly four digits.
  /// Bank messages are matched on [last4], so a card can be told apart.
  Future<void> setAccountBankDetails(
    int id, {
    String? bankName,
    String? last4,
  }) {
    final bank = bankName?.trim();
    final digits = last4?.trim();
    if (digits != null &&
        digits.isNotEmpty &&
        !RegExp(r'^\d{4}$').hasMatch(digits)) {
      throw ArgumentError(tr('Last 4 digits must be exactly four digits.'));
    }
    return (update(accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        bankName: Value(bank == null || bank.isEmpty ? null : bank),
        last4: Value(digits == null || digits.isEmpty ? null : digits),
      ),
    );
  }

  /// Sets or clears the account's minimum-balance floor (null clears it).
  /// Purely informational — see the doc on [Accounts.minimumBalance] — so,
  /// unlike [setAccountCurrency], nothing here is ever locked or validated
  /// against the account's current balance or history.
  Future<void> setAccountMinimumBalance(int id, Money? minimumBalance) {
    return (update(accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(minimumBalance: Value(minimumBalance)),
    );
  }

  /// Changes an account's currency. Only ever allowed before it has a
  /// transaction — once one exists, its native amount is only meaningful
  /// under the currency it was posted in, so the field locks (see the
  /// design spec's "an account's currency locks once it has its first
  /// transaction" decision). A linked card can never set its own currency —
  /// it always mirrors the account it draws from.
  Future<void> setAccountCurrency(int id, String? currencyCode) async {
    if (currencyCode != null &&
        currencyForCode(currencyCode).code != currencyCode) {
      throw ArgumentError(tr('Unknown currency code: {0}.', [currencyCode]));
    }
    final account = await (select(
      accounts,
    )..where((a) => a.id.equals(id))).getSingle();
    if (account.linkedAccountId != null) {
      throw ArgumentError(
        tr("A linked card always uses its bank account's currency."),
      );
    }
    if (await countTransactionsForAccount(id) > 0) {
      throw ArgumentError(
        tr('This account already has transactions — its currency is locked.'),
      );
    }
    await (update(accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(currencyCode: Value(currencyCode)),
    );
  }

  /// One-time correction for an account's opening balance — e.g. the user
  /// forgot to set it when creating the account and doesn't want to fake an
  /// income transaction to fix it (GitHub issue: pencil-edit balance). Not
  /// offered for a goal (see [correctGoalOpeningBalance] instead) or a
  /// linked instrument (debit card), which holds no balance of its own.
  /// [openingBalance] carries whatever sign the caller has already resolved
  /// — negative for a credit card / pay-later "outstanding", same as
  /// [addAccount].
  Future<void> correctAccountOpeningBalance({
    required int accountId,
    required Money openingBalance,
  }) {
    return transaction(() async {
      final account = await (select(
        accounts,
      )..where((a) => a.id.equals(accountId))).getSingleOrNull();
      // A goal has its own correction; a loan's opening balance is its
      // principal, which its schedule and EMIs are worked out from.
      if (account == null ||
          account.type == AccountType.goal ||
          account.type == AccountType.loan) {
        throw ArgumentError(tr('This account cannot be corrected here.'));
      }
      if (account.linkedAccountId != null) {
        throw ArgumentError(tr('This card holds no balance of its own.'));
      }
      await (update(accounts)..where((a) => a.id.equals(accountId))).write(
        AccountsCompanion(openingBalance: Value(openingBalance)),
      );
      await recalculateBalances();
    });
  }

  /// Sets [accountId]'s balance to what it really is by posting one
  /// [TxType.correctionIn]/[TxType.correctionOut] for the difference, dated
  /// [date] (today by default). Unlike [correctAccountOpeningBalance] this
  /// leaves history alone: every earlier balance stays as it was, and the
  /// correction shows in the ledger as its own "Correction" row. Returns the
  /// correction's id, or null when the balance already matches.
  /// [actualBalance] carries the account's own sign convention — negative
  /// for what's outstanding on a credit card / pay-later account.
  Future<int?> correctAccountBalance({
    required int accountId,
    required Money actualBalance,
    DateTime? date,
    String? note,
  }) async {
    final account = await (select(
      accounts,
    )..where((a) => a.id.equals(accountId))).getSingleOrNull();
    if (account == null) throw ArgumentError(tr('Account not found.'));
    if (account.linkedAccountId != null) {
      throw ArgumentError(
        tr('This card holds no balance of its own — correct its bank instead.'),
      );
    }
    final diff = actualBalance - account.currentBalance;
    if (diff.isZero) return null;
    return addTransaction(
      type: diff.isPositive ? TxType.correctionIn : TxType.correctionOut,
      amount: diff.abs,
      accountId: accountId,
      date: date ?? DateTime.now(),
      note: note,
    );
  }

  Future<void> archiveAccount(int id) =>
      (update(accounts)..where((a) => a.id.equals(id))).write(
        const AccountsCompanion(isArchived: Value(true)),
      );

  Future<void> unarchiveAccount(int id) =>
      (update(accounts)..where((a) => a.id.equals(id))).write(
        const AccountsCompanion(isArchived: Value(false)),
      );

  Stream<List<AccountRow>> watchArchivedAccounts() =>
      (select(accounts)
            ..where((a) => a.isArchived.equals(true))
            ..orderBy([(a) => OrderingTerm(expression: a.sortOrder)]))
          .watch();

  /// [accountId] as either side of the move — matches every FK reference a
  /// transaction can hold to an account.
  Future<int> countTransactionsForAccount(int accountId) async {
    final rows =
        await (select(transactions)..where(
              (t) =>
                  t.accountId.equals(accountId) |
                  t.toAccountId.equals(accountId),
            ))
            .get();
    return rows.length;
  }

  /// Archive, never delete, an account anything still points at: deleting one
  /// with transaction history would orphan every row that named it, exactly
  /// like [archiveCategory] above. Removal only ever succeeds on an account
  /// nothing has touched yet — no transaction, no debit card drawing from it,
  /// no reminder or merchant rule naming it. Returns whether deleting it
  /// also auto-disabled Ready to Assign (it was the last pool account) — see
  /// [_maybeAutoDisableRta].
  ///
  /// A goal or loan takes the Auto rules that pay into it along with it —
  /// the loan editor's "Auto-pay EMI" is made in the same transaction as the
  /// loan, and a rule with nowhere to pay has no use. With no history, none
  /// of them has ever posted.
  ///
  /// Each check reads at most one row: two reminders (or rules, or
  /// templates) on one account must still refuse with a message, not throw
  /// `getSingleOrNull`'s "too many elements" past the screen's catch.
  Future<bool> deleteAccount(int id) async {
    final account = await (select(
      accounts,
    )..where((a) => a.id.equals(id))).getSingleOrNull();
    final takesIncomingRules =
        account?.type == AccountType.goal || account?.type == AccountType.loan;
    final linkedCard =
        await (select(accounts)
              ..where((a) => a.linkedAccountId.equals(id))
              ..limit(1))
            .getSingleOrNull();
    if (linkedCard != null) {
      throw ArgumentError(
        tr(
          '"{0}" draws from this account. Remove that card '
          'first.',
          [linkedCard.name],
        ),
      );
    }
    if (await countTransactionsForAccount(id) > 0) {
      throw ArgumentError(
        tr('This account has transaction history — archive it instead.'),
      );
    }
    final reminder =
        await (select(reminders)
              ..where((r) => r.accountId.equals(id))
              ..limit(1))
            .getSingleOrNull();
    if (reminder != null) {
      throw ArgumentError(tr('A reminder still points at this account.'));
    }
    final rule =
        await (select(merchantRules)
              ..where((r) => r.accountId.equals(id))
              ..limit(1))
            .getSingleOrNull();
    if (rule != null) {
      throw ArgumentError(tr('A merchant rule still points at this account.'));
    }
    final recurring =
        await (select(recurringRules)
              ..where((r) => r.accountId.equals(id))
              ..limit(1))
            .getSingleOrNull();
    if (recurring != null) {
      throw ArgumentError(
        tr(
          '"{0}" auto-posts from this account. Delete that rule '
          'first.',
          [recurring.name],
        ),
      );
    }
    if (!takesIncomingRules) {
      final incoming =
          await (select(recurringRules)
                ..where((r) => r.toAccountId.equals(id))
                ..limit(1))
              .getSingleOrNull();
      if (incoming != null) {
        throw ArgumentError(
          tr(
            '"{0}" auto-posts into this account. Delete that rule '
            'first.',
            [incoming.name],
          ),
        );
      }
    }
    final settingsRow = await getSettings();
    if (settingsRow.quickAddAccountId == id) {
      throw ArgumentError(
        tr(
          'The quick-add notification still posts to this account. Change '
          'that in Settings first.',
        ),
      );
    }
    final template =
        await (select(transactionTemplates)
              ..where((t) => t.accountId.equals(id) | t.toAccountId.equals(id))
              ..limit(1))
            .getSingleOrNull();
    if (template != null) {
      throw ArgumentError(
        tr(
          '"{0}" template still points at this account. Delete '
          'that template first.',
          [template.name],
        ),
      );
    }
    return transaction(() async {
      if (takesIncomingRules) {
        final incoming = await (select(
          recurringRules,
        )..where((r) => r.toAccountId.equals(id))).get();
        for (final r in incoming) {
          await deleteRecurringRule(r.id);
        }
      }
      // A goal account's own target/deadline row has no reason to outlive
      // it — nothing else ever references GoalDetails. Same for a loan's
      // rate/EMI row and a credit card's statement-tracking row. Foreign
      // keys are on: leaving any of them behind fails the delete itself.
      await (delete(goalDetails)..where((g) => g.accountId.equals(id))).go();
      await (delete(loanDetails)..where((l) => l.accountId.equals(id))).go();
      await (delete(
        creditCardDetails,
      )..where((c) => c.accountId.equals(id))).go();
      // A mode that paid with it simply stops offering it.
      await (delete(modeAccounts)..where((l) => l.accountId.equals(id))).go();
      await (update(modes)..where((m) => m.walletAccountId.equals(id))).write(
        const ModesCompanion(walletAccountId: Value(null)),
      );
      await (update(modes)..where((m) => m.walletSourceAccountId.equals(id)))
          .write(const ModesCompanion(walletSourceAccountId: Value(null)));
      await (update(modes)..where((m) => m.goalAccountId.equals(id))).write(
        const ModesCompanion(goalAccountId: Value(null)),
      );
      await (delete(accounts)..where((a) => a.id.equals(id))).go();
      return _maybeAutoDisableRta();
    });
  }

  // ── Persons CRUD ──────────────────────────────────────────────────────────

  Future<int> addPerson(
    String name, {
    String? contact,
    String? note,
    String? upiId,
    String? phone,
    String? paypal,
    String? venmo,
    String? cashapp,
    String? revolut,
    String? photoPath,
    String? remoteFriendId,
    String? remoteUsername,
  }) => into(persons).insert(
    PersonsCompanion.insert(
      name: name,
      contact: Value(contact),
      note: Value(note),
      upiId: Value(upiId),
      phone: Value(phone),
      paypal: Value(paypal),
      venmo: Value(venmo),
      cashapp: Value(cashapp),
      revolut: Value(revolut),
      photoPath: Value(photoPath),
      remoteFriendId: Value(remoteFriendId),
      remoteUsername: Value(remoteUsername),
    ),
  );

  /// Full edit — unlike [addPersonEntry]'s pattern, every field the edit
  /// sheet shows is passed every time, so `null` here means "clear this
  /// field", not "leave unchanged" — [photoPath] included, so removing a
  /// photo is just saving with it left null.
  Future<void> updatePerson({
    required int id,
    required String name,
    String? contact,
    String? note,
    String? upiId,
    String? phone,
    String? paypal,
    String? venmo,
    String? cashapp,
    String? revolut,
    String? photoPath,
  }) => transaction(() async {
    await (update(persons)..where((p) => p.id.equals(id))).write(
      PersonsCompanion(
        name: Value(name),
        contact: Value(contact),
        note: Value(note),
        upiId: Value(upiId),
        phone: Value(phone),
        paypal: Value(paypal),
        venmo: Value(venmo),
        cashapp: Value(cashapp),
        revolut: Value(revolut),
        photoPath: Value(photoPath),
      ),
    );
    // A person picked as a payee carries their name as the payee text —
    // keep it in step so the Payees hub never shows a stale name.
    await (update(transactions)..where(
          (t) =>
              t.personId.equals(id) &
              t.payee.isNotNull() &
              t.type.isInValues(const [TxType.income, TxType.expense]),
        ))
        .write(TransactionsCompanion(payee: Value(name)));
  });

  /// "Link contact" on an existing person: writes only what the contact
  /// actually provided — a null [phone]/[photoPath] leaves that field as it
  /// was, unlike [updatePerson] where null means "clear it". The name is
  /// never touched; the user chose it.
  Future<void> linkPersonContact(int id, {String? phone, String? photoPath}) =>
      (update(persons)..where((p) => p.id.equals(id))).write(
        PersonsCompanion(
          phone: phone == null ? const Value.absent() : Value(phone),
          photoPath: photoPath == null
              ? const Value.absent()
              : Value(photoPath),
        ),
      );

  /// "Link Connector friend": [id] becomes Connector friend [friendId]. A
  /// friend is one person — throws [FriendAlreadyLinked] if someone else
  /// already is them. Only remembered here; nothing is sent.
  Future<void> linkPersonFriend(
    int id, {
    required String friendId,
    required String username,
  }) => transaction(() async {
    final other = await personByFriendId(friendId);
    if (other != null && other.id != id) throw FriendAlreadyLinked(other);
    await (update(persons)..where((p) => p.id.equals(id))).write(
      PersonsCompanion(
        remoteFriendId: Value(friendId),
        remoteUsername: Value(username),
      ),
    );
  });

  // ── Shared with Connector friends ─────────────────────────────────────
  // The sharing fields of `PersonEntries` (see tables.dart) and what the
  // merge with Connector's snapshot does to them (`planSharedMerge`).

  /// Every entry with sharing fields — what the merge looks at.
  Future<List<LocalShared>> sharedEntriesForMerge() async {
    final rows = await (select(
      personEntries,
    )..where((e) => e.sharedStatus.isNotNull())).get();
    return [
      for (final r in rows)
        if (SharedStatus.of(r.sharedStatus) case final status?)
          LocalShared(
            entryId: r.id,
            personId: r.personId,
            sharedRef: r.sharedRef,
            remoteEntryId: r.remoteEntryId,
            status: status,
            account: r.sharedAccount,
            createdAt: r.createdAt,
          ),
    ];
  }

  /// Linked persons — archived ones too — by Connector friend id.
  Future<Map<String, int>> personsByFriendId() async {
    final rows = await (select(
      persons,
    )..where((p) => p.remoteFriendId.isNotNull())).get();
    return {for (final p in rows) p.remoteFriendId!: p.id};
  }

  /// An entry made here is on its way to its person's friend: it gets its
  /// [sharedRef] — the name Connector and the server know it by.
  Future<void> markEntrySharing(
    int entryId, {
    required String sharedRef,
    String? account,
  }) => (update(personEntries)..where((e) => e.id.equals(entryId))).write(
    PersonEntriesCompanion(
      sharedRef: Value(sharedRef),
      sharedStatus: Value(SharedStatus.sending.name),
      sharedAccount: Value(account),
    ),
  );

  Future<void> setEntrySharedStatus(int entryId, SharedStatus status) =>
      (update(personEntries)..where((e) => e.id.equals(entryId))).write(
        PersonEntriesCompanion(sharedStatus: Value(status.name)),
      );

  /// Back to an ordinary entry of this phone's own — nothing else changes.
  Future<void> unshareEntry(int entryId) =>
      (update(personEntries)..where((e) => e.id.equals(entryId))).write(
        const PersonEntriesCompanion(
          sharedRef: Value(null),
          remoteEntryId: Value(null),
          sharedStatus: Value(null),
          sharedAccount: Value(null),
        ),
      );

  /// Applies [plan] in one transaction. [account]: the Connector account
  /// the snapshot is from — what newly recorded entries are shared under.
  ///
  /// A friend's accepted entry becomes an ordinary entry on their person —
  /// no money moved here, so no account — counted like any other from now
  /// on. An accepted *opening* balance sets the balance to what was agreed:
  /// recorded as the difference from what this phone already had, so their
  /// history here stays as it was.
  Future<void> applySharedPlan(
    List<SharedAction> plan, {
    required String account,
  }) {
    if (plan.isEmpty) return Future.value();
    return transaction(() async {
      final touched = <int>{};
      for (final action in plan) {
        switch (action) {
          case SetShared(:final entryId, :final status, :final remoteEntryId):
            await (update(
              personEntries,
            )..where((e) => e.id.equals(entryId))).write(
              PersonEntriesCompanion(
                sharedStatus: Value(status.name),
                remoteEntryId: remoteEntryId == null
                    ? const Value.absent()
                    : Value(remoteEntryId),
                sharedAccount: Value(account),
              ),
            );
          case Unshare(:final entryId):
            await unshareEntry(entryId);
          case Receive(:final personId, :final entry):
            final agreed = Money(
              entry.theyOwe ? entry.amountMinor : -entry.amountMinor,
            );
            final amount = entry.isOpening
                ? agreed - await _personBalance(personId)
                : agreed;
            final person = await personById(personId);
            final who = person?.remoteUsername == null
                ? 'them'
                : '@${person!.remoteUsername}';
            final note = entry.note?.trim();
            await into(personEntries).insert(
              PersonEntriesCompanion.insert(
                personId: personId,
                direction: amount.isNegative
                    ? PersonDirection.iOwe
                    : PersonDirection.theyOwe,
                // Zero for an opening that matched already: kept anyway,
                // as the record of what was agreed.
                amount: amount.abs,
                date: entry.date,
                dueDate: Value(entry.dueDate),
                note: Value(
                  note != null && note.isNotEmpty
                      ? note
                      : entry.isOpening
                      ? 'Opening balance agreed with $who'
                      : null,
                ),
                remoteEntryId: Value(entry.id),
                sharedStatus: Value(SharedStatus.received.name),
                sharedAccount: Value(account),
              ),
            );
            touched.add(personId);
        }
      }
      for (final personId in touched) {
        await _syncSettledPerson(personId);
      }
    });
  }

  Future<void> unlinkPersonFriend(int id) =>
      (update(persons)..where((p) => p.id.equals(id))).write(
        const PersonsCompanion(
          remoteFriendId: Value(null),
          remoteUsername: Value(null),
        ),
      );

  /// Archived people included — a friend is never linked twice.
  Future<PersonRow?> personByFriendId(String friendId) => (select(
    persons,
  )..where((p) => p.remoteFriendId.equals(friendId))).getSingleOrNull();

  Future<PersonRow?> personById(int id) =>
      (select(persons)..where((p) => p.id.equals(id))).getSingleOrNull();

  Stream<List<PersonRow>> watchPersons() =>
      (select(persons)..where((p) => p.isArchived.equals(false))).watch();

  Stream<List<PersonRow>> watchArchivedPersons() =>
      (select(persons)..where((p) => p.isArchived.equals(true))).watch();

  /// Archive and Settled are exclusive: archiving takes them out of Settled
  /// too, so a later restore lands them back in the Individual list.
  Future<void> archivePerson(int id) =>
      (update(persons)..where((p) => p.id.equals(id))).write(
        const PersonsCompanion(
          isArchived: Value(true),
          isSettled: Value(false),
        ),
      );

  Future<void> settlePerson(int id) =>
      (update(persons)..where((p) => p.id.equals(id))).write(
        const PersonsCompanion(
          isSettled: Value(true),
          isArchived: Value(false),
        ),
      );

  Future<void> unsettlePerson(int id) =>
      (update(persons)..where((p) => p.id.equals(id))).write(
        const PersonsCompanion(isSettled: Value(false)),
      );

  Future<void> unarchivePerson(int id) =>
      (update(persons)..where((p) => p.id.equals(id))).write(
        const PersonsCompanion(isArchived: Value(false)),
      );

  Future<int> countEntriesForPerson(int personId) async {
    final rows = await (select(
      personEntries,
    )..where((e) => e.personId.equals(personId))).get();
    return rows.length;
  }

  /// Permanently deletes a person and everything that only makes sense with
  /// them — "as if they never existed". Unlike archiving, this is not
  /// reversible:
  /// - every lend/borrow entry goes through [deletePersonEntry], so any
  ///   money it moved through an account is reversed too;
  /// - group expenses *they* paid are removed whole ([deleteGroupExpense]),
  ///   since the expense can't exist without its payer;
  /// - their share of anyone else's group expense is dropped;
  /// - their group memberships are dropped;
  /// - reminders naming them are kept, just unlinked.
  Future<void> deletePerson(int id) => transaction(() async {
    final paid = await (select(
      groupExpenses,
    )..where((e) => e.payerId.equals(id))).get();
    for (final expense in paid) {
      await deleteGroupExpense(expense.id);
    }

    // Shares must go before their entries — they foreign-key onto them.
    final shares = await (select(
      groupExpenseShares,
    )..where((s) => s.personId.equals(id))).get();
    await (delete(
      groupExpenseShares,
    )..where((s) => s.personId.equals(id))).go();
    for (final share in shares) {
      if (share.personEntryId == null) continue;
      final exists = await (select(
        personEntries,
      )..where((e) => e.id.equals(share.personEntryId!))).getSingleOrNull();
      if (exists != null) await deletePersonEntry(share.personEntryId!);
    }

    final entries = await (select(
      personEntries,
    )..where((e) => e.personId.equals(id))).get();
    for (final entry in entries) {
      await deletePersonEntry(entry.id);
    }

    // An income/expense that only named them as its payee is real spending —
    // it survives, just no longer linked (its payee text stays).
    await (update(transactions)..where(
          (t) =>
              t.personId.equals(id) &
              t.type.isInValues(const [TxType.income, TxType.expense]),
        ))
        .write(const TransactionsCompanion(personId: Value(null)));

    // Any person movement not owned by an entry (shouldn't exist, but a
    // stale one must not block the delete on its foreign key).
    final strays = await (select(
      transactions,
    )..where((t) => t.personId.equals(id))).get();
    for (final tx in strays) {
      await deleteTransaction(tx.id, keep: false);
    }

    await (update(reminders)..where((r) => r.personId.equals(id))).write(
      const RemindersCompanion(personId: Value(null)),
    );

    final groupIds = [
      for (final m in await (select(
        groupMembers,
      )..where((m) => m.personId.equals(id))).get())
        m.groupId,
    ];
    await (delete(groupMembers)..where((m) => m.personId.equals(id))).go();
    await (delete(persons)..where((p) => p.id.equals(id))).go();
    for (final groupId in groupIds) {
      await _syncSettledGroup(groupId);
    }
  });

  Stream<List<PersonEntryRow>> watchAllPersonEntries() =>
      select(personEntries).watch();

  Stream<List<PersonEntryRow>> watchPersonEntries(int personId) =>
      (select(personEntries)
            ..where((e) => e.personId.equals(personId))
            ..orderBy([
              (e) => OrderingTerm(expression: e.date, mode: OrderingMode.desc),
            ]))
          .watch();

  // ── Budgets ───────────────────────────────────────────────────────────────

  /// A subcategory's budget can never exceed its parent's — the parent is
  /// meant to cap the whole subtree, so a child budgeted higher than that cap
  /// would make the cap meaningless. Checked both ways: setting a child's
  /// budget above its (budgeted) parent's is rejected, and so is shrinking a
  /// parent's budget below a child's that's already set.
  Future<void> upsertBudget({
    required int categoryId,
    required Money amount,
    BudgetPeriod period = BudgetPeriod.monthly,
    int alertThresholdPct = 80,
    List<int>? alertLevels,
    String? note,
  }) async {
    // Several levels (#186) replace the one: kept sorted, 1–100, each once,
    // with the lowest doubling as [alertThresholdPct]. None at all leaves
    // only the over-budget alert, so "nearly used" waits for 100%.
    final levels = alertLevels == null
        ? null
        : ({
            for (final l in alertLevels)
              if (l >= 1 && l <= 100) l,
          }.toList()..sort());
    final category = await categoryById(categoryId);
    if (category == null) {
      throw ArgumentError(tr('That category no longer exists.'));
    }
    if (category.parentId != null) {
      final parentBudget =
          await (select(budgets)
                ..where((b) => b.categoryId.equals(category.parentId!)))
              .getSingleOrNull();
      if (parentBudget != null && amount > parentBudget.amount) {
        throw ArgumentError(
          tr(
            "A subcategory's budget can't be more than its parent's "
            '({0}).',
            [MoneyFormat.symbol(parentBudget.amount)],
          ),
        );
      }
    } else {
      final children =
          await (select(categories)..where(
                (c) =>
                    c.parentId.equals(categoryId) & c.isArchived.equals(false),
              ))
              .get();
      if (children.isNotEmpty) {
        final childIds = children.map((c) => c.id).toSet();
        final childBudgets = await (select(
          budgets,
        )..where((b) => b.categoryId.isIn(childIds))).get();
        for (final childBudget in childBudgets) {
          if (childBudget.amount > amount) {
            final childCategory = children.firstWhere(
              (c) => c.id == childBudget.categoryId,
            );
            throw ArgumentError(
              tr(
                '{0} is already budgeted '
                '{1} — lower that first, '
                'or set this to at least that much.',
                [childCategory.name, MoneyFormat.symbol(childBudget.amount)],
              ),
            );
          }
        }
      }
    }

    final trimmedNote = note?.trim();
    final entry = BudgetsCompanion.insert(
      categoryId: categoryId,
      amount: amount,
      period: period,
      startDate: DateTime(DateTime.now().year, DateTime.now().month),
      alertThresholdPct: Value(
        levels == null
            ? alertThresholdPct
            : (levels.isEmpty ? 100 : levels.first),
      ),
      alertLevels: levels == null
          ? const Value.absent()
          : Value(levels.join(',')),
      note: Value(
        trimmedNote == null || trimmedNote.isEmpty ? null : trimmedNote,
      ),
    );
    // `insertOnConflictUpdate` targets only the primary key (`id`) by
    // default, never `categoryId` — but `id` is always fresh here (the
    // companion never carries one), so it never conflicts and the *real*
    // unique constraint (one budget per category) would raise a raw
    // uncaught SqliteException on every edit of an existing budget instead
    // of updating it. Naming the conflict target explicitly is what makes
    // this an actual upsert.
    await into(budgets).insert(
      entry,
      onConflict: DoUpdate((_) => entry, target: [budgets.categoryId]),
    );
  }

  Future<void> deleteBudget(int categoryId) =>
      (delete(budgets)..where((b) => b.categoryId.equals(categoryId))).go();

  Stream<List<BudgetRow>> watchBudgets() =>
      (select(budgets)..where((b) => b.isActive.equals(true))).watch();

  /// Sets or clears [categoryId]'s overflow target — see
  /// [Budgets.overflowTargetCategoryId]. [categoryId] must already have a
  /// budget (see [upsertBudget]). Throws [ArgumentError] on a self-target,
  /// the target being this category's own parent or child (would
  /// double-count against the parent/child roll-up in
  /// `budgetProgressProvider`), or a cycle — walking the existing target
  /// chain starting at [targetCategoryId] and rejecting if it ever reaches
  /// [categoryId] (each category has at most one target, so this is a
  /// linked-list walk, not a general graph search).
  Future<void> setBudgetOverflowTarget(
    int categoryId,
    int? targetCategoryId,
  ) async {
    final existing = await (select(
      budgets,
    )..where((b) => b.categoryId.equals(categoryId))).getSingleOrNull();
    if (existing == null) {
      throw ArgumentError(tr('Set a budget for this category first.'));
    }
    if (targetCategoryId != null) {
      if (targetCategoryId == categoryId) {
        throw ArgumentError(tr("A category can't overflow into itself."));
      }
      final category = await categoryById(categoryId);
      final target = await categoryById(targetCategoryId);
      if (category == null || target == null) {
        throw ArgumentError(tr('That category no longer exists.'));
      }
      if (target.parentId == categoryId ||
          category.parentId == targetCategoryId) {
        throw ArgumentError(
          tr(
            "A category can't overflow into its own parent or child — the "
            'budget roll-up already combines them.',
          ),
        );
      }
      var cursor = targetCategoryId;
      final visited = <int>{categoryId};
      while (true) {
        if (!visited.add(cursor)) break; // defensive: pre-existing bad chain
        final next = await (select(
          budgets,
        )..where((b) => b.categoryId.equals(cursor))).getSingleOrNull();
        if (next?.overflowTargetCategoryId == null) break;
        if (next!.overflowTargetCategoryId == categoryId) {
          throw ArgumentError(
            tr(
              'That would create a loop — the target category already '
              'overflows (directly or indirectly) back into this one.',
            ),
          );
        }
        cursor = next.overflowTargetCategoryId!;
      }
    }
    await (update(
      budgets,
    )..where((b) => b.categoryId.equals(categoryId))).write(
      BudgetsCompanion(overflowTargetCategoryId: Value(targetCategoryId)),
    );
  }

  /// Turns Rollover on/off for [categoryId]'s budget and sets its decay
  /// rate — see [Budgets.rolloverEnabled] / [Budgets.rolloverDecayPct].
  /// [decayPct] is clamped 0-100 so a bad input can never carry in more
  /// than the previous period actually left unspent. [categoryId] must
  /// already have a budget (see [upsertBudget]).
  Future<void> setBudgetRollover(
    int categoryId, {
    required bool enabled,
    required int decayPct,
  }) async {
    final existing = await (select(
      budgets,
    )..where((b) => b.categoryId.equals(categoryId))).getSingleOrNull();
    if (existing == null) {
      throw ArgumentError(tr('Set a budget for this category first.'));
    }
    await (update(
      budgets,
    )..where((b) => b.categoryId.equals(categoryId))).write(
      BudgetsCompanion(
        rolloverEnabled: Value(enabled),
        rolloverDecayPct: Value(decayPct.clamp(0, 100)),
      ),
    );
  }

  // ── Envelope Mode ─────────────────────────────────────────────────────────
  //
  // `category_balance` and `ready_to_assign` are never stored — always
  // derived fresh from `allocations` + `transactions`, the same way
  // `current_balance` is derived from the ledger rather than trusted as a
  // cache (see `recalculateBalances`). Storing either as a column is exactly
  // how the 1.3.0 parent/child budget double-count bug happened; the
  // provider-layer composition in `data/providers.dart`
  // (`categoryBalanceProvider` / `readyToAssignProvider`) is what actually
  // computes them, from streams this section exposes.

  /// Per-account, not global — every other account keeps working exactly as
  /// it does today. Switching this off never deletes [Allocations] rows (see
  /// [Allocations] doc); they simply stop being read while it's off, and
  /// reappear if it's switched back on. Returns whether turning it off also
  /// auto-disabled Ready to Assign (it was the last pool account) — see
  /// [_maybeAutoDisableRta].
  Future<bool> setEnvelopeMode(int accountId, bool enabled) =>
      transaction(() async {
        await (update(accounts)..where((a) => a.id.equals(accountId))).write(
          AccountsCompanion(envelopeMode: Value(enabled)),
        );
        return enabled ? false : _maybeAutoDisableRta();
      });

  /// Turns Ready to Assign off, automatically, the moment its pool would
  /// otherwise go empty — called from inside the same [transaction] as
  /// whatever just removed the last pool account ([setEnvelopeMode] turning
  /// one off, or [deleteAccount] removing one). Returns whether it actually
  /// fired, so the caller can surface a non-blocking notice; never throws
  /// and never blocks the action that triggered it (GitHub #100 v2 — no
  /// confirmation prompt on the account-side action, only a heads-up after).
  Future<bool> _maybeAutoDisableRta() async {
    final settingsRow = await getSettings();
    if (!settingsRow.rtaEnabled) return false;
    final remaining = await (select(
      accounts,
    )..where((a) => a.envelopeMode.equals(true))).get();
    if (remaining.isNotEmpty) return false;
    await update(
      settings,
    ).write(const SettingsCompanion(rtaEnabled: Value(false)));
    return true;
  }

  /// Every allocation, across every account — the provider layer sums these
  /// per (account, category) rather than this querying once per pair.
  Stream<List<AllocationRow>> watchAllAllocations() =>
      select(allocations).watch();

  Stream<List<AllocationRow>> watchAllocationsForAccount(int accountId) =>
      (select(allocations)
            ..where((a) => a.accountId.equals(accountId))
            ..orderBy([
              (a) => OrderingTerm(expression: a.date, mode: OrderingMode.desc),
            ]))
          .watch();

  /// Records one movement of money into or out of [categoryId]'s envelope —
  /// see [Allocations.amount] for the sign convention. This is both "assign"
  /// (a positive amount) and "unassign" (a negative one); there is no
  /// separate method for each, the same way [addTransaction] covers
  /// income/expense/transfer with one method rather than three.
  ///
  /// GitHub #48: category envelope balances and Ready to Assign are pooled
  /// across every Envelope-Mode account (see `categoryBalanceProvider` /
  /// `readyToAssignProvider` in `data/providers.dart`), so [accountId] is no
  /// longer read back for that math — it's kept purely as a historical/audit
  /// trail of which account a given row was recorded against.
  ///
  /// Throws [ArgumentError] if [accountId] isn't in Envelope Mode, or if
  /// [amount] is zero.
  Future<int> addAllocation({
    required int accountId,
    required int categoryId,
    required Money amount,
    DateTime? date,
    String? note,
  }) async {
    if (amount.isZero) {
      throw ArgumentError(tr('Amount must not be zero.'));
    }
    final account = await (select(
      accounts,
    )..where((a) => a.id.equals(accountId))).getSingleOrNull();
    if (account == null || !account.envelopeMode) {
      throw ArgumentError(tr('Envelope Mode is off for this account.'));
    }
    return into(allocations).insert(
      AllocationsCompanion.insert(
        accountId: accountId,
        categoryId: categoryId,
        amount: amount,
        date: date ?? DateTime.now(),
        note: Value(note),
      ),
    );
  }

  /// Moves money from one category's envelope straight to another within the
  /// same account — a negative row on [fromCategoryId], a positive row on
  /// [toCategoryId], written together so a crash between the two can never
  /// leave the move half-done.
  Future<void> moveAllocation({
    required int accountId,
    required int fromCategoryId,
    required int toCategoryId,
    required Money amount,
    DateTime? date,
    String? note,
  }) async {
    if (!amount.isPositive) {
      throw ArgumentError(tr('Amount must be greater than zero.'));
    }
    if (fromCategoryId == toCategoryId) {
      throw ArgumentError(tr('Pick two different categories.'));
    }
    final when = date ?? DateTime.now();
    await transaction(() async {
      await addAllocation(
        accountId: accountId,
        categoryId: fromCategoryId,
        amount: -amount,
        date: when,
        note: note,
      );
      await addAllocation(
        accountId: accountId,
        categoryId: toCategoryId,
        amount: amount,
        date: when,
        note: note,
      );
    });
  }

  Future<void> deleteAllocation(int id) =>
      (delete(allocations)..where((a) => a.id.equals(id))).go();

  // ── Groups CRUD ───────────────────────────────────────────────────────────

  Future<int> addGroup(String name, {String? note}) => into(
    groups,
  ).insert(GroupsCompanion.insert(name: name, note: Value(note)));

  Future<void> updateGroup({
    required int id,
    required String name,
    String? note,
  }) => (update(groups)..where((g) => g.id.equals(id))).write(
    GroupsCompanion(name: Value(name), note: Value(note)),
  );

  Stream<List<GroupRow>> watchGroups() =>
      (select(groups)..where((g) => g.isArchived.equals(false))).watch();

  Stream<List<GroupRow>> watchArchivedGroups() =>
      (select(groups)..where((g) => g.isArchived.equals(true))).watch();

  /// Exclusive with Settled, same as [archivePerson].
  Future<void> archiveGroup(int id) =>
      (update(groups)..where((g) => g.id.equals(id))).write(
        const GroupsCompanion(isArchived: Value(true), isSettled: Value(false)),
      );

  Future<void> settleGroup(int id) =>
      (update(groups)..where((g) => g.id.equals(id))).write(
        const GroupsCompanion(isSettled: Value(true), isArchived: Value(false)),
      );

  Future<void> unsettleGroup(int id) =>
      (update(groups)..where((g) => g.id.equals(id))).write(
        const GroupsCompanion(isSettled: Value(false)),
      );

  Future<void> unarchiveGroup(int id) =>
      (update(groups)..where((g) => g.id.equals(id))).write(
        const GroupsCompanion(isArchived: Value(false)),
      );

  Future<int> countExpensesForGroup(int groupId) async {
    final rows = await (select(
      groupExpenses,
    )..where((e) => e.groupId.equals(groupId))).get();
    return rows.length;
  }

  /// Permanently deletes a group and every expense in it — each one through
  /// [deleteGroupExpense], so the dues and money it created are reversed.
  /// The members themselves stay; only their membership goes.
  Future<void> deleteGroup(int id) => transaction(() async {
    final expenses = await (select(
      groupExpenses,
    )..where((e) => e.groupId.equals(id))).get();
    for (final expense in expenses) {
      await deleteGroupExpense(expense.id);
    }
    await (delete(groupMembers)..where((m) => m.groupId.equals(id))).go();
    // A mode (trip) linked to it stays; it just has no group any more.
    await (update(modes)..where((m) => m.groupId.equals(id))).write(
      const ModesCompanion(groupId: Value(null)),
    );
    await (delete(groups)..where((g) => g.id.equals(id))).go();
  });

  /// Replace-all semantics — simplest correct approach at this table's
  /// scale. `GroupMembers.id`/`addedAt` are not stable across an edit;
  /// nothing references `GroupMembers.id` as a foreign key elsewhere, so
  /// that's fine.
  ///
  /// Someone archived who's *newly* added here comes back to the active
  /// Individual list — adding them to a group means they're active again.
  /// A member who was already in the group and has since been archived is
  /// left archived: re-saving the member list isn't a choice to bring them
  /// back.
  Future<void> setGroupMembers(int groupId, Set<int> personIds) =>
      transaction(() async {
        final previous = {
          for (final m in await (select(
            groupMembers,
          )..where((m) => m.groupId.equals(groupId))).get())
            m.personId,
        };
        await (delete(
          groupMembers,
        )..where((m) => m.groupId.equals(groupId))).go();
        for (final personId in personIds) {
          await into(groupMembers).insert(
            GroupMembersCompanion.insert(groupId: groupId, personId: personId),
          );
        }
        final added = personIds.difference(previous);
        if (added.isNotEmpty) {
          await (update(persons)..where((p) => p.id.isIn(added))).write(
            const PersonsCompanion(isArchived: Value(false)),
          );
        }
      });

  /// Ordered by [GroupMembers.id] (insertion order) — the same order
  /// [addGroupExpense] distributes a rounding remainder in, so which member
  /// gets an extra paisa is stable, not arbitrary.
  Stream<List<PersonRow>> watchGroupMembers(int groupId) {
    final query =
        select(groupMembers).join([
            innerJoin(persons, persons.id.equalsExp(groupMembers.personId)),
          ])
          ..where(groupMembers.groupId.equals(groupId))
          ..orderBy([OrderingTerm.asc(groupMembers.id)]);
    return query.watch().map(
      (rows) => rows.map((r) => r.readTable(persons)).toList(),
    );
  }

  Stream<List<GroupExpenseRow>> watchGroupExpenses(int groupId) =>
      (select(groupExpenses)
            ..where((e) => e.groupId.equals(groupId))
            ..orderBy([(e) => OrderingTerm.desc(e.date)]))
          .watch();

  /// Splits [amount] across [participantIds] (`null` = "me") per
  /// [splitMethod] via [computeGroupShares], then enacts every share
  /// through the *existing* [addTransaction]/[addPersonEntry] — this method
  /// invents no new money-movement logic, only orchestrates.
  ///
  /// This app's ledger can only represent a debt between "me" and one named
  /// Person, never between two other contacts — see the class doc on
  /// [GroupExpenses]. So: when [payerId] is null (I paid), my own share (if
  /// I'm a participant) becomes a real expense transaction, and every other
  /// participant's share becomes a normal "they owe me" entry. When
  /// [payerId] is set, only *my* share (if I have one) is trackable, as a
  /// normal "I owe them" entry — the payer's own share and any third
  /// party's share are recorded in [GroupExpenseShares] with both link
  /// columns null: real, computed amounts, deliberately never turned into
  /// a debt.
  Future<int> addGroupExpense({
    required int groupId,
    required Money amount,
    required GroupSplitMethod splitMethod,
    required DateTime date,
    String? note,
    int? payerId,
    int? accountId,
    int? categoryId,
    required Set<int?> participantIds,
    Map<int?, int>? percentBasisPoints,
    Map<int?, Money>? manualAmounts,
  }) async {
    if (!amount.isPositive) {
      throw ArgumentError(tr('Amount must be greater than zero.'));
    }

    final orderedParticipants = participantIds.toList();
    final shares = computeGroupShares(
      amount: amount,
      splitMethod: splitMethod,
      participantIds: orderedParticipants,
      percentBasisPoints: percentBasisPoints,
      manualAmounts: manualAmounts,
    );

    // A group linked to a mode (a trip) puts its money in that mode.
    final modeId = (await (select(
      modes,
    )..where((m) => m.groupId.equals(groupId))).get()).firstOrNull?.id;

    return transaction(() async {
      final expenseId = await into(groupExpenses).insert(
        GroupExpensesCompanion.insert(
          groupId: groupId,
          amount: amount,
          splitMethod: splitMethod,
          date: date,
          note: Value(note),
          payerId: Value(payerId),
          accountId: Value(payerId == null ? accountId : null),
          categoryId: Value(payerId == null ? categoryId : null),
        ),
      );

      for (final memberId in orderedParticipants) {
        final share = shares[memberId]!;
        int? personEntryId;
        int? txId;

        if (payerId == null) {
          if (memberId == null) {
            // My own share: real spending, not a debt.
            if (accountId == null || categoryId == null) {
              throw ArgumentError(
                tr('Pick an account and category for your own share.'),
              );
            }
            txId = await addTransaction(
              type: TxType.expense,
              amount: share,
              accountId: accountId,
              categoryId: categoryId,
              date: date,
              note: note ?? 'Group expense',
              modeId: modeId,
            );
          } else {
            // Every other participant owes me.
            personEntryId = await addPersonEntry(
              personId: memberId,
              direction: PersonDirection.theyOwe,
              amount: share,
              date: date,
              accountId: accountId,
              note: note,
              modeId: modeId,
            );
          }
        } else if (memberId == null) {
          // My share: I owe the payer, tracking only — no money moved yet.
          personEntryId = await addPersonEntry(
            personId: payerId,
            direction: PersonDirection.iOwe,
            amount: share,
            date: date,
            note: note,
            modeId: modeId,
          );
        }
        // else: memberId == payerId (their own share, their money, not
        // tracked) or memberId is a third party (owed to the payer, not to
        // me — unrepresentable). Either way personEntryId/txId stay null;
        // the share row below is still inserted so every participant has
        // exactly one row.

        await into(groupExpenseShares).insert(
          GroupExpenseSharesCompanion.insert(
            groupExpenseId: expenseId,
            personId: Value(memberId),
            amount: share,
            percentBasisPoints: Value(percentBasisPoints?[memberId]),
            personEntryId: Value(personEntryId),
            transactionId: Value(txId),
          ),
        );
      }
      // Each member's entry was added before its share row linked it to
      // this group, so the per-entry sync above couldn't see the group's
      // new balance yet.
      await _syncSettledGroup(groupId);
      return expenseId;
    });
  }

  /// Reverses every share of a group expense, then removes the expense
  /// itself. Checks each linked row still exists before deleting it — a
  /// share's [PersonEntries]/[Transactions] row may already have been
  /// deleted directly (e.g. from that person's own ledger page), and a
  /// stale foreign key must not abort cleanup of the rest.
  Future<void> deleteGroupExpense(int id) => transaction(() async {
    final shareRows = await (select(
      groupExpenseShares,
    )..where((s) => s.groupExpenseId.equals(id))).get();

    // The share rows themselves foreign-key onto PersonEntries/Transactions
    // — they must go first, or deleting a still-referenced entry/transaction
    // below would fail its own foreign key check.
    await (delete(
      groupExpenseShares,
    )..where((s) => s.groupExpenseId.equals(id))).go();

    for (final share in shareRows) {
      if (share.personEntryId != null) {
        final exists = await (select(
          personEntries,
        )..where((e) => e.id.equals(share.personEntryId!))).getSingleOrNull();
        if (exists != null) await deletePersonEntry(share.personEntryId!);
      } else if (share.transactionId != null) {
        final exists = await (select(
          transactions,
        )..where((t) => t.id.equals(share.transactionId!))).getSingleOrNull();
        if (exists != null) {
          await deleteTransaction(share.transactionId!, keep: false);
        }
      }
    }

    await (delete(groupExpenses)..where((e) => e.id.equals(id))).go();
  });

  // ── Reminders ─────────────────────────────────────────────────────────────

  Future<int> addReminder({
    required String title,
    Money? amount,
    required ReminderDirection direction,
    required DateTime dueDate,
    int? accountId,
    int? categoryId,
    int? personId,
    ReminderRepeat repeat = ReminderRepeat.none,
    int notifyDaysBefore = 0,
  }) => into(reminders).insert(
    RemindersCompanion.insert(
      title: title,
      amount: Value(amount),
      direction: direction,
      dueDate: dueDate,
      accountId: Value(accountId),
      categoryId: Value(categoryId),
      personId: Value(personId),
      repeat: Value(repeat),
      notifyDaysBefore: Value(notifyDaysBefore),
    ),
  );

  Stream<List<ReminderRow>> watchReminders() => (select(
    reminders,
  )..orderBy([(r) => OrderingTerm(expression: r.dueDate)])).watch();

  Future<void> setReminderStatus(
    int id,
    ReminderStatus status, {
    int? transactionId,
  }) => (update(reminders)..where((r) => r.id.equals(id))).write(
    RemindersCompanion(
      status: Value(status),
      transactionId: Value(transactionId),
    ),
  );

  Future<void> deleteReminder(int id) =>
      (delete(reminders)..where((r) => r.id.equals(id))).go();

  // ── Recurring rules (Auto) ────────────────────────────────────────────────

  void _validateRecurringRule({
    required Money amount,
    required CategoryKind kind,
    required CategoryRow? category,
    required RecurringFrequency frequency,
    int repeatEvery = 1,
    int? dayOfMonth,
    int? monthOfYear,
    Money? promoAmount,
    int? promoOccurrences,
    String? foreignCurrencyCode,
    Money? foreignAmount,
  }) {
    if (!amount.isPositive) {
      throw ArgumentError(tr('Amount must be positive.'));
    }
    // 99 is the sheet's stepper limit too (kMaxRepeatEvery).
    if (repeatEvery < 1 || repeatEvery > 99) {
      throw ArgumentError(tr('Repeat every 1 to 99 steps.'));
    }
    _validateForeignCurrency(foreignCurrencyCode, foreignAmount);
    if (category != null && category.kind != kind) {
      throw ArgumentError(
        tr(
          'That is a {0} '
          'category — pick one that matches.',
          [
            category.kind == CategoryKind.income
                ? tr('money-in')
                : tr('money-out'),
          ],
        ),
      );
    }
    if (frequency == RecurringFrequency.monthly) {
      if (dayOfMonth == null || dayOfMonth < 1 || dayOfMonth > 31) {
        throw ArgumentError(
          tr('A monthly rule needs a day of the month (1–31).'),
        );
      }
      if (monthOfYear != null) {
        throw ArgumentError(tr('Only a yearly rule pins a month.'));
      }
    } else if (frequency == RecurringFrequency.yearly) {
      if (dayOfMonth == null || dayOfMonth < 1 || dayOfMonth > 31) {
        throw ArgumentError(
          tr('A yearly rule needs a day of the month (1–31).'),
        );
      }
      if (monthOfYear == null || monthOfYear < 1 || monthOfYear > 12) {
        throw ArgumentError(tr('A yearly rule needs a month.'));
      }
    } else if (dayOfMonth != null || monthOfYear != null) {
      throw ArgumentError(
        tr('Only a monthly or yearly rule pins a day of the month.'),
      );
    }
    if (promoAmount != null) {
      // Zero is valid — a free trial period, not just a discount (GitHub
      // #87: e.g. a service free for the first N months).
      if (promoAmount.isNegative) {
        throw ArgumentError(tr('Promo amount cannot be negative.'));
      }
      if (promoOccurrences == null || promoOccurrences < 1) {
        throw ArgumentError(tr('A promotion needs at least 1 occurrence.'));
      }
    } else if (promoOccurrences != null) {
      throw ArgumentError(tr('A promotion needs a promo amount.'));
    }
  }

  /// A transfer rule's [RecurringRules.toAccountId] may be any other live
  /// account of the person's — cash, a bank, a card, a goal or a loan — but
  /// never a debit card/UPI instrument, which holds no money of its own. Its
  /// [RecurringRules.accountId] must be a spendable (non-goal/loan) account,
  /// and the two must differ. Only a goal or loan destination carries a
  /// category. Any foreign currency involved needs an exchange rate to post
  /// with. All checked up front, so a rule that could never post is never
  /// saved.
  Future<void> _validateTransferTarget({
    required int accountId,
    required int toAccountId,
    required int? categoryId,
  }) async {
    if (accountId == toAccountId) {
      throw ArgumentError(tr('The source and destination must be different.'));
    }
    final to = await (select(
      accounts,
    )..where((a) => a.id.equals(toAccountId))).getSingleOrNull();
    if (to == null || to.isArchived) {
      throw ArgumentError(tr('Choose where the money goes.'));
    }
    if (to.linkedAccountId != null) {
      throw ArgumentError(
        tr('"{0}" draws from its bank — send the money to the bank.', [
          to.name,
        ]),
      );
    }
    final from = await (select(
      accounts,
    )..where((a) => a.id.equals(accountId))).getSingleOrNull();
    if (from == null ||
        from.type == AccountType.goal ||
        from.type == AccountType.loan) {
      throw ArgumentError(tr('Choose a spendable account to fund it from.'));
    }
    if (categoryId != null &&
        to.type != AccountType.goal &&
        to.type != AccountType.loan) {
      throw ArgumentError(
        tr('A transfer between your own accounts has no category.'),
      );
    }
    // Throws a user-facing "add a rate" when one is missing.
    final now = DateTime.now();
    await _resolveTxCurrency(accountId, now);
    await _resolveTxCurrency(toAccountId, now);
  }

  Future<int> addRecurringRule({
    required String name,
    required CategoryKind kind,
    required Money amount,
    required int accountId,
    int? categoryId,
    int? toAccountId,
    String? payee,
    String? note,
    required RecurringFrequency frequency,
    required DateTime startsOn,
    int repeatEvery = 1,
    int notifyDaysBefore = 3,
    bool isEstimate = false,
    Money? promoAmount,
    int? promoOccurrences,
    Set<int> tagIds = const {},
    String? foreignCurrencyCode,
    Money? foreignAmount,
  }) async {
    CategoryRow? category;
    if (toAccountId != null) {
      await _validateTransferTarget(
        accountId: accountId,
        toAccountId: toAccountId,
        categoryId: categoryId,
      );
    } else {
      if (categoryId == null) {
        throw ArgumentError(tr('Choose a category.'));
      }
      category = await categoryById(categoryId);
      if (category == null) {
        throw ArgumentError(tr('That category no longer exists.'));
      }
    }
    final dayOfMonth =
        frequency == RecurringFrequency.monthly ||
            frequency == RecurringFrequency.yearly
        ? startsOn.day
        : null;
    final monthOfYear = frequency == RecurringFrequency.yearly
        ? startsOn.month
        : null;
    _validateRecurringRule(
      amount: amount,
      kind: kind,
      category: category,
      frequency: frequency,
      repeatEvery: repeatEvery,
      dayOfMonth: dayOfMonth,
      monthOfYear: monthOfYear,
      promoAmount: promoAmount,
      promoOccurrences: promoOccurrences,
      foreignCurrencyCode: foreignCurrencyCode,
      foreignAmount: foreignAmount,
    );

    return transaction(() async {
      final id = await into(recurringRules).insert(
        RecurringRulesCompanion.insert(
          name: name,
          kind: kind,
          amount: amount,
          accountId: accountId,
          categoryId: Value(categoryId),
          toAccountId: Value(toAccountId),
          payee: Value(payee),
          note: Value(note),
          frequency: frequency,
          dayOfMonth: Value(dayOfMonth),
          monthOfYear: Value(monthOfYear),
          repeatEvery: Value(repeatEvery),
          nextDueDate: DateTime(startsOn.year, startsOn.month, startsOn.day),
          notifyDaysBefore: Value(notifyDaysBefore),
          isEstimate: Value(isEstimate),
          promoAmount: Value(promoAmount),
          promoOccurrencesLeft: Value(promoOccurrences),
          foreignCurrencyCode: Value(foreignCurrencyCode),
          foreignAmount: Value(foreignAmount),
        ),
      );
      await setRecurringRuleTags(id, tagIds);
      return id;
    });
  }

  Future<void> updateRecurringRule({
    required int id,
    required String name,
    required CategoryKind kind,
    required Money amount,
    required int accountId,
    int? categoryId,
    int? toAccountId,
    String? payee,
    String? note,
    required RecurringFrequency frequency,
    required DateTime nextDueDate,
    int repeatEvery = 1,
    int notifyDaysBefore = 3,
    bool isEstimate = false,
    Money? promoAmount,
    int? promoOccurrences,
    Set<int> tagIds = const {},
    String? foreignCurrencyCode,
    Money? foreignAmount,
  }) async {
    CategoryRow? category;
    if (toAccountId != null) {
      await _validateTransferTarget(
        accountId: accountId,
        toAccountId: toAccountId,
        categoryId: categoryId,
      );
    } else {
      if (categoryId == null) {
        throw ArgumentError(tr('Choose a category.'));
      }
      category = await categoryById(categoryId);
      if (category == null) {
        throw ArgumentError(tr('That category no longer exists.'));
      }
    }
    final dayOfMonth =
        frequency == RecurringFrequency.monthly ||
            frequency == RecurringFrequency.yearly
        ? nextDueDate.day
        : null;
    final monthOfYear = frequency == RecurringFrequency.yearly
        ? nextDueDate.month
        : null;
    _validateRecurringRule(
      amount: amount,
      kind: kind,
      category: category,
      frequency: frequency,
      repeatEvery: repeatEvery,
      dayOfMonth: dayOfMonth,
      monthOfYear: monthOfYear,
      promoAmount: promoAmount,
      promoOccurrences: promoOccurrences,
      foreignCurrencyCode: foreignCurrencyCode,
      foreignAmount: foreignAmount,
    );

    await setRecurringRuleTags(id, tagIds);
    await (update(recurringRules)..where((r) => r.id.equals(id))).write(
      RecurringRulesCompanion(
        name: Value(name),
        kind: Value(kind),
        amount: Value(amount),
        accountId: Value(accountId),
        categoryId: Value(categoryId),
        toAccountId: Value(toAccountId),
        payee: Value(payee),
        note: Value(note),
        frequency: Value(frequency),
        dayOfMonth: Value(dayOfMonth),
        monthOfYear: Value(monthOfYear),
        repeatEvery: Value(repeatEvery),
        nextDueDate: Value(
          DateTime(nextDueDate.year, nextDueDate.month, nextDueDate.day),
        ),
        notifyDaysBefore: Value(notifyDaysBefore),
        isEstimate: Value(isEstimate),
        promoAmount: Value(promoAmount),
        promoOccurrencesLeft: Value(promoOccurrences),
        foreignCurrencyCode: Value(foreignCurrencyCode),
        foreignAmount: Value(foreignAmount),
      ),
    );
  }

  Future<void> setRecurringActive(int id, bool active) =>
      (update(recurringRules)..where((r) => r.id.equals(id))).write(
        RecurringRulesCompanion(isActive: Value(active)),
      );

  /// The rule itself is gone, but a transaction it already posted is a real
  /// ledger row and stays — it just loses the breadcrumb back to its rule,
  /// the same way deleting a transaction clears a reminder's back-reference.
  Future<void> deleteRecurringRule(int id) => transaction(() async {
    await (update(transactions)..where((t) => t.recurringRuleId.equals(id)))
        .write(const TransactionsCompanion(recurringRuleId: Value(null)));
    await (delete(recurringRuleTags)..where((t) => t.ruleId.equals(id))).go();
    // A trip that saved with it just stops saving by itself.
    await (update(modes)..where((m) => m.savingRuleId.equals(id))).write(
      const ModesCompanion(savingRuleId: Value(null)),
    );
    await (delete(recurringRules)..where((r) => r.id.equals(id))).go();
  });

  Stream<List<RecurringRuleRow>> watchRecurringRules() => (select(
    recurringRules,
  )..orderBy([(r) => OrderingTerm(expression: r.nextDueDate)])).watch();

  /// Every rule-tag link, across every rule — same shape as
  /// [watchAllTransactionTags], for the same reason.
  Stream<List<RecurringRuleTagRow>> watchAllRecurringRuleTags() =>
      select(recurringRuleTags).watch();

  Future<List<int>> tagIdsForRecurringRule(int ruleId) async {
    final rows = await (select(
      recurringRuleTags,
    )..where((t) => t.ruleId.equals(ruleId))).get();
    return rows.map((r) => r.tagId).toList();
  }

  /// Replaces every tag [ruleId] stamps onto its posted transactions with
  /// exactly [tagIds] — same whole-set-rewrite shape as [setTransactionTags].
  /// Existing transactions the rule already posted keep whatever tags they
  /// have; only future postings pick up the change.
  Future<void> setRecurringRuleTags(int ruleId, Set<int> tagIds) {
    return transaction(() async {
      await (delete(
        recurringRuleTags,
      )..where((t) => t.ruleId.equals(ruleId))).go();
      for (final tagId in tagIds) {
        await into(recurringRuleTags).insert(
          RecurringRuleTagsCompanion.insert(ruleId: ruleId, tagId: tagId),
        );
      }
    });
  }

  /// The occurrence after [from], for a rule whose target day is
  /// [dayOfMonth] (monthly, yearly) and target month is [monthOfYear]
  /// (yearly only). A short month — or Feb 29 on a non-leap year — snaps to
  /// its last day, but the *next* occurrence still targets the original
  /// [dayOfMonth] rather than whatever day the snap landed on — so a rule
  /// for the 31st posts on Feb 28 and then still on Mar 31, and a Feb 29
  /// rule posts on Feb 28 in a non-leap year and still on Feb 29 the next
  /// leap year, never drifting to the 28th forever.
  ///
  /// [every] is [RecurringRules.repeatEvery]: that many steps at once —
  /// every 3 months, every 28 days (GitHub #228).
  ///
  /// Public so the cash-flow projection (#177) steps a rule forward exactly
  /// as it will really post.
  static DateTime nextOccurrence(
    RecurringFrequency frequency,
    DateTime from, {
    int? dayOfMonth,
    int? monthOfYear,
    int every = 1,
  }) {
    final n = every < 1 ? 1 : every;
    switch (frequency) {
      case RecurringFrequency.daily:
        return DateTime(from.year, from.month, from.day + n);
      case RecurringFrequency.weekly:
        return DateTime(from.year, from.month, from.day + 7 * n);
      case RecurringFrequency.biweekly:
        return DateTime(from.year, from.month, from.day + 14 * n);
      case RecurringFrequency.monthly:
        // Months counted from 0, so 12 rolls into the next year.
        final months = from.year * 12 + (from.month - 1) + n;
        final year = months ~/ 12;
        final month = months % 12 + 1;
        final lastDayOfMonth = DateTime(year, month + 1, 0).day;
        final day = dayOfMonth! > lastDayOfMonth ? lastDayOfMonth : dayOfMonth;
        return DateTime(year, month, day);
      case RecurringFrequency.yearly:
        final year = from.year + n;
        final month = monthOfYear!;
        final lastDayOfMonth = DateTime(year, month + 1, 0).day;
        final day = dayOfMonth! > lastDayOfMonth ? lastDayOfMonth : dayOfMonth;
        return DateTime(year, month, day);
    }
  }

  /// Posts one occurrence of [rule] dated [date] — the shared step both
  /// [runDueRecurringRules] (dated the occurrence's own due date, possibly
  /// backfilling several) and [payRecurringRuleNow] (dated today, exactly
  /// one — GitHub #86) build on.
  ///
  /// A free (₹0) promo occurrence still posts a real ₹0 transaction — a
  /// legitimate income/expense (GitHub #87), not nothing, so it stays
  /// visible, taggable and editable in the ledger like any other occurrence.
  /// A loan rule never pays past zero: the final occurrence is trimmed to
  /// what's actually left owing, and once nothing is owed the occurrence
  /// posts nothing at all. [loanCleared] reports that the loan is now paid
  /// off, so callers can pause the rule instead of it quietly overpaying
  /// the loan every month forever. [posted] is false only for that
  /// nothing-owed case.
  ///
  /// Returns the promo state after this occurrence. Must run inside
  /// [transaction].
  Future<({Money? promoAmount, int? promoLeft, bool posted, bool loanCleared})>
  _postRecurringOccurrence(
    RecurringRuleRow rule, {
    required DateTime date,
    required Money? promoAmount,
    required int? promoLeft,
    required Set<int> tagIds,
  }) async {
    final onPromo = promoAmount != null && (promoLeft ?? 0) > 0;
    final isGoalOrLoan = rule.toAccountId != null;
    var amount = onPromo ? promoAmount : rule.amount;
    // A card-bill rule (#183) pays what's left of the statement due on
    // [date] — nothing at all when it's been paid — and keeps that as its
    // amount, the estimate the cash-flow projection reads.
    if (rule.payCardStatement && isGoalOrLoan) {
      amount = await _cardLeftToPay(rule.toAccountId!, date);
      if (!amount.isPositive) {
        return (
          promoAmount: promoAmount,
          promoLeft: promoLeft,
          posted: false,
          loanCleared: false,
        );
      }
      await (update(recurringRules)..where((r) => r.id.equals(rule.id))).write(
        RecurringRulesCompanion(amount: Value(amount)),
      );
    }

    // A loan rule with a declared interest rate auto-splits into a real
    // interest expense plus the principal transfer — the same split
    // [addLoanPayment] does by hand, but computed fresh each occurrence from
    // the loan's outstanding balance (see [LoanAmortization.periodInterest]),
    // so the interest portion correctly shrinks over the loan's life. A
    // savings-goal rule, or a loan with no rate set, keeps the old
    // single-transfer behaviour.
    final loanDetail = isGoalOrLoan
        ? await getLoanDetail(rule.toAccountId!)
        : null;
    final outstanding = loanDetail == null
        ? null
        : await _loanOutstanding(rule.toAccountId!);
    if (outstanding != null && !outstanding.isPositive) {
      return (
        promoAmount: promoAmount,
        promoLeft: promoLeft,
        posted: false,
        loanCleared: true,
      );
    }

    if (loanDetail?.interestRatePct != null) {
      var interest = LoanAmortization.periodInterest(
        outstandingPrincipal: outstanding!,
        annualRatePct: loanDetail!.interestRatePct,
      );
      if (interest.paise > amount.paise) interest = amount;
      var principal = Money.fromPaise(amount.paise - interest.paise);
      if (principal.paise > outstanding.paise) principal = outstanding;

      await _postLoanPaymentLegs(
        sourceAccountId: rule.accountId,
        loanAccountId: rule.toAccountId!,
        principal: principal,
        interest: interest.isPositive ? interest : null,
        interestCategoryId: interest.isPositive
            ? await _emiInterestCategoryId(loanDetail, rule)
            : null,
        transferCategoryId: rule.categoryId,
        date: date,
        note: rule.note,
        payee: rule.payee,
        recurringRuleId: rule.id,
        tagIds: tagIds,
      );
    } else {
      final txId = await addTransaction(
        type: isGoalOrLoan
            ? TxType.transfer
            : (rule.kind == CategoryKind.expense
                  ? TxType.expense
                  : TxType.income),
        amount: outstanding != null && amount.paise > outstanding.paise
            ? outstanding
            : amount,
        accountId: rule.accountId,
        toAccountId: rule.toAccountId,
        categoryId: rule.categoryId,
        date: date,
        // The rule's own note travels onto every occurrence (GitHub #181).
        note: rule.note,
        payee: isGoalOrLoan ? null : rule.payee,
        recurringRuleId: rule.id,
        needsAmountReview: rule.isEstimate,
        // No tracked foreign equivalent for a promo price, so a promo
        // occurrence posts with no foreign-currency annotation rather than a
        // misleading one (GitHub #85).
        foreignCurrencyCode: onPromo ? null : rule.foreignCurrencyCode,
        foreignAmount: onPromo ? null : rule.foreignAmount,
      );
      if (tagIds.isNotEmpty) {
        await setTransactionTags(txId, tagIds);
      }
    }

    if (onPromo) {
      promoLeft = promoLeft! - 1;
      if (promoLeft <= 0) {
        promoAmount = null;
        promoLeft = null;
      }
    }
    final loanCleared =
        loanDetail != null &&
        !(await _loanOutstanding(rule.toAccountId!)).isPositive;
    return (
      promoAmount: promoAmount,
      promoLeft: promoLeft,
      posted: true,
      loanCleared: loanCleared,
    );
  }

  /// What's still owed on loan [loanAccountId] — its negative balance
  /// flipped positive, or zero once it's paid off (or overpaid).
  Future<Money> _loanOutstanding(int loanAccountId) async {
    final loan = await (select(
      accounts,
    )..where((a) => a.id.equals(loanAccountId))).getSingle();
    return loan.currentBalance.isNegative
        ? Money.fromPaise(-loan.currentBalance.paise)
        : const Money.zero();
  }

  /// Posts [ruleId]'s next occurrence right now, dated today, instead of
  /// waiting for [RecurringRuleRow.nextDueDate] to arrive — "Pay early"
  /// (GitHub #86), useful for a bill paid ahead of schedule so the balance
  /// reflects it immediately. Exactly one occurrence, never a backfill —
  /// [nextDueDate] moves to whatever follows the *rule's own* due date, not
  /// today plus its interval, so a monthly rule anchored to the 5th stays
  /// anchored to the 5th even after an early payment.
  ///
  /// [now] exists so tests can pin "today" instead of racing the wall clock
  /// — real callers never pass it.
  ///
  /// Returns whether anything posted: a card bill with nothing left to pay
  /// posts nothing and keeps its date.
  ///
  /// [expectedDueDate] is the date the user saw and confirmed paying (GitHub
  /// #203). If the rule has moved on since — the app posted that occurrence
  /// on its own while the dialog was open — nothing is paid twice:
  /// [PayNowResult.alreadyPosted].
  Future<bool> payRecurringRuleNow(
    int ruleId, {
    DateTime? now,
    DateTime? expectedDueDate,
  }) async =>
      (await payRecurringRuleNowResult(
        ruleId,
        now: now,
        expectedDueDate: expectedDueDate,
      )) ==
      PayNowResult.posted;

  Future<PayNowResult> payRecurringRuleNowResult(
    int ruleId, {
    DateTime? now,
    DateTime? expectedDueDate,
  }) async {
    final ruleTagIds = (await tagIdsForRecurringRule(ruleId)).toSet();
    return transaction(() async {
      final rule = await (select(
        recurringRules,
      )..where((r) => r.id.equals(ruleId))).getSingle();
      if (expectedDueDate != null &&
          !_sameDay(rule.nextDueDate, expectedDueDate)) {
        return PayNowResult.alreadyPosted;
      }
      final result = await _postRecurringOccurrence(
        rule,
        date: now ?? DateTime.now(),
        promoAmount: rule.promoAmount,
        promoLeft: rule.promoOccurrencesLeft,
        tagIds: ruleTagIds,
      );
      // Nothing was owed (a card bill already paid): the next date stands.
      if (!result.posted && !result.loanCleared) {
        return PayNowResult.nothingOwed;
      }
      final next = nextOccurrence(
        rule.frequency,
        rule.nextDueDate,
        dayOfMonth: rule.dayOfMonth,
        monthOfYear: rule.monthOfYear,
        every: rule.repeatEvery,
      );
      await (update(recurringRules)..where((r) => r.id.equals(ruleId))).write(
        RecurringRulesCompanion(
          nextDueDate: Value(next),
          promoAmount: Value(result.promoAmount),
          promoOccurrencesLeft: Value(result.promoLeft),
          // A paid-off loan's EMI rule has nothing left to pay.
          isActive: result.loanCleared
              ? const Value(false)
              : const Value.absent(),
        ),
      );
      return result.posted ? PayNowResult.posted : PayNowResult.nothingOwed;
    });
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Skips [ruleId]'s next occurrence without stopping the rule (GitHub
  /// #184) — a gym month you're away for, a fee waived once, rent paid some
  /// other way. Nothing posts; [RecurringRuleRow.nextDueDate] just steps
  /// over one date to the one after, on the rule's own schedule, so the
  /// cash-flow projection and the "coming up" alert move with it. A running
  /// promo isn't spent by a skip: it still covers that many *paid*
  /// occurrences.
  ///
  /// Returns the date skipped and the new next date, so the caller can say
  /// so — and undo it with [unskipRecurringRuleOccurrence].
  Future<({DateTime skipped, DateTime next})> skipRecurringRuleOccurrence(
    int ruleId,
  ) => transaction(() async {
    final rule = await (select(
      recurringRules,
    )..where((r) => r.id.equals(ruleId))).getSingle();
    final next = nextOccurrence(
      rule.frequency,
      rule.nextDueDate,
      dayOfMonth: rule.dayOfMonth,
      monthOfYear: rule.monthOfYear,
      every: rule.repeatEvery,
    );
    await (update(recurringRules)..where((r) => r.id.equals(ruleId))).write(
      RecurringRulesCompanion(nextDueDate: Value(next)),
    );
    return (skipped: rule.nextDueDate, next: next);
  });

  /// Undoes [skipRecurringRuleOccurrence]: puts [skipped] back as the next
  /// date — but only while the rule still sits on [next], the date the skip
  /// moved it to. If anything has moved it since (it posted, was paid early,
  /// was edited) the undo would rewind real history, so it does nothing and
  /// returns false.
  Future<bool> unskipRecurringRuleOccurrence(
    int ruleId, {
    required DateTime skipped,
    required DateTime next,
  }) async {
    final changed =
        await (update(recurringRules)
              ..where((r) => r.id.equals(ruleId) & r.nextDueDate.equals(next)))
            .write(RecurringRulesCompanion(nextDueDate: Value(skipped)));
    return changed > 0;
  }

  /// Posts every occurrence of every active rule whose [RecurringRuleRow.nextDueDate]
  /// has arrived, backfilling one occurrence at a time — each with its own
  /// correct historical date — until each rule's schedule is caught up to
  /// today. Safe to call on every app open/resume; a rule with nothing due
  /// costs one query and does nothing further.
  ///
  /// Returns how many transactions were posted, so the caller knows whether
  /// to tell the user anything happened.
  ///
  /// [now] exists so tests can pin "today" instead of racing the wall clock —
  /// real callers never pass it.
  Future<int> runDueRecurringRules({DateTime? now}) {
    // One run at a time (GitHub #203): app start and every resume each call
    // this, and they overlap easily — back from the notification shade or a
    // file picker mid-run. A run that starts while one is going waits for it.
    final run = _recurringRun.then(
      (_) => _runDueRecurringRules(now: now),
      onError: (_) => _runDueRecurringRules(now: now),
    );
    _recurringRun = run.then<void>((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _recurringRun = Future<void>.value();

  /// Whether [mode]'s saving [rule] has nothing left to do on [date]: the
  /// trip has begun, or its goal is full.
  Future<bool> _tripSavingDone(
    ModeRow mode,
    RecurringRuleRow rule,
    DateTime date,
  ) async {
    if (mode.startDate != null && !date.isBefore(mode.startDate!)) return true;
    final goalId = rule.toAccountId;
    if (goalId == null) return false;
    final goal = await (select(
      accounts,
    )..where((a) => a.id.equals(goalId))).getSingleOrNull();
    final detail = await (select(
      goalDetails,
    )..where((g) => g.accountId.equals(goalId))).getSingleOrNull();
    return goal != null &&
        detail != null &&
        goal.currentBalance.paise >= detail.targetAmount.paise;
  }

  Future<int> _runDueRecurringRules({DateTime? now}) async {
    final today = now ?? DateTime.now();
    final endOfToday = DateTime(today.year, today.month, today.day, 23, 59, 59);
    final due =
        await (select(recurringRules)..where(
              (r) =>
                  r.isActive.equals(true) &
                  r.nextDueDate.isSmallerOrEqualValue(endOfToday),
            ))
            .get();
    if (due.isEmpty) return 0;

    var posted = 0;
    for (final listed in due) {
      try {
        final ruleTagIds = (await tagIdsForRecurringRule(listed.id)).toSet();
        await transaction(() async {
          // Read again inside the transaction (GitHub #203): the list above
          // is a snapshot, and a Pay now — or another run — may have posted
          // this occurrence and moved the date on since. Posting from the
          // snapshot paid it twice.
          final rule = await (select(
            recurringRules,
          )..where((r) => r.id.equals(listed.id))).getSingleOrNull();
          if (rule == null ||
              !rule.isActive ||
              rule.nextDueDate.isAfter(endOfToday)) {
            return;
          }
          var next = rule.nextDueDate;
          // A promo can run out mid-backfill (e.g. two missed months catch up
          // in one run, straddling the last promo occurrence) — tracked
          // locally so the switch back to [rule.amount] takes effect on the
          // very next iteration, not just on the following call.
          var promoAmount = rule.promoAmount;
          var promoLeft = rule.promoOccurrencesLeft;
          var loanCleared = false;
          // Saving for a trip ends with it: nothing more once the goal is
          // full or the trip's start date has come.
          final savingFor =
              await (select(modes)
                    ..where((m) => m.savingRuleId.equals(rule.id))
                    ..limit(1))
                  .getSingleOrNull();
          var savingDone = false;
          while (!next.isAfter(endOfToday)) {
            if (savingFor != null &&
                await _tripSavingDone(savingFor, rule, next)) {
              savingDone = true;
              break;
            }
            final result = await _postRecurringOccurrence(
              rule,
              date: next,
              promoAmount: promoAmount,
              promoLeft: promoLeft,
              tagIds: ruleTagIds,
            );
            promoAmount = result.promoAmount;
            promoLeft = result.promoLeft;
            if (result.posted) posted++;
            if (result.loanCleared) {
              loanCleared = true;
              break;
            }
            // Posted or not — a card bill already paid posts nothing — the
            // date is done with.
            next = nextOccurrence(
              rule.frequency,
              next,
              dayOfMonth: rule.dayOfMonth,
              monthOfYear: rule.monthOfYear,
              every: rule.repeatEvery,
            );
          }
          await (update(
            recurringRules,
          )..where((r) => r.id.equals(rule.id))).write(
            RecurringRulesCompanion(
              nextDueDate: Value(next),
              promoAmount: Value(promoAmount),
              promoOccurrencesLeft: Value(promoLeft),
              // A paid-off loan's EMI rule pauses itself rather than
              // overpaying the loan every month from here on.
              isActive: loanCleared || savingDone
                  ? const Value(false)
                  : const Value.absent(),
            ),
          );
        });
      } catch (_) {
        // One rule that can no longer post (its account stopped being
        // spendable, etc.) must not block every other rule due today — this
        // runs unguarded on every app open/resume.
      }
    }
    return posted;
  }

  // ── Message auto-capture ──────────────────────────────────────────────────

  /// UPI commonly fires **two** messages for one payment (bank + app). Without
  /// this window every UPI spend would be booked twice.
  static const _nearDuplicateWindow = Duration(minutes: 5);

  /// Identity of the exact same message, so re-scanning the inbox is idempotent.
  static String dedupeKeyFor(RawMessage m) {
    final minute = DateTime(
      m.receivedAt.year,
      m.receivedAt.month,
      m.receivedAt.day,
      m.receivedAt.hour,
      m.receivedAt.minute,
    );
    final body = m.body.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
    return '${m.sender.toUpperCase()}|${minute.toIso8601String()}|${body.hashCode}';
  }

  /// True whenever a [PersonEntries] row is the one that posted this
  /// transaction — a `personOut`/`personIn` movement always is, and so is a
  /// repayment marked to count as income (see [addPersonEntry]), even though
  /// its own [TransactionRow.type] reads as ordinary [TxType.income]. Editing
  /// either directly here would desync the person's ledger from the money.
  Future<bool> isPersonLinkedTransaction(int transactionId) async {
    final owner = await (select(
      personEntries,
    )..where((e) => e.transactionId.equals(transactionId))).getSingleOrNull();
    return owner != null;
  }

  Future<TransactionRow?> transactionById(int id) =>
      (select(transactions)..where((t) => t.id.equals(id))).getSingleOrNull();

  Stream<TransactionRow?> watchTransaction(int id) =>
      (select(transactions)..where((t) => t.id.equals(id))).watchSingleOrNull();

  Stream<AccountRow?> watchAccount(int id) =>
      (select(accounts)..where((a) => a.id.equals(id))).watchSingleOrNull();

  Future<PendingTxnRow?> pendingById(int id) =>
      (select(pendingTxns)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<CategoryRow?> categoryById(int id) =>
      (select(categories)..where((c) => c.id.equals(id))).getSingleOrNull();

  Future<AccountRow?> accountByLast4(String last4) =>
      (select(accounts)
            ..where((a) => a.last4.equals(last4) & a.isArchived.equals(false))
            ..limit(1))
          .getSingleOrNull();

  /// A second message describing the same payment.
  Future<bool> _isNearDuplicate(ParsedMessage p, DateTime at) async {
    final from = at.subtract(_nearDuplicateWindow);
    final to = at.add(_nearDuplicateWindow);

    final rows =
        await (select(pendingTxns)..where(
              (t) =>
                  t.receivedAt.isBetweenValues(from, to) &
                  t.status.equalsValue(PendingStatus.dismissed).not(),
            ))
            .get();

    for (final r in rows) {
      if (r.parsedAmount != p.amount) continue;
      if (r.parsedDirection != p.direction) continue;

      // A matching reference is conclusive.
      if (p.reference != null && r.parsedRef == p.reference) return true;

      // Same amount, same direction, same account, minutes apart.
      if (r.parsedAccountHint == p.accountHint) return true;

      // One payment, two senders: the bank names the account, the UPI wallet
      // (PhonePe/GPay) usually names neither an account nor the same reference.
      // Treat an amount+direction match where either side lacks an account as a
      // suspected duplicate. It is only *flagged*, never dropped — the card
      // still appears in the inbox with a "Not a duplicate" action, and a
      // flagged card can never be auto-approved.
      if (p.accountHint == null || r.parsedAccountHint == null) return true;
    }
    return false;
  }

  /// Store a parsed message as a review card. Returns the row id, or `null`
  /// when the exact message was already ingested (idempotent re-scan).
  ///
  /// [sourceImagePath] is set only for a shared screenshot (see
  /// `MessageSourceKind.screenshot`) — the caller has already copied it into
  /// permanent app storage, so a `null` return here (exact duplicate) means
  /// the caller is responsible for deleting that now-orphaned copy.
  Future<int?> ingestMessage(
    RawMessage msg,
    ParsedMessage parsed, {
    String? sourceImagePath,
  }) {
    return transaction(() async {
      final key = dedupeKeyFor(msg);
      final seen = await (select(
        pendingTxns,
      )..where((t) => t.dedupeKey.equals(key))).getSingleOrNull();
      if (seen != null) return null;

      final matched = parsed.accountHint == null
          ? null
          : await accountByLast4(parsed.accountHint!);

      final duplicate = await _isNearDuplicate(parsed, msg.receivedAt);

      return into(pendingTxns).insert(
        PendingTxnsCompanion.insert(
          source: msg.source,
          rawBody: msg.body,
          sender: msg.sender,
          receivedAt: msg.receivedAt,
          dedupeKey: key,
          parsedAmount: Value(parsed.amount),
          parsedDirection: Value(parsed.direction),
          parsedAccountHint: Value(parsed.accountHint),
          parsedMerchant: Value(parsed.merchant),
          parsedRef: Value(parsed.reference),
          parsedBalance: Value(parsed.availableBalance),
          confidence: Value(parsed.confidence),
          matchedAccountId: Value(matched?.id),
          sourceImagePath: Value(sourceImagePath),
          status: Value(
            duplicate ? PendingStatus.duplicate : PendingStatus.pending,
          ),
        ),
      );
    });
  }

  static TxType txTypeFor(TxDirection d) =>
      d == TxDirection.debit ? TxType.expense : TxType.income;

  /// Post a reviewed card to the ledger.
  ///
  /// [autoFilled] marks it as machine-decided so the card still shows the user
  /// what happened, with an Undo.
  ///
  /// [payee] lets the review sheet post the user's *edited* payee instead of
  /// whatever was auto-extracted — falls back to [PendingTxnRow.parsedMerchant]
  /// when not given (the auto-fill path never overrides it). [learnMerchantRule]
  /// still keys off whichever string actually gets posted, so a corrected OCR
  /// misread is what gets learned, not the misread itself.
  ///
  /// [note] and [date] are what the review sheet was given (GitHub #259). A
  /// null [note] posts the extracted merchant, as auto-fill does; an empty
  /// one posts no note. A null [date] is when the message arrived.
  Future<int> approvePending(
    int pendingId, {
    required int categoryId,
    required int accountId,
    bool autoFilled = false,
    int? appliedRuleId,
    bool learnMerchantRule = false,
    String? payee,
    String? note,
    DateTime? date,
    int? modeId,
  }) {
    return transaction(() async {
      final p = await (select(
        pendingTxns,
      )..where((t) => t.id.equals(pendingId))).getSingle();
      if (p.parsedAmount == null || p.parsedDirection == null) {
        throw ArgumentError(
          tr('This message has no amount or direction to post.'),
        );
      }
      if (p.createdTransactionId != null) {
        throw ArgumentError(tr('This card was already posted.'));
      }

      final resolvedPayee = payee ?? p.parsedMerchant;

      final txId = await addTransaction(
        type: txTypeFor(p.parsedDirection!),
        amount: p.parsedAmount!,
        accountId: accountId,
        categoryId: categoryId,
        date: date ?? p.receivedAt,
        note: switch (note?.trim()) {
          null => p.parsedMerchant,
          '' => null,
          final text => text,
        },
        payee: resolvedPayee,
        imagePath: p.sourceImagePath,
        modeId: modeId,
      );

      await (update(pendingTxns)..where((t) => t.id.equals(pendingId))).write(
        PendingTxnsCompanion(
          status: Value(
            autoFilled ? PendingStatus.autoFilled : PendingStatus.approved,
          ),
          matchedAccountId: Value(accountId),
          createdTransactionId: Value(txId),
          appliedRuleId: Value(appliedRuleId),
        ),
      );

      if (learnMerchantRule && resolvedPayee != null) {
        await upsertMerchantRule(
          pattern: resolvedPayee,
          categoryId: categoryId,
          accountId: accountId,
        );
      }
      return txId;
    });
  }

  /// Undo must **reverse the posted transaction**, not merely hide the card.
  Future<void> undoPending(int pendingId) {
    return transaction(() async {
      final p = await (select(
        pendingTxns,
      )..where((t) => t.id.equals(pendingId))).getSingle();
      final txId = p.createdTransactionId;

      // `deleteTransaction` clears this reference itself, but drop it here too
      // so the card is back to `pending` even if there was nothing to delete.
      await (update(pendingTxns)..where((t) => t.id.equals(pendingId))).write(
        const PendingTxnsCompanion(
          status: Value(PendingStatus.pending),
          createdTransactionId: Value(null),
          appliedRuleId: Value(null),
        ),
      );

      if (txId != null) await deleteTransaction(txId, keep: false);
    });
  }

  Future<void> setPendingStatus(int id, PendingStatus status) =>
      (update(pendingTxns)..where((t) => t.id.equals(id))).write(
        PendingTxnsCompanion(status: Value(status)),
      );

  /// Cards the user should see: awaiting a category, or auto-filled for info.
  Stream<List<PendingTxnRow>> watchPendingCards() =>
      (select(pendingTxns)
            ..where(
              (t) =>
                  t.status.equalsValue(PendingStatus.pending) |
                  t.status.equalsValue(PendingStatus.autoFilled),
            )
            ..orderBy([
              (t) => OrderingTerm(
                expression: t.receivedAt,
                mode: OrderingMode.desc,
              ),
            ]))
          .watch();

  Stream<List<PendingTxnRow>> watchAllPendingTxns() =>
      (select(pendingTxns)..orderBy([
            (t) =>
                OrderingTerm(expression: t.receivedAt, mode: OrderingMode.desc),
          ]))
          .watch();

  // ── OCR corrections ────────────────────────────────────────────────────

  Future<int> addOcrCorrection({
    required String appLabel,
    String? country,
    required String rawOcrText,
    required bool wasCorrect,
    String? extractedAmount,
    String? extractedDirection,
    String? extractedPayee,
    String? extractedReference,
    String? correctedAmount,
    String? correctedDirection,
    String? correctedPayee,
    String? correctedReference,
  }) => into(ocrCorrections).insert(
    OcrCorrectionsCompanion.insert(
      appLabel: appLabel,
      country: Value(country),
      rawOcrText: rawOcrText,
      wasCorrect: wasCorrect,
      extractedAmount: Value(extractedAmount),
      extractedDirection: Value(extractedDirection),
      extractedPayee: Value(extractedPayee),
      extractedReference: Value(extractedReference),
      correctedAmount: Value(correctedAmount),
      correctedDirection: Value(correctedDirection),
      correctedPayee: Value(correctedPayee),
      correctedReference: Value(correctedReference),
    ),
  );

  Stream<List<OcrCorrectionRow>> watchPendingOcrCorrections() =>
      (select(ocrCorrections)
            ..where((t) => t.sentAt.isNull())
            ..orderBy([
              (t) => OrderingTerm(
                expression: t.createdAt,
                mode: OrderingMode.desc,
              ),
            ]))
          .watch();

  Stream<List<OcrCorrectionRow>> watchSentOcrCorrections() =>
      (select(ocrCorrections)
            ..where((t) => t.sentAt.isNotNull())
            ..orderBy([
              (t) =>
                  OrderingTerm(expression: t.sentAt, mode: OrderingMode.desc),
            ]))
          .watch();

  Future<void> markOcrCorrectionsSent(List<int> ids) async {
    if (ids.isEmpty) return;
    await (update(ocrCorrections)..where((t) => t.id.isIn(ids))).write(
      OcrCorrectionsCompanion(sentAt: Value(DateTime.now())),
    );
  }

  Future<void> deleteOcrCorrection(int id) =>
      (delete(ocrCorrections)..where((t) => t.id.equals(id))).go();

  // ── Merchant rules (what Auto-Approve is allowed to fire from) ────────────

  static String _normalizeMerchant(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// The ONLY rule lookup Auto-Approve is allowed to use. **Exact match only.**
  ///
  /// A substring fallback used to live here and it was dangerous: a learned rule
  /// for `OLA` matched `GOLA SNACKS`, so an unrelated purchase was silently
  /// auto-booked under Transport. Auto-Approve promises it never guesses — a
  /// near-miss must fall through to the review inbox, which costs one tap.
  Future<MerchantRuleRow?> findMerchantRule(String? merchant) async {
    if (merchant == null || merchant.trim().isEmpty) return null;
    final needle = _normalizeMerchant(merchant);
    final rows = await select(merchantRules).get();
    for (final r in rows) {
      if (_normalizeMerchant(r.matchPattern) == needle) return r;
    }
    return null;
  }

  /// Fuzzy lookup for *suggesting* a category to the user. Never auto-posts.
  /// Requires a reasonably long pattern so short names can't swallow long ones.
  Future<MerchantRuleRow?> suggestMerchantRule(String? merchant) async {
    final exact = await findMerchantRule(merchant);
    if (exact != null) return exact;
    if (merchant == null) return null;

    final needle = _normalizeMerchant(merchant);
    if (needle.length < 4) return null;

    for (final r in await select(merchantRules).get()) {
      final p = _normalizeMerchant(r.matchPattern);
      if (p.length < 4) continue;
      // Word-boundary containment only: "swiggy" matches "swiggy instamart",
      // but "ola" can never match "gola snacks".
      final boundary = RegExp('\\b${RegExp.escape(p)}\\b');
      if (boundary.hasMatch(needle)) return r;
    }
    return null;
  }

  Future<void> upsertMerchantRule({
    required String pattern,
    required int categoryId,
    int? accountId,
  }) async {
    final existing = await (select(
      merchantRules,
    )..where((r) => r.matchPattern.equals(pattern))).getSingleOrNull();

    if (existing == null) {
      await into(merchantRules).insert(
        MerchantRulesCompanion.insert(
          matchPattern: pattern,
          categoryId: categoryId,
          accountId: Value(accountId),
          hitCount: const Value(1),
        ),
      );
    } else {
      await (update(
        merchantRules,
      )..where((r) => r.id.equals(existing.id))).write(
        MerchantRulesCompanion(
          categoryId: Value(categoryId),
          accountId: Value(accountId),
          hitCount: Value(existing.hitCount + 1),
          // Remembering a capture is what lets it auto-approve — even when
          // the same word was first typed in as a category keyword, which
          // only ever suggests (see [setCategoryKeywords]).
          autoApprove: const Value(true),
        ),
      );
    }
  }

  // ── Category keywords (GitHub #213) ──────────────────────────────────────
  //
  // "supermarket, market, groceries" → Food. A keyword is a merchant rule by
  // another name: the same "this word means this category" mapping message
  // capture learns, so one list serves typed entries, voice add and the
  // review inbox's suggestions, and backups already carry it.

  /// The words that file an entry under [categoryId], as typed.
  Future<List<String>> categoryKeywords(int categoryId) async => [
    for (final r
        in await (select(merchantRules)
              ..where((r) => r.categoryId.equals(categoryId))
              ..orderBy([(r) => OrderingTerm.asc(r.id)]))
            .get())
      r.matchPattern,
  ];

  /// Makes [words] exactly [categoryId]'s keywords: ones no longer listed
  /// go, new ones are added, and a word that belonged to another category
  /// moves here — a word means one category. Added ones never auto-approve
  /// a captured message; they only suggest, until a capture is remembered.
  Future<void> setCategoryKeywords(
    int categoryId,
    Iterable<String> words,
  ) => transaction(() async {
    final wanted = <String>{
      for (final w in words)
        if (normalizeCategoryKeyword(w).isNotEmpty) normalizeCategoryKeyword(w),
    };
    final rules = await select(merchantRules).get();
    for (final r in rules) {
      final word = _normalizeMerchant(r.matchPattern);
      final listed = wanted.contains(word);
      if (r.categoryId == categoryId && !listed) {
        await (delete(merchantRules)..where((x) => x.id.equals(r.id))).go();
      } else if (r.categoryId != categoryId && listed) {
        await (update(merchantRules)..where((x) => x.id.equals(r.id))).write(
          MerchantRulesCompanion(categoryId: Value(categoryId)),
        );
      }
    }
    final known = {for (final r in rules) _normalizeMerchant(r.matchPattern)};
    for (final word in wanted.difference(known)) {
      await into(merchantRules).insert(
        MerchantRulesCompanion.insert(
          matchPattern: word,
          categoryId: categoryId,
          autoApprove: const Value(false),
        ),
      );
    }
  });

  /// A keyword as it's kept and matched: trimmed, lower-case, single-spaced,
  /// at most 40 characters.
  static String normalizeCategoryKeyword(String word) {
    final w = _normalizeMerchant(word);
    return w.length > 40 ? w.substring(0, 40).trim() : w;
  }

  Stream<List<MerchantRuleRow>> watchMerchantRules() =>
      select(merchantRules).watch();

  Future<void> deleteMerchantRule(int id) =>
      (delete(merchantRules)..where((r) => r.id.equals(id))).go();

  Stream<List<SenderRuleRow>> watchSenderRules() => select(senderRules).watch();

  /// Switching a sender on also rewinds the scan ([restartMessageScan]),
  /// so its recent messages are read too.
  Future<void> setSenderRuleEnabled(int id, bool enabled) async {
    await (update(senderRules)..where((r) => r.id.equals(id))).write(
      SenderRulesCompanion(enabled: Value(enabled)),
    );
    if (enabled) await restartMessageScan();
  }

  /// Tracks a bank sender: [pattern] is a sender code (`FEDBNK`, see
  /// `normalizeSenderPattern`). Returns its row id — an existing rule for
  /// the same code is switched on and renamed instead of duplicated.
  Future<int> addSenderRule(String pattern, String bankName) async {
    final code = normalizeSenderPattern(pattern);
    if (code == null) {
      throw ArgumentError(tr('Enter the sender ID, like AX-FEDBNK-S'));
    }
    final name = bankName.trim().isEmpty ? code : bankName.trim();
    final existing = await (select(
      senderRules,
    )..where((r) => r.senderPattern.equals(code))).getSingleOrNull();
    final int id;
    if (existing != null) {
      await (update(senderRules)..where((r) => r.id.equals(existing.id))).write(
        SenderRulesCompanion(bankName: Value(name), enabled: const Value(true)),
      );
      id = existing.id;
    } else {
      id = await into(senderRules).insert(
        SenderRulesCompanion.insert(senderPattern: code, bankName: name),
      );
    }
    await restartMessageScan();
    return id;
  }

  Future<void> deleteSenderRule(int id) =>
      (delete(senderRules)..where((r) => r.id.equals(id))).go();

  /// The next scan starts over from `CaptureService.firstScanWindow` ago.
  /// Harmless to repeat: a message already read has a card (its
  /// `dedupeKey`), so it's never queued twice.
  Future<void> restartMessageScan() => update(
    settings,
  ).write(const SettingsCompanion(lastMessageScanAt: Value(null)));

  /// Which of [messages] already have a capture card, by
  /// [dedupeKeyFor] → the card's status.
  Future<Map<String, PendingStatus>> captureStatusOf(
    List<RawMessage> messages,
  ) async {
    if (messages.isEmpty) return const {};
    final keys = {for (final m in messages) dedupeKeyFor(m)};
    final rows = await (select(
      pendingTxns,
    )..where((t) => t.dedupeKey.isIn(keys))).get();
    return {for (final r in rows) r.dedupeKey: r.status};
  }

  // ── Settings for capture ─────────────────────────────────────────────────

  Future<void> setMessageCaptureEnabled(bool enabled) => update(
    settings,
  ).write(SettingsCompanion(messageCaptureEnabled: Value(enabled)));

  Future<void> setAutoApprove(bool enabled) =>
      update(settings).write(SettingsCompanion(autoApprove: Value(enabled)));

  Future<void> setNotificationsEnabled(bool enabled) => update(
    settings,
  ).write(SettingsCompanion(notificationsEnabled: Value(enabled)));

  Future<void> setShareDuesWithPlanr(bool on) =>
      update(settings).write(SettingsCompanion(shareDuesWithPlanr: Value(on)));

  Future<void> setNotificationQuickAddEnabled(bool enabled) => update(
    settings,
  ).write(SettingsCompanion(notificationQuickAddEnabled: Value(enabled)));

  Future<void> setNotificationSummaryEnabled(bool enabled) => update(
    settings,
  ).write(SettingsCompanion(notificationSummaryEnabled: Value(enabled)));

  /// Null clears back to "use the first account" — see
  /// [resolveQuickAddAccountId].
  Future<void> setQuickAddAccount(int? accountId) => update(
    settings,
  ).write(SettingsCompanion(quickAddAccountId: Value(accountId)));

  /// [Settings.quickAddAccountId] if it still names a real, non-archived,
  /// balance-holding account, else the first such account by sort order
  /// (typically Cash, since every fresh install seeds one). Null only when
  /// every account has been archived — nothing left to post to.
  Future<int?> resolveQuickAddAccountId() async {
    final chosen = (await getSettings()).quickAddAccountId;
    final candidates = await watchBalanceHoldingAccounts().first;
    if (chosen != null && candidates.any((a) => a.id == chosen)) {
      return chosen;
    }
    return candidates.isEmpty ? null : candidates.first.id;
  }

  Future<void> setLastMessageScanAt(DateTime at) =>
      update(settings).write(SettingsCompanion(lastMessageScanAt: Value(at)));

  /// [name] must be a `ThemeChoice.storageName`. Unknown values are tolerated on read,
  /// so a bad write degrades to the default rather than bricking the app.
  Future<void> setThemeName(String name) =>
      update(settings).write(SettingsCompanion(themeName: Value(name)));

  /// An ISO 4217 code. An unknown code degrades to the default on read
  /// ([currencyForCode]), so a bad write can never brick the app.
  Future<void> setCurrencyCode(String code) =>
      update(settings).write(SettingsCompanion(currencyCode: Value(code)));

  Future<void> setShowCurrencySymbol(bool show) => update(
    settings,
  ).write(SettingsCompanion(showCurrencySymbol: Value(show)));

  Future<void> setShowRunningBalance(bool show) => update(
    settings,
  ).write(SettingsCompanion(showRunningBalance: Value(show)));

  Future<void> setShareFormat(ShareFormat format) =>
      update(settings).write(SettingsCompanion(shareFormat: Value(format)));

  /// Which day of the month Dashboard/Budgets/Stats treat as the start of a
  /// "month" — 1 for an ordinary calendar month, or a payday-anchored cycle
  /// otherwise (e.g. 15 for a 15th-to-14th cycle). Any day up to the 31st,
  /// which a shorter month starts on its last day instead, or
  /// [kLastWorkingDay] (GitHub #182) — see [budgetCycleStart].
  Future<void> setBudgetStartDay(int day) {
    if (day < kLastWorkingDay || day > 31) {
      throw ArgumentError(tr('Pick a day between 1 and 31.'));
    }
    return update(
      settings,
    ).write(SettingsCompanion(budgetStartDay: Value(day)));
  }

  Future<void> setCountRepaymentsAsIncome(bool value) => update(
    settings,
  ).write(SettingsCompanion(countRepaymentsAsIncome: Value(value)));

  Future<void> setMyUpiId(String? value) =>
      update(settings).write(SettingsCompanion(myUpiId: Value(value)));

  Future<void> setMyUpiName(String? value) =>
      update(settings).write(SettingsCompanion(myUpiName: Value(value)));

  Future<void> setMyPaypal(String? value) =>
      update(settings).write(SettingsCompanion(myPaypal: Value(value)));

  Future<void> setMyVenmo(String? value) =>
      update(settings).write(SettingsCompanion(myVenmo: Value(value)));

  Future<void> setMyCashapp(String? value) =>
      update(settings).write(SettingsCompanion(myCashapp: Value(value)));

  Future<void> setMyRevolut(String? value) =>
      update(settings).write(SettingsCompanion(myRevolut: Value(value)));

  Future<void> setUpiEnabled(bool value) =>
      update(settings).write(SettingsCompanion(upiEnabled: Value(value)));

  Future<void> setPaypalEnabled(bool value) =>
      update(settings).write(SettingsCompanion(paypalEnabled: Value(value)));

  Future<void> setVenmoEnabled(bool value) =>
      update(settings).write(SettingsCompanion(venmoEnabled: Value(value)));

  Future<void> setCashappEnabled(bool value) =>
      update(settings).write(SettingsCompanion(cashappEnabled: Value(value)));

  Future<void> setRevolutEnabled(bool value) =>
      update(settings).write(SettingsCompanion(revolutEnabled: Value(value)));

  Future<void> setUssdPayEnabled(bool value) =>
      update(settings).write(SettingsCompanion(ussdPayEnabled: Value(value)));

  Future<void> setLockScreenStyle(LockScreenStyle style) =>
      update(settings).write(SettingsCompanion(lockScreenStyle: Value(style)));

  Future<void> setMoreScreenViewMode(MoreScreenViewMode mode) => update(
    settings,
  ).write(SettingsCompanion(moreScreenViewMode: Value(mode)));

  Future<void> setModesViewMode(ModesViewMode mode) =>
      update(settings).write(SettingsCompanion(modesViewMode: Value(mode)));

  /// Every first-use hint there is (GitHub #257) — what [FirstUseHint.id]
  /// is set to on each screen.
  static const firstUseHintIds = [
    'dashboard',
    'add',
    'transactions',
    'stats',
    'calendar',
  ];

  /// A first-use hint dismissed for good (GitHub #257) — see
  /// [Settings.seenHints].
  Future<void> markHintSeen(String id) => transaction(() async {
    final current = await getSettings();
    final seen = {
      for (final h in current.seenHints.split(','))
        if (h.isNotEmpty) h,
      id,
    };
    await update(
      settings,
    ).write(SettingsCompanion(seenHints: Value(seen.join(','))));
  });

  /// Every first-use hint shows again, once each.
  Future<void> showHintsAgain() =>
      update(settings).write(const SettingsCompanion(seenHints: Value('')));

  /// Turning Ready to Assign on is meant to be the only step — GitHub #100
  /// asked that every account join the shared pool at once rather than
  /// needing its own trip to Account Detail's on-budget toggle; users opt
  /// individual accounts back out from there afterward. Turning it off
  /// leaves every account's [Accounts.envelopeMode] flag as-is (nothing
  /// reads it while RTA is off), so turning it back on re-enrolls everyone
  /// anyway per the branch below — no data is lost either direction.
  Future<void> setRtaEnabled(bool enabled) => transaction(() async {
    await update(settings).write(SettingsCompanion(rtaEnabled: Value(enabled)));
    if (enabled) {
      await update(
        accounts,
      ).write(const AccountsCompanion(envelopeMode: Value(true)));
    }
  });

  // ── Passcode ──────────────────────────────────────────────────────────────

  /// [pin].length is trusted as-is — the entry screen is what enforces 4-6
  /// digits (see GitHub #18). A *fresh* passcode (none set before) also
  /// turns [Settings.pinUnlockEnabled] on and makes it the method the lock
  /// screen shows first (GitHub #104) — the same "saving a setup flow
  /// activates it" rule [setupTotp] and [setMasterPhrase] follow. Changing
  /// an already-set passcode leaves both untouched — that's the "manage
  /// this credential independently of which methods are active" case the
  /// design doc calls out.
  ///
  /// A duress PIN (GitHub #245) must stay the real PIN's length, so a new
  /// length turns it off; the lock screen would otherwise give it away by
  /// taking a different number of digits. Returns false, changing nothing,
  /// when [pin] is the duress PIN itself.
  Future<bool> setPasscode(String pin) async {
    final row = await getSettings();
    if (await verifyDuressPin(pin)) return false;
    final isFreshSetup = row.passcodeHash == null;
    final salt = Passcode.generateSalt();
    final lengthChanged =
        row.passcodeLength != null && row.passcodeLength != pin.length;
    await update(settings).write(
      SettingsCompanion(
        passcodeHash: Value(Passcode.hash(pin, salt)),
        passcodeSalt: Value(salt),
        passcodeLength: Value(pin.length),
        duressPinHash: lengthChanged
            ? const Value(null)
            : const Value.absent(),
        duressPinSalt: lengthChanged
            ? const Value(null)
            : const Value.absent(),
        pinUnlockEnabled: isFreshSetup
            ? const Value(true)
            : const Value.absent(),
        unlockMethod: isFreshSetup
            ? const Value(UnlockMethod.pin)
            : const Value.absent(),
      ),
    );
    return true;
  }

  /// Clears the passcode and, since they're meaningless without one, both
  /// biometric unlock and the PIN's own on/off toggle. If PIN was the method
  /// the lock screen was showing first, repoints that at whichever other
  /// method is still ready (any OR'd toggle left on with its own credential
  /// configured) — never left pointed at a credential that no longer exists.
  Future<void> clearPasscode() async {
    final row = await getSettings();
    await update(settings).write(
      SettingsCompanion(
        passcodeHash: const Value(null),
        passcodeSalt: const Value(null),
        passcodeLength: const Value(null),
        // A duress PIN is typed where the PIN is: without one, it's gone too.
        duressPinHash: const Value(null),
        duressPinSalt: const Value(null),
        biometricEnabled: const Value(false),
        pinUnlockEnabled: const Value(false),
        unlockMethod: row.unlockMethod == UnlockMethod.pin
            ? Value(_nextShownMethod(row, excluding: UnlockMethod.pin))
            : const Value.absent(),
      ),
    );
  }

  Future<bool> verifyPasscode(String pin) async {
    final row = await getSettings();
    final hash = row.passcodeHash;
    final salt = row.passcodeSalt;
    if (hash == null || salt == null) return false;
    return Passcode.verify(pin, salt, hash);
  }

  // ── Duress PIN (GitHub #245) ─────────────────────────────────────────────

  /// Sets (or changes) the duress PIN. Refused — false, nothing changed —
  /// with no real PIN, at a different length from it, or equal to it.
  Future<bool> setDuressPin(String pin) async {
    final row = await getSettings();
    if (row.passcodeHash == null || row.passcodeLength != pin.length) {
      return false;
    }
    if (await verifyPasscode(pin)) return false;
    final salt = Passcode.generateSalt();
    await update(settings).write(
      SettingsCompanion(
        duressPinHash: Value(Passcode.hash(pin, salt)),
        duressPinSalt: Value(salt),
      ),
    );
    return true;
  }

  Future<void> clearDuressPin() => update(settings).write(
    const SettingsCompanion(
      duressPinHash: Value(null),
      duressPinSalt: Value(null),
    ),
  );

  Future<bool> verifyDuressPin(String pin) async {
    final row = await getSettings();
    final hash = row.duressPinHash;
    final salt = row.duressPinSalt;
    if (hash == null || salt == null) return false;
    return Passcode.verify(pin, salt, hash);
  }

  Future<void> setDuressAction(DuressAction action) => update(
    settings,
  ).write(SettingsCompanion(duressAction: Value(action)));

  /// A no-op when no passcode is set — see the doc on [Settings.biometricEnabled].
  Future<void> setBiometricEnabled(bool value) async {
    if (value && (await getSettings()).passcodeHash == null) return;
    await update(
      settings,
    ).write(SettingsCompanion(biometricEnabled: Value(value)));
  }

  /// See [Settings.backupIncludesReceipts] (GitHub #233).
  Future<void> setBackupIncludesReceipts(bool value) => update(
    settings,
  ).write(SettingsCompanion(backupIncludesReceipts: Value(value)));

  Future<void> setPreventScreenshots(bool value) => update(
    settings,
  ).write(SettingsCompanion(preventScreenshots: Value(value)));

  Future<void> setScreenshotReminderEnabled(bool value) => update(
    settings,
  ).write(SettingsCompanion(screenshotReminderEnabled: Value(value)));

  Future<void> setLockScreenScreenshotShortcut(bool value) => update(
    settings,
  ).write(SettingsCompanion(lockScreenScreenshotShortcut: Value(value)));

  /// A no-op when nothing actually locks the app right now — a timeout
  /// means nothing without a lock to defer. Applies to whichever method is
  /// active (GitHub #104), not just a PIN — the same backgrounding timeout
  /// governs a master-phrase-primary or TOTP-primary setup too.
  Future<void> setPinTimeoutMinutes(int minutes) async {
    if (!hasUnlockCredential(await getSettings())) return;
    await update(
      settings,
    ).write(SettingsCompanion(pinTimeoutMinutes: Value(minutes)));
  }

  // ── Master recovery phrase (GitHub #74) ─────────────────────────────────

  /// [words] is trusted as-is — the setup screen is what enforces the word
  /// count and that they came from [RecoveryWords.wordlist]. Only ever called
  /// for a fresh setup (the Settings UI offers no "change phrase" while one
  /// is already set — just set-up-once/turn-off), so unlike [setPasscode]
  /// this unconditionally turns [Settings.masterPhraseUnlockEnabled] on and
  /// makes it the method the lock screen shows first (GitHub #104), same as
  /// [setupTotp].
  Future<void> setMasterPhrase(List<String> words) {
    final salt = Passcode.generateSalt();
    return update(settings).write(
      SettingsCompanion(
        masterPhraseHash: Value(Passcode.hash(words.join(' '), salt)),
        masterPhraseSalt: Value(salt),
        masterPhraseUnlockEnabled: const Value(true),
        unlockMethod: const Value(UnlockMethod.masterPhrase),
      ),
    );
  }

  /// Clears the phrase, its on/off toggle, and resets the attempt counter —
  /// otherwise a device already past the threshold would stay locked out
  /// with no phrase left to fall back to. If the phrase was the method the
  /// lock screen was showing first, repoints that at whichever other method
  /// is still ready — same "never left pointed at a credential that no
  /// longer exists" rule [clearPasscode] follows.
  Future<void> clearMasterPhrase() async {
    final row = await getSettings();
    await update(settings).write(
      SettingsCompanion(
        masterPhraseHash: const Value(null),
        masterPhraseSalt: const Value(null),
        masterPhraseUnlockEnabled: const Value(false),
        failedPasscodeAttempts: const Value(0),
        unlockMethod: row.unlockMethod == UnlockMethod.masterPhrase
            ? Value(_nextShownMethod(row, excluding: UnlockMethod.masterPhrase))
            : const Value.absent(),
      ),
    );
  }

  Future<bool> verifyMasterPhrase(List<String> words) async {
    final row = await getSettings();
    final hash = row.masterPhraseHash;
    final salt = row.masterPhraseSalt;
    if (hash == null || salt == null) return false;
    return Passcode.verify(words.join(' '), salt, hash);
  }

  // ── Unlock methods (GitHub #104 → independent on/off toggles) ──────────

  /// Which ready method (see `readyUnlockMethods`) [clearPasscode] /
  /// [clearMasterPhrase] / [clearTotp] repoint [Settings.unlockMethod] at
  /// once the one it was pointing at stops being ready — [excluding] itself,
  /// since [row] is read *before* the clear that's about to happen. Falls
  /// back to `pin` (a harmless, inert default — [hasUnlockCredential] never
  /// reads this column) on the rare path where nothing else is ready either.
  UnlockMethod _nextShownMethod(
    SettingRow row, {
    required UnlockMethod excluding,
  }) => readyUnlockMethods(
    row,
  ).firstWhere((m) => m != excluding, orElse: () => UnlockMethod.pin);

  /// Turns [method] on or off as one of possibly several OR'd unlock
  /// methods. Turning on a method with no credential configured yet is a
  /// no-op here — the caller (Settings) is expected to route to that
  /// method's own setup flow instead, whose own save (`setPasscode`/
  /// `setupTotp`/`setMasterPhrase`) turns the toggle on as part of
  /// activating it. Turning off the last remaining ready method is refused
  /// (returns `false`) so the toggles alone can never leave the app with no
  /// way back in — deleting a credential outright (`clearPasscode`/
  /// `clearMasterPhrase`/`clearTotp`) is a separate, deliberate action that
  /// can still zero everything out.
  Future<bool> setUnlockMethodEnabled(UnlockMethod method, bool enabled) async {
    final row = await getSettings();
    if (!enabled &&
        isUnlockMethodReady(row, method) &&
        readyUnlockMethods(row).length <= 1) {
      return false;
    }
    await update(settings).write(switch (method) {
      UnlockMethod.pin => SettingsCompanion(pinUnlockEnabled: Value(enabled)),
      UnlockMethod.masterPhrase => SettingsCompanion(
        masterPhraseUnlockEnabled: Value(enabled),
      ),
      UnlockMethod.totp => SettingsCompanion(totpUnlockEnabled: Value(enabled)),
      UnlockMethod.keyFile => SettingsCompanion(
        keyFileUnlockEnabled: Value(enabled),
      ),
    });
    if (!enabled && row.unlockMethod == method) {
      await update(settings).write(
        SettingsCompanion(
          unlockMethod: Value(_nextShownMethod(row, excluding: method)),
        ),
      );
    }
    return true;
  }

  /// Which method the lock screen shows first, when more than one is ready —
  /// "try another method" persists the switch here so it's remembered next
  /// time the app locks, the same way a successful unlock with a
  /// newly-picked method does.
  Future<void> setPreferredUnlockMethod(UnlockMethod method) =>
      update(settings).write(SettingsCompanion(unlockMethod: Value(method)));

  /// Saves a newly-confirmed TOTP secret, turns its toggle on, and makes it
  /// the method the lock screen shows first in one step — mirrors how
  /// setting a PIN or a phrase for the first time is immediately usable,
  /// with no separate "activate" step.
  Future<void> setupTotp(String secret) => update(settings).write(
    SettingsCompanion(
      totpSecret: Value(secret),
      totpUnlockEnabled: const Value(true),
      unlockMethod: const Value(UnlockMethod.totp),
    ),
  );

  /// Clears the TOTP secret and its on/off toggle. If it was the method the
  /// lock screen was showing first, repoints that at whichever other method
  /// is still ready — same rule [clearPasscode]/[clearMasterPhrase] follow.
  Future<void> clearTotp() async {
    final row = await getSettings();
    await update(settings).write(
      SettingsCompanion(
        totpSecret: const Value(null),
        totpUnlockEnabled: const Value(false),
        unlockMethod: row.unlockMethod == UnlockMethod.totp
            ? Value(_nextShownMethod(row, excluding: UnlockMethod.totp))
            : const Value.absent(),
      ),
    );
  }

  // ── Key file (GitHub #242) ──────────────────────────────────────────────

  /// Whether a key file may be set up: only beside another way in that is
  /// already ready, so a lost file never locks anyone out of their data.
  Future<bool> canSetUpKeyFile() async => readyUnlockMethods(
    await getSettings(),
  ).any((m) => m != UnlockMethod.keyFile);

  /// Saves [verifier] (`KeyFile.verifier`, with [salt]) as the key file and
  /// turns key-file unlock on. Refused — false — while no other method is
  /// ready; see [canSetUpKeyFile].
  Future<bool> setupKeyFile({
    required String verifier,
    required String salt,
  }) async {
    if (!await canSetUpKeyFile()) return false;
    await update(settings).write(
      SettingsCompanion(
        keyFileHash: Value(verifier),
        keyFileSalt: Value(salt),
        keyFileUnlockEnabled: const Value(true),
      ),
    );
    return true;
  }

  /// Forgets the key file, and repoints the lock screen if it was showing
  /// it — the same rule [clearTotp] follows.
  Future<void> clearKeyFile() async {
    final row = await getSettings();
    await update(settings).write(
      SettingsCompanion(
        keyFileHash: const Value(null),
        keyFileSalt: const Value(null),
        keyFileUnlockEnabled: const Value(false),
        unlockMethod: row.unlockMethod == UnlockMethod.keyFile
            ? Value(_nextShownMethod(row, excluding: UnlockMethod.keyFile))
            : const Value.absent(),
      ),
    );
  }

  Future<bool> verifyTotp(String code) async {
    final secret = (await getSettings()).totpSecret;
    if (secret == null) return false;
    return Totp.verify(secret, code);
  }

  /// A no-op when no master phrase is set — same guard as
  /// [setPinTimeoutMinutes]; a threshold means nothing without a phrase to
  /// fall back to.
  Future<void> setMasterPhraseAttemptThreshold(int attempts) async {
    if ((await getSettings()).masterPhraseHash == null) return;
    await update(
      settings,
    ).write(SettingsCompanion(masterPhraseAttemptThreshold: Value(attempts)));
  }

  /// Increments the persisted wrong-PIN counter and returns the new count —
  /// the lock screen compares it against [Settings.masterPhraseAttemptThreshold]
  /// to decide whether to switch out of PIN entry.
  Future<int> recordFailedPasscodeAttempt() async {
    final next = (await getSettings()).failedPasscodeAttempts + 1;
    await update(
      settings,
    ).write(SettingsCompanion(failedPasscodeAttempts: Value(next)));
    return next;
  }

  Future<void> resetFailedPasscodeAttempts() => update(
    settings,
  ).write(const SettingsCompanion(failedPasscodeAttempts: Value(0)));

  /// The top bar's own buttons, left to right — ids from `TopBarButton`;
  /// null puts back the built-in set. At most [kTopBarMaxButtons], each once.
  Future<void> setTopBarButtons(List<String>? ids) async {
    if (ids != null) {
      final known = {for (final b in TopBarButton.values) b.name};
      if (ids.length > kTopBarMaxButtons ||
          ids.toSet().length != ids.length ||
          !ids.every(known.contains)) {
        throw ArgumentError(tr('Unknown top bar button.'));
      }
    }
    await update(
      settings,
    ).write(SettingsCompanion(topBarButtons: Value(ids?.join(','))));
  }

  /// What swiping a transaction does each way (GitHub #243); null puts back
  /// the built-in pair.
  Future<void> setTxSwipeActions(TxSwipeActions? actions) =>
      update(settings).write(
        SettingsCompanion(
          txSwipeActions: Value(
            actions == null ? null : storeTxSwipeActions(actions),
          ),
        ),
      );

  Future<void> setHideAmounts(bool value) =>
      update(settings).write(SettingsCompanion(hideAmounts: Value(value)));

  /// Records that contacts access has been asked for — see
  /// [Settings.contactsPermissionAsked].
  Future<void> markContactsPermissionAsked() => update(
    settings,
  ).write(const SettingsCompanion(contactsPermissionAsked: Value(true)));

  /// Switches the active tier — see [AppMode]. Purely a UI/nav gate; never
  /// touches budgets, allocations, or any other data, so there is nothing
  /// to migrate or reconcile on a switch in either direction.
  Future<void> setAppMode(AppMode mode) =>
      update(settings).write(SettingsCompanion(appMode: Value(mode)));

  // ── Custom currencies ────────────────────────────────────────────────────

  Stream<List<CustomCurrencyRow>> watchCustomCurrencies() => (select(
    customCurrencies,
  )..orderBy([(c) => OrderingTerm(expression: c.name)])).watch();

  /// Points [currencyForCode] at the table's current rows.
  Future<void> _refreshCustomCurrencies() async {
    final rows = await (select(
      customCurrencies,
    )..orderBy([(c) => OrderingTerm(expression: c.name)])).get();
    setCustomCurrencyList([
      for (final r in rows)
        Currency(r.code, r.symbol, r.name, decimalDigits: r.decimalDigits),
    ]);
  }

  /// Checks a custom currency's fields, throwing a user-facing
  /// [ArgumentError]. Returns them trimmed.
  ({String symbol, String name}) _checkCustomCurrency({
    required String symbol,
    required String name,
    required int decimalDigits,
  }) {
    final s = symbol.trim();
    final n = name.trim();
    if (s.isEmpty) throw ArgumentError(tr('Give it a symbol, like ¤ or Tk.'));
    if (s.length > 8) {
      throw ArgumentError(tr('Keep the symbol to 8 characters.'));
    }
    if (n.isEmpty) throw ArgumentError(tr('Give it a name.'));
    if (n.length > 40) {
      throw ArgumentError(tr('Keep the name to 40 characters.'));
    }
    if (decimalDigits < 0 || decimalDigits > 3) {
      throw ArgumentError(tr('Decimal places must be 0 to 3.'));
    }
    return (symbol: s, name: n);
  }

  /// Adds a currency the app doesn't list. [code] is three letters (made
  /// capital), and can't be a built-in code or one already made.
  Future<void> addCustomCurrency({
    required String code,
    required String symbol,
    required String name,
    int decimalDigits = 2,
  }) async {
    final c = code.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(c)) {
      throw ArgumentError(tr('The code is three letters, like XYZ.'));
    }
    if (isBuiltInCurrency(c)) {
      throw ArgumentError(
        tr('{0} is already in the list — pick it from there.', [c]),
      );
    }
    final fields = _checkCustomCurrency(
      symbol: symbol,
      name: name,
      decimalDigits: decimalDigits,
    );
    final existing = await (select(
      customCurrencies,
    )..where((r) => r.code.equals(c))).getSingleOrNull();
    if (existing != null) {
      throw ArgumentError(tr('You already made {0}.', [c]));
    }
    await into(customCurrencies).insert(
      CustomCurrenciesCompanion.insert(
        code: c,
        symbol: fields.symbol,
        name: fields.name,
        decimalDigits: Value(decimalDigits),
      ),
    );
    await _refreshCustomCurrencies();
  }

  /// Changes a custom currency's symbol, name or decimal places. Its code
  /// stays — accounts and transactions store it.
  Future<void> updateCustomCurrency({
    required String code,
    required String symbol,
    required String name,
    required int decimalDigits,
  }) async {
    final fields = _checkCustomCurrency(
      symbol: symbol,
      name: name,
      decimalDigits: decimalDigits,
    );
    await (update(customCurrencies)..where((r) => r.code.equals(code))).write(
      CustomCurrenciesCompanion(
        symbol: Value(fields.symbol),
        name: Value(fields.name),
        decimalDigits: Value(decimalDigits),
      ),
    );
    await _refreshCustomCurrencies();
  }

  /// Removes a custom currency nothing uses — refusing, with the reason,
  /// while the parent currency, an account, a transaction or an Auto rule
  /// still does. Its exchange rates go with it.
  Future<void> deleteCustomCurrency(String code) => transaction(() async {
    if ((await getSettings()).currencyCode == code) {
      throw ArgumentError(
        tr("It's your parent currency. Pick another one first."),
      );
    }
    final account =
        await (select(accounts)
              ..where((a) => a.currencyCode.equals(code))
              ..limit(1))
            .getSingleOrNull();
    if (account != null) {
      throw ArgumentError(tr('"{0}" is in {1}.', [account.name, code]));
    }
    final tx =
        await (select(transactions)
              ..where(
                (t) =>
                    t.currencyCode.equals(code) |
                    t.foreignCurrencyCode.equals(code) |
                    t.toCurrencyCode.equals(code),
              )
              ..limit(1))
            .getSingleOrNull();
    if (tx != null) throw ArgumentError(tr('Transactions use {0}.', [code]));
    final rule =
        await (select(recurringRules)
              ..where((r) => r.foreignCurrencyCode.equals(code))
              ..limit(1))
            .getSingleOrNull();
    if (rule != null) {
      throw ArgumentError(tr('"{0}" uses {1}.', [rule.name, code]));
    }
    await (delete(
      currencyRates,
    )..where((r) => r.currencyCode.equals(code))).go();
    await (delete(customCurrencies)..where((r) => r.code.equals(code))).go();
    await _refreshCustomCurrencies();
  });

  Future<void> setShowCalendarDayTotals(bool value) => update(
    settings,
  ).write(SettingsCompanion(showCalendarDayTotals: Value(value)));

  Future<void> setWeekStart(WeekStart value) =>
      update(settings).write(SettingsCompanion(weekStart: Value(value)));

  Future<void> setCalendarShowsAmounts(bool value) => update(
    settings,
  ).write(SettingsCompanion(calendarShowsAmounts: Value(value)));

  /// The Calendar's spending heatmap (GitHub #257).
  Future<void> setCalendarHeatmap(bool value) =>
      update(settings).write(SettingsCompanion(calendarHeatmap: Value(value)));

  /// The account a new transaction starts on (GitHub #226), or null for
  /// the one the newest transaction used.
  Future<void> setDefaultAccount(int? accountId) => update(
    settings,
  ).write(SettingsCompanion(defaultAccountId: Value(accountId)));

  /// Whether Add opens with every field showing (GitHub #218).
  Future<void> setAddShowsAllFields(bool value) => update(
    settings,
  ).write(SettingsCompanion(addShowsAllFields: Value(value)));

  /// [name] must be a `GlassFeel.storageName`. Unknown values are tolerated
  /// on read — same convention as [setThemeName].
  Future<void> setGlassStyle(String name) =>
      update(settings).write(SettingsCompanion(glassStyle: Value(name)));

  /// [SettingRow.defaultAccountId] while it can still take money in or
  /// out: not archived, deleted, a goal or a loan. Null otherwise.
  Future<int?> defaultEntryAccountId() async {
    final id = (await getSettings()).defaultAccountId;
    if (id == null) return null;
    final a = await (select(
      accounts,
    )..where((a) => a.id.equals(id))).getSingleOrNull();
    if (a == null ||
        a.isArchived ||
        a.type == AccountType.goal ||
        a.type == AccountType.loan) {
      return null;
    }
    return id;
  }

  // ── Font ──────────────────────────────────────────────────────────────────

  /// [percent] is clamped to the range the picker offers (80–150) so a bad
  /// caller can never blow text up or down past readable.
  Future<void> setFontScalePercent(int percent) => update(
    settings,
  ).write(SettingsCompanion(fontScalePercent: Value(percent.clamp(80, 150))));

  /// [delta] is clamped to the range the picker offers (-2–+2).
  Future<void> setFontWeightDelta(int delta) => update(
    settings,
  ).write(SettingsCompanion(fontWeightDelta: Value(delta.clamp(-2, 2))));

  /// [name] must be an `AppFontFamily.name`, or null for "match the theme".
  /// Unknown values are tolerated on read, so a bad write degrades to the
  /// default rather than bricking the app — same convention as
  /// [setThemeName].
  Future<void> setFontFamily(String? name) =>
      update(settings).write(SettingsCompanion(fontFamily: Value(name)));

  /// Sets the interface language (GitHub #191) — an `AppLanguage.code`, or
  /// null to follow the phone's own language.
  /// Sets where the user lives and turns each country-specific payment
  /// method on or off to suit it ([paymentDefaultsFor]) — UPI in India,
  /// Venmo and Cash App in the US, and so on. The user can still flip any
  /// of them afterwards in Settings → Payment methods. The parent currency
  /// is left alone: changing it is its own step, with its own rates.
  Future<void> setCountry(String code) {
    final d = paymentDefaultsFor(code);
    return update(settings).write(
      SettingsCompanion(
        countryCode: Value(code.toUpperCase()),
        upiEnabled: Value(d.upi),
        paypalEnabled: Value(d.paypal),
        venmoEnabled: Value(d.venmo),
        cashappEnabled: Value(d.cashapp),
        revolutEnabled: Value(d.revolut),
      ),
    );
  }

  Future<void> setLanguageCode(String? code) =>
      update(settings).write(SettingsCompanion(languageCode: Value(code)));

  /// The 7 destinations a configurable bottom-nav slot can hold — Dashboard
  /// and More are pinned and deliberately excluded (see GitHub #70's design
  /// spec, "Non-goals").
  static const bottomNavCatalogIds = {
    'transactions',
    'persons',
    'calendar',
    'budgets',
    'accounts',
    'stats',
    'payees',
  };

  Future<void> setBottomNavSlots(String left, String right) async {
    if (!bottomNavCatalogIds.contains(left) ||
        !bottomNavCatalogIds.contains(right)) {
      throw ArgumentError(tr('Unknown bottom-nav item.'));
    }
    if (left == right) {
      throw ArgumentError(tr('The two bottom-nav slots must be different.'));
    }
    await update(
      settings,
    ).write(SettingsCompanion(bottomNavSlots: Value('$left,$right')));
  }

  /// All four bottom-bar tab slots, left to right — see
  /// `bottom_nav_layout.dart`. Each id once, More always among them.
  Future<void> setBottomNavLayout(List<String> ids) async {
    final problem = bottomNavLayoutProblem(ids);
    if (problem != null) {
      throw ArgumentError(tr('Unknown bottom-nav item.'));
    }
    await update(
      settings,
    ).write(SettingsCompanion(bottomNavSlots: Value(ids.join(','))));
  }

  /// The Dashboard's widget order and visibility, already encoded — see
  /// [Settings.dashboardLayout]. Only the shape is checked here; an id this
  /// version doesn't know is dropped when the layout is read.
  Future<void> setDashboardLayout(String encoded) async {
    final valid = RegExp(r'^-?[a-zA-Z]+$');
    final ids = encoded.isEmpty ? const <String>[] : encoded.split(',');
    if (ids.any((id) => !valid.hasMatch(id))) {
      throw ArgumentError(tr('Unknown dashboard widget.'));
    }
    final bare = [for (final id in ids) id.replaceFirst('-', '')];
    if (bare.toSet().length != bare.length) {
      throw ArgumentError(tr('The same dashboard widget is listed twice.'));
    }
    await update(
      settings,
    ).write(SettingsCompanion(dashboardLayout: Value(encoded)));
  }

  /// Every Dashboard widget's options, already encoded — see
  /// [Settings.dashboardWidgetOptions]. Only the shape is checked here; a
  /// widget, key or value this version doesn't know is ignored when read.
  Future<void> setDashboardWidgetOptions(String encoded) async {
    final valid = RegExp(r'^[a-zA-Z]+\.[a-zA-Z]+=[a-zA-Z0-9]+$');
    final items = encoded.isEmpty ? const <String>[] : encoded.split(',');
    if (items.any((item) => !valid.hasMatch(item))) {
      throw ArgumentError(tr('Unknown dashboard widget option.'));
    }
    await update(
      settings,
    ).write(SettingsCompanion(dashboardWidgetOptions: Value(encoded)));
  }

  Future<void> setDashboardAccountsStyle(DashboardAccountsStyle style) =>
      update(
        settings,
      ).write(SettingsCompanion(dashboardAccountsStyle: Value(style)));

  /// Settings → Colours (GitHub #156). A null colour goes back to the
  /// built-in one.
  Future<void> setMoneyColors({
    required int? income,
    required int? expense,
    required int? transfer,
    required int? person,
  }) => update(settings).write(
    SettingsCompanion(
      incomeColor: Value(income),
      expenseColor: Value(expense),
      transferColor: Value(transfer),
      personColor: Value(person),
    ),
  );

  Future<void> setTxIconStyle(TxIconBackground mode, {int? color}) =>
      update(settings).write(
        SettingsCompanion(
          txIconBackground: Value(mode),
          txIconColor: Value(color),
        ),
      );

  Future<void> setShowBottomNavLabels(bool value) => update(
    settings,
  ).write(SettingsCompanion(showBottomNavLabels: Value(value)));

  Future<void> setHoldMenuEnabled(bool value) =>
      update(settings).write(SettingsCompanion(holdMenuEnabled: Value(value)));

  /// The hold-➕ radial menu's 8 slots, index-aligned with
  /// `holdMenuSlotAngles` — `''` for an empty slot, otherwise a quick-action
  /// id (`quickActionCatalog`) or `template:<id>`. Only the shape is checked
  /// here; an id that doesn't resolve just shows as an empty slot.
  Future<void> setHoldMenuSlots(List<String> ids) async {
    if (ids.length != 8) {
      throw ArgumentError(tr('The hold menu needs exactly 8 slots.'));
    }
    final filled = ids.where((id) => id.isNotEmpty).toList();
    if (filled.toSet().length != filled.length) {
      throw ArgumentError(tr('The same quick action is in two slots.'));
    }
    // Mixed case: calculator ids carry the enum name (`calc-incomeTax`).
    final valid = RegExp(r'^([a-zA-Z0-9-]+|template:\d+)$');
    if (filled.any((id) => !valid.hasMatch(id))) {
      throw ArgumentError(tr('Unknown hold-menu item.'));
    }
    await update(
      settings,
    ).write(SettingsCompanion(holdMenuSlots: Value(ids.join(','))));
  }

  /// Clamped to a sane range here, not just in the settings slider — this is
  /// the only path a stray value (a bad restore, a future scripted call)
  /// could take to reach the column.
  Future<void> setExtraBottomInset(int px) => update(
    settings,
  ).write(SettingsCompanion(extraBottomInset: Value(px.clamp(0, 40))));

  /// Bumps [key] to the front of `Settings.frequentIconKeys` — the icon sheet
  /// calls this whenever an icon is picked. Capped at 12 so the "Frequently
  /// used" row stays a single scroll, not a second copy of the full grid.
  Future<void> recordIconUsed(String key) async {
    final current = await select(settings).getSingle();
    final keys = current.frequentIconKeys
        .split(',')
        .where((k) => k.isNotEmpty && k != key)
        .toList();
    keys.insert(0, key);
    await update(settings).write(
      SettingsCompanion(frequentIconKeys: Value(keys.take(12).join(','))),
    );
  }

  // ── Expense reminder ─────────────────────────────────────────────────────

  Future<void> setExpenseReminder({
    required bool enabled,
    required int hour,
    required int minute,
  }) => update(settings).write(
    SettingsCompanion(
      expenseReminderEnabled: Value(enabled),
      expenseReminderHour: Value(hour),
      expenseReminderMinute: Value(minute),
    ),
  );

  Future<SettingRow> getSettings() => select(settings).getSingle();

  // ── Backups ───────────────────────────────────────────────────────────────

  /// Turns automatic backups on/off and sets their schedule and retention.
  ///
  /// [retentionMode] picks which of [retentionDays] / [retentionCount]
  /// cleanup actually uses (GitHub #131 — "keep last X backups").
  ///
  /// In [BackupRetentionMode.days] mode, [retentionDays] must be at least as
  /// long as the interval implied by [frequency] (and
  /// [customDays]/[customHours] when `frequency` is
  /// [AutoBackupFrequency.custom]) — otherwise cleanup could delete a backup
  /// before the next one exists to replace it, silently leaving zero backups
  /// on disk. `0` means "keep forever" and always satisfies this. In
  /// [BackupRetentionMode.count] mode that risk doesn't exist — cleanup
  /// always keeps the newest [retentionCount] regardless of timing — so
  /// [retentionCount] just needs to be at least 1.
  Future<void> setAutoBackupSettings({
    required bool enabled,
    required AutoBackupFrequency frequency,
    int customDays = 0,
    int customHours = 0,
    int cooldownMinutes = 10,
    BackupRetentionMode retentionMode = BackupRetentionMode.days,
    required int retentionDays,
    int retentionCount = 0,
  }) async {
    if (frequency == AutoBackupFrequency.custom &&
        customDays <= 0 &&
        customHours <= 0) {
      throw ArgumentError(tr('Set a custom interval of at least 1 hour.'));
    }
    if (frequency == AutoBackupFrequency.onChange && cooldownMinutes < 0) {
      throw ArgumentError(tr('The cooldown cannot be negative.'));
    }
    if (retentionDays < 0) {
      throw ArgumentError(tr('Retention days cannot be negative.'));
    }
    if (retentionMode == BackupRetentionMode.count && retentionCount < 1) {
      throw ArgumentError(tr('Keep at least 1 backup.'));
    }
    final interval = autoBackupInterval(
      frequency: frequency,
      customDays: customDays,
      customHours: customHours,
      cooldownMinutes: cooldownMinutes,
    );
    if (retentionMode == BackupRetentionMode.days &&
        retentionDays != 0 &&
        Duration(days: retentionDays) < interval) {
      throw ArgumentError(
        tr("Keep-backups-for can't be shorter than how often backups run."),
      );
    }
    await update(settings).write(
      SettingsCompanion(
        autoBackupEnabled: Value(enabled),
        autoBackupFrequency: Value(frequency),
        autoBackupCustomDays: Value(customDays),
        autoBackupCustomHours: Value(customHours),
        autoBackupCooldownMinutes: Value(cooldownMinutes),
        backupRetentionMode: Value(retentionMode),
        backupRetentionDays: Value(retentionDays),
        backupRetentionCount: Value(retentionCount),
      ),
    );
  }

  /// Records that an automatic backup just ran: resets the schedule anchor
  /// every frequency reads, and clears [SettingRow.autoBackupPending] — the
  /// change that just got backed up is covered now.
  Future<void> setLastAutoBackupAt(DateTime when) => update(settings).write(
    SettingsCompanion(
      lastAutoBackupAt: Value(when),
      autoBackupPending: const Value(false),
    ),
  );

  /// Marks that the ledger changed since the last automatic backup — the
  /// durable "something to save" bit [isAutoBackupDue] checks for
  /// [AutoBackupFrequency.onChange] (GitHub #132). A plain boolean is
  /// enough: XPENC has no background service and no sync, so the app being
  /// open is the only way a change can happen, and this session always
  /// knows about it. Cheap to call after every write — it no-ops unless
  /// that schedule is actually the one in use.
  Future<void> markLedgerChanged() async {
    final s = await getSettings();
    if (!s.autoBackupEnabled ||
        s.autoBackupFrequency != AutoBackupFrequency.onChange ||
        s.autoBackupPending) {
      return;
    }
    await update(
      settings,
    ).write(const SettingsCompanion(autoBackupPending: Value(true)));
  }

  /// Whether an automatic backup should run right now, per the current
  /// schedule — see [isAutoBackupDue] for the actual (pure, testable) rule.
  Future<bool> checkAutoBackupDue() async {
    final s = await getSettings();
    return isAutoBackupDue(s, DateTime.now());
  }

  /// Records a backup [BackupService] just wrote (or updates it, if writing
  /// the same day's file again replaced an existing one) — an upsert on
  /// [fileName], the one thing that's actually unique here.
  ///
  /// `insertOnConflictUpdate` targets only the primary key by default, never
  /// a declared `uniqueKeys` column — the exact bug already found and fixed
  /// in `upsertBudget`. Naming the conflict target explicitly avoids it here
  /// too.
  Future<void> upsertBackupRecord({
    required String fileName,
    required String uri,
    required int sizeBytes,
    required DateTime createdAt,
  }) async {
    final entry = BackupRecordsCompanion.insert(
      fileName: fileName,
      uri: uri,
      sizeBytes: Value(sizeBytes),
      createdAt: createdAt,
    );
    await into(backupRecords).insert(
      entry,
      onConflict: DoUpdate((_) => entry, target: [backupRecords.fileName]),
    );
  }

  Future<void> deleteBackupRecordByName(String fileName) =>
      (delete(backupRecords)..where((b) => b.fileName.equals(fileName))).go();

  Future<BackupRecordRow?> backupRecordByName(String fileName) => (select(
    backupRecords,
  )..where((b) => b.fileName.equals(fileName))).getSingleOrNull();

  Stream<List<BackupRecordRow>> watchBackupRecords() =>
      (select(backupRecords)..orderBy([
            (b) =>
                OrderingTerm(expression: b.createdAt, mode: OrderingMode.desc),
          ]))
          .watch();

  /// Records the current retention setting says to remove next — what
  /// `BackupService.cleanupOldBackups` should delete. In
  /// [BackupRetentionMode.days] mode that's everything older than the
  /// window, always empty when retention is `0` ("keep forever"). In
  /// [BackupRetentionMode.count] mode (GitHub #131) it's every record past
  /// the newest [SettingRow.backupRetentionCount], oldest first.
  Future<List<BackupRecordRow>> staleBackupRecords({DateTime? now}) async {
    final s = await getSettings();
    if (s.backupRetentionMode == BackupRetentionMode.count) {
      if (s.backupRetentionCount <= 0) return const [];
      final all = await watchBackupRecords().first;
      if (all.length <= s.backupRetentionCount) return const [];
      return all.sublist(s.backupRetentionCount);
    }
    if (s.backupRetentionDays <= 0) return const [];
    final cutoff = (now ?? DateTime.now()).subtract(
      Duration(days: s.backupRetentionDays),
    );
    return (select(
      backupRecords,
    )..where((b) => b.createdAt.isSmallerThanValue(cutoff))).get();
  }

  // ── Budget alerts (fire once per period) ─────────────────────────────────

  static String periodKeyOf(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}';

  /// Returns `true` the first time this alert fires in this period, `false`
  /// afterwards. That is what stops the notification spamming every purchase.
  ///
  /// The read and the write live in one transaction. `checkBudgets` is fired,
  /// un-awaited, from a provider listener on every ledger change — two
  /// overlapping calls used to both see "no row yet" and both return `true`,
  /// buzzing the same alert twice. Drift serialises transactions on its single
  /// connection, so the second caller now observes the first caller's row.
  Future<bool> claimBudgetAlert({
    required int categoryId,
    required String periodKey,
    required AlertLevel level,
  }) {
    return transaction(() async {
      final existing =
          await (select(budgetAlerts)..where(
                (a) =>
                    a.categoryId.equals(categoryId) &
                    a.periodKey.equals(periodKey) &
                    a.level.equalsValue(level),
              ))
              .getSingleOrNull();
      if (existing != null) return false;

      // A plain insert, not insertOrIgnore: inside the transaction the unique
      // key cannot already exist, and a silent ignore would let us report a
      // claim we never made.
      await into(budgetAlerts).insert(
        BudgetAlertsCompanion.insert(
          categoryId: categoryId,
          periodKey: periodKey,
          level: level,
        ),
      );
      return true;
    });
  }

  /// Whether [claimBudgetAlert] has already claimed this alert.
  Future<bool> hasBudgetAlert({
    required int categoryId,
    required String periodKey,
    required AlertLevel level,
  }) async =>
      await (select(budgetAlerts)..where(
            (a) =>
                a.categoryId.equals(categoryId) &
                a.periodKey.equals(periodKey) &
                a.level.equalsValue(level),
          ))
          .getSingleOrNull() !=
      null;

  /// Give back a claim whose notification could not be delivered, so the alert
  /// is not silenced for the rest of the period.
  Future<void> releaseBudgetAlert({
    required int categoryId,
    required String periodKey,
    required AlertLevel level,
  }) =>
      (delete(budgetAlerts)..where(
            (a) =>
                a.categoryId.equals(categoryId) &
                a.periodKey.equals(periodKey) &
                a.level.equalsValue(level),
          ))
          .go();

  // ── Categories CRUD ───────────────────────────────────────────────────────

  Stream<List<CategoryRow>> watchAllCategories() =>
      (select(categories)
            ..where((c) => c.isArchived.equals(false) & c.modeId.isNull())
            ..orderBy([(c) => OrderingTerm(expression: c.sortOrder)]))
          .watch();

  Future<int> addCategory({
    required String name,
    required CategoryKind kind,
    required int colorValue,
    required String iconKey,
    int? parentId,
  }) async {
    if (parentId != null) {
      await _assertValidParent(parentId, kind);
    }
    return into(categories).insert(
      CategoriesCompanion.insert(
        name: name,
        kind: kind,
        colorValue: colorValue,
        iconKey: iconKey,
        parentId: Value(parentId),
      ),
    );
  }

  /// [parentId] follows drift's `Value` convention: absent leaves the parent
  /// untouched, `Value(null)` promotes the category to top-level, `Value(x)`
  /// nests it under x. A move is validated exactly like a fresh nesting.
  Future<void> updateCategory({
    required int id,
    String? name,
    int? colorValue,
    String? iconKey,
    Value<int?> parentId = const Value.absent(),
  }) async {
    if (parentId.present && parentId.value != null) {
      final target = parentId.value!;
      if (target == id) {
        throw ArgumentError(tr("A category can't be its own parent."));
      }
      final self = await categoryById(id);
      if (self == null) {
        throw ArgumentError(tr('That category no longer exists.'));
      }
      await _assertValidParent(target, self.kind);
      // Two levels only: a category that already has children can't itself
      // become a child, or the tree would grow a third tier.
      if (await countChildCategories(id) > 0) {
        throw ArgumentError(
          tr(
            'This category has subcategories, so it must stay top-level. '
            'Move or remove its subcategories first.',
          ),
        );
      }
    }
    await (update(categories)..where((c) => c.id.equals(id))).write(
      CategoriesCompanion(
        name: name == null ? const Value.absent() : Value(name),
        colorValue: colorValue == null
            ? const Value.absent()
            : Value(colorValue),
        iconKey: iconKey == null ? const Value.absent() : Value(iconKey),
        parentId: parentId,
      ),
    );
  }

  /// A parent must exist, be live, share the child's [kind], and itself be
  /// top-level. Throws [ArgumentError] with a user-facing message otherwise —
  /// the editor sheet surfaces it verbatim.
  Future<void> _assertValidParent(int parentId, CategoryKind kind) async {
    final parent = await categoryById(parentId);
    if (parent == null || parent.isArchived) {
      throw ArgumentError(tr('That parent category is unavailable.'));
    }
    if (parent.kind != kind) {
      throw ArgumentError(
        tr(
          'A subcategory must match its parent — both money in or both money out.',
        ),
      );
    }
    if (parent.parentId != null) {
      throw ArgumentError(
        tr("You can't nest under a subcategory. Pick a top-level category."),
      );
    }
  }

  /// How many live subcategories sit under [id].
  Future<int> countChildCategories(int id) async {
    final rows = await (select(
      categories,
    )..where((c) => c.parentId.equals(id) & c.isArchived.equals(false))).get();
    return rows.length;
  }

  /// Archive, never delete: deleting a category orphans every past transaction
  /// that referenced it and silently breaks old reports. Archiving a parent
  /// cascades to its subcategories so none is left stranded under a hidden
  /// parent — done in one transaction so the tree never lands half-archived.
  Future<void> archiveCategory(int id) => transaction(() async {
    await (update(categories)..where((c) => c.id.equals(id))).write(
      const CategoriesCompanion(isArchived: Value(true)),
    );
    await (update(categories)..where((c) => c.parentId.equals(id))).write(
      const CategoriesCompanion(isArchived: Value(true)),
    );
  });

  /// Every archived category, both kinds — the Archived categories screen
  /// (GitHub #162).
  Stream<List<CategoryRow>> watchArchivedCategories() =>
      (select(categories)
            ..where((c) => c.isArchived.equals(true))
            ..orderBy([(c) => OrderingTerm(expression: c.sortOrder)]))
          .watch();

  /// GitHub #162 — the way back from [archiveCategory], and its mirror:
  /// restoring a parent brings its subcategories back with it (archiving it
  /// took them too). Restoring a subcategory also restores its parent, so it
  /// never comes back stranded under a hidden one — but not the parent's
  /// other subcategories.
  Future<void> unarchiveCategory(int id) => transaction(() async {
    final self = await categoryById(id);
    if (self == null) return;
    await (update(categories)..where((c) => c.id.equals(id))).write(
      const CategoriesCompanion(isArchived: Value(false)),
    );
    if (self.parentId == null) {
      await (update(categories)..where((c) => c.parentId.equals(id))).write(
        const CategoriesCompanion(isArchived: Value(false)),
      );
    } else {
      await (update(categories)..where((c) => c.id.equals(self.parentId!)))
          .write(const CategoriesCompanion(isArchived: Value(false)));
    }
  });

  /// GitHub #162 — permanently removes a category that nothing uses: one
  /// made by mistake, or one emptied with [moveTransactionsToCategory].
  /// Live or archived alike — an empty category needn't be archived first.
  /// Deleting a category that past transactions, budgets or rules still
  /// name would orphan them and break old reports, so this refuses — with a
  /// user-facing reason ([categoryDeleteBlocker]) — whenever anything does.
  Future<void> deleteCategory(int id) => transaction(() async {
    final self = await categoryById(id);
    if (self == null) return;
    final reason = await categoryDeleteBlocker(id);
    if (reason != null) throw ArgumentError(reason);
    // A mode offering it (or capping it) is a setting, not a use — that
    // just goes; a planned cost keeps its amount, minus the category.
    await (delete(modeCategories)..where((l) => l.categoryId.equals(id))).go();
    await (delete(
      modeCategoryLimits,
    )..where((l) => l.categoryId.equals(id))).go();
    await (update(modePlannedCosts)..where((c) => c.categoryId.equals(id)))
        .write(const ModePlannedCostsCompanion(categoryId: Value(null)));
    // Same for a budget over several categories: it keeps the others.
    await (delete(
      multiBudgetCategories,
    )..where((l) => l.categoryId.equals(id))).go();
    // Its keywords (merchant rules) mean nothing without it (GitHub #213).
    await (delete(merchantRules)..where((r) => r.categoryId.equals(id))).go();
    await (delete(categories)..where((c) => c.id.equals(id))).go();
  });

  /// Why [deleteCategory] would refuse [id] — a subcategory under it, or
  /// anything still using it — or null when it can go. The UI asks first so
  /// it only deletes a category that's really empty.
  Future<String?> categoryDeleteBlocker(int id) async {
    final child =
        await (select(categories)
              ..where((c) => c.parentId.equals(id))
              ..limit(1))
            .getSingleOrNull();
    if (child != null) {
      return tr(
        'It still has subcategories (like "{0}"). Delete those '
        'first.',
        [child.name],
      );
    }
    return _categoryInUseReason(id);
  }

  /// Why [deleteCategory] must refuse [id], or null when nothing points at
  /// it. Covers every table with a `references(Categories, #id)` column —
  /// a new one must be added here too (the foreign key would still refuse
  /// the delete, just without a readable reason).
  Future<String?> _categoryInUseReason(int id) async {
    Future<bool> any<T extends HasResultSet, D>(
      SimpleSelectStatement<T, D> q,
    ) async => (await (q..limit(1)).get()).isNotEmpty;

    if (await any(
          select(transactions)..where((t) => t.categoryId.equals(id)),
        ) ||
        await any(
          select(transactionSplits)..where((s) => s.categoryId.equals(id)),
        )) {
      return 'Transactions still use this category. Keep it archived so '
          'your past reports stay right.';
    }
    if (await any(
          select(personEntries)..where((e) => e.categoryId.equals(id)),
        ) ||
        await any(
          select(groupExpenses)..where((e) => e.categoryId.equals(id)),
        )) {
      return 'People or group entries still use this category. Keep it '
          'archived.';
    }
    if (await any(
          select(budgets)..where(
            (b) =>
                b.categoryId.equals(id) | b.overflowTargetCategoryId.equals(id),
          ),
        ) ||
        await any(select(allocations)..where((a) => a.categoryId.equals(id))) ||
        await any(
          select(budgetAlerts)..where((a) => a.categoryId.equals(id)),
        )) {
      return 'A budget still uses this category. Keep it archived.';
    }
    if (await any(select(reminders)..where((r) => r.categoryId.equals(id))) ||
        await any(
          select(recurringRules)..where((r) => r.categoryId.equals(id)),
        ) ||
        await any(
          select(transactionTemplates)..where((t) => t.categoryId.equals(id)),
        )) {
      return 'A reminder, Auto rule or template still uses this category. '
          'Change that first, or keep it archived.';
    }
    if (await any(select(goalDetails)..where((g) => g.categoryId.equals(id))) ||
        await any(select(loanDetails)..where((l) => l.categoryId.equals(id)))) {
      return 'A savings goal or loan still uses this category. Keep it '
          'archived.';
    }
    return null;
  }

  /// Bulk move: every transaction in [transactionIds] that sits in one of
  /// [fromCategoryIds] — directly, or through a split leg — goes to
  /// [toCategoryId] instead. A category page passes itself plus its
  /// subcategories as [fromCategoryIds], so a parent's page can move a line
  /// that lives in a subcategory. A person entry that owns the ledger row
  /// follows, so the two never disagree. Only the category changes: amounts,
  /// accounts and balances are untouched. Returns how many transactions
  /// moved.
  Future<int> moveTransactionsToCategory({
    required Set<int> transactionIds,
    required Set<int> fromCategoryIds,
    required int toCategoryId,
  }) => transaction(() async {
    if (transactionIds.isEmpty || fromCategoryIds.isEmpty) return 0;
    final target = await categoryById(toCategoryId);
    if (target == null) {
      throw ArgumentError(tr('That category no longer exists.'));
    }
    final from = await (select(
      categories,
    )..where((c) => c.id.isIn(fromCategoryIds))).get();
    if (from.any((c) => c.kind != target.kind)) {
      throw ArgumentError(
        tr(
          'Move money-out to a money-out category, and money-in to '
          'money-in.',
        ),
      );
    }
    final now = DateTime.now();
    final moved = <int>{};
    final direct =
        await (select(transactions)..where(
              (t) =>
                  t.id.isIn(transactionIds) &
                  t.categoryId.isIn(fromCategoryIds),
            ))
            .get();
    if (direct.isNotEmpty) {
      await (update(
        transactions,
      )..where((t) => t.id.isIn([for (final t in direct) t.id]))).write(
        TransactionsCompanion(
          categoryId: Value(toCategoryId),
          updatedAt: Value(now),
        ),
      );
      moved.addAll(direct.map((t) => t.id));
    }
    final legs =
        await (select(transactionSplits)..where(
              (s) =>
                  s.transactionId.isIn(transactionIds) &
                  s.categoryId.isIn(fromCategoryIds),
            ))
            .get();
    if (legs.isNotEmpty) {
      await (update(transactionSplits)
            ..where((s) => s.id.isIn([for (final s in legs) s.id])))
          .write(TransactionSplitsCompanion(categoryId: Value(toCategoryId)));
      final split = {for (final s in legs) s.transactionId};
      await (update(transactions)..where((t) => t.id.isIn(split))).write(
        TransactionsCompanion(updatedAt: Value(now)),
      );
      moved.addAll(split);
    }
    await (update(personEntries)..where(
          (e) =>
              e.transactionId.isIn(transactionIds) &
              e.categoryId.isIn(fromCategoryIds),
        ))
        .write(PersonEntriesCompanion(categoryId: Value(toCategoryId)));
    return moved.length;
  });

  /// Why [mergeCategory] can't merge [fromId] into [intoId], or null when it
  /// can — so the picker only offers real choices.
  String? categoryMergeBlocker(
    CategoryRow from,
    CategoryRow into, {
    required bool fromHasChildren,
  }) {
    if (from.id == into.id) return tr("A category can't merge into itself.");
    if (from.kind != into.kind) {
      return tr('Merge money-out into money-out, and money-in into money-in.');
    }
    if (from.modeId != into.modeId) {
      return tr("A mode's own categories merge only with each other.");
    }
    if (into.parentId == from.id) {
      return tr("A category can't merge into one of its own subcategories.");
    }
    if (fromHasChildren && into.parentId != null) {
      return tr(
        'A category with subcategories merges only into a main '
        'category.',
      );
    }
    return null;
  }

  /// Merges category [fromId] into [intoId] (GitHub #227): everything that
  /// used [fromId] — transactions and their split lines, people and group
  /// entries, budgets, envelopes, reminders, Auto rules, templates,
  /// keywords, goals, loans and modes — uses [intoId] instead, [fromId]'s
  /// subcategories move under [intoId], and [fromId] is deleted. Where
  /// only one of a thing may exist per category — a budget, a mode's limit
  /// — [intoId]'s own stays and [fromId]'s goes. A budget that overflowed
  /// into [fromId] stops overflowing (pointing it at [intoId] could break
  /// the rules [setBudgetOverflowTarget] keeps). Covers every table with a
  /// `references(Categories, #id)` column, like [_categoryInUseReason].
  /// Returns how many transactions moved.
  Future<int> mergeCategory({
    required int fromId,
    required int intoId,
  }) => transaction(() async {
    final from = await categoryById(fromId);
    final into = await categoryById(intoId);
    if (from == null || into == null) {
      throw ArgumentError(tr('That category no longer exists.'));
    }
    final children = await (select(
      categories,
    )..where((c) => c.parentId.equals(fromId))).get();
    final blocker = categoryMergeBlocker(
      from,
      into,
      fromHasChildren: children.isNotEmpty,
    );
    if (blocker != null) throw ArgumentError(blocker);
    final now = DateTime.now();

    // Transactions, and those whose split lines used it.
    final moved = <int>{
      for (final t in await (select(
        transactions,
      )..where((t) => t.categoryId.equals(fromId))).get())
        t.id,
    };
    await (update(
      transactions,
    )..where((t) => t.categoryId.equals(fromId))).write(
      TransactionsCompanion(categoryId: Value(intoId), updatedAt: Value(now)),
    );
    final legs = await (select(
      transactionSplits,
    )..where((s) => s.categoryId.equals(fromId))).get();
    if (legs.isNotEmpty) {
      await (update(transactionSplits)
            ..where((s) => s.categoryId.equals(fromId)))
          .write(TransactionSplitsCompanion(categoryId: Value(intoId)));
      final split = {for (final s in legs) s.transactionId};
      await (update(transactions)..where((t) => t.id.isIn(split))).write(
        TransactionsCompanion(updatedAt: Value(now)),
      );
      moved.addAll(split);
    }

    // One budget per category: [intoId]'s wins.
    final intoBudget = await (select(
      budgets,
    )..where((b) => b.categoryId.equals(intoId))).getSingleOrNull();
    if (intoBudget != null) {
      await (delete(budgets)..where((b) => b.categoryId.equals(fromId))).go();
    } else {
      await (update(budgets)..where((b) => b.categoryId.equals(fromId))).write(
        BudgetsCompanion(categoryId: Value(intoId)),
      );
    }
    await (update(budgets)
          ..where((b) => b.overflowTargetCategoryId.equals(fromId)))
        .write(const BudgetsCompanion(overflowTargetCategoryId: Value(null)));

    // Unique per category (and period, or mode): move what doesn't
    // collide with [intoId]'s own, drop what does.
    for (final table in ['budget_alerts', 'mode_category_limits']) {
      await customUpdate(
        'UPDATE OR IGNORE $table SET category_id = ? WHERE category_id = ?',
        variables: [Variable.withInt(intoId), Variable.withInt(fromId)],
        updates: {budgetAlerts, modeCategoryLimits},
      );
    }
    await (delete(
      budgetAlerts,
    )..where((a) => a.categoryId.equals(fromId))).go();
    await (delete(
      modeCategoryLimits,
    )..where((l) => l.categoryId.equals(fromId))).go();
    await customUpdate(
      'UPDATE OR IGNORE mode_categories SET category_id = ? '
      'WHERE category_id = ?',
      variables: [Variable.withInt(intoId), Variable.withInt(fromId)],
      updates: {modeCategories},
    );
    await (delete(
      modeCategories,
    )..where((l) => l.categoryId.equals(fromId))).go();

    // Both in one budget, each with its own limit: the one left gets both.
    await customUpdate(
      'UPDATE multi_budget_categories SET amount = amount + ('
      'SELECT f.amount FROM multi_budget_categories f '
      'WHERE f.budget_id = multi_budget_categories.budget_id '
      'AND f.category_id = ?1) '
      'WHERE category_id = ?2 AND amount IS NOT NULL AND EXISTS ('
      'SELECT 1 FROM multi_budget_categories f '
      'WHERE f.budget_id = multi_budget_categories.budget_id '
      'AND f.category_id = ?1 AND f.amount IS NOT NULL)',
      variables: [Variable.withInt(fromId), Variable.withInt(intoId)],
      updates: {multiBudgetCategories},
    );
    await customUpdate(
      'UPDATE OR IGNORE multi_budget_categories SET category_id = ? '
      'WHERE category_id = ?',
      variables: [Variable.withInt(intoId), Variable.withInt(fromId)],
      updates: {multiBudgetCategories},
    );
    await (delete(
      multiBudgetCategories,
    )..where((l) => l.categoryId.equals(fromId))).go();

    // Everything else just follows.
    await (update(personEntries)..where((e) => e.categoryId.equals(fromId)))
        .write(PersonEntriesCompanion(categoryId: Value(intoId)));
    await (update(groupExpenses)..where((e) => e.categoryId.equals(fromId)))
        .write(GroupExpensesCompanion(categoryId: Value(intoId)));
    await (update(allocations)..where((a) => a.categoryId.equals(fromId)))
        .write(AllocationsCompanion(categoryId: Value(intoId)));
    await (update(modePlannedCosts)..where((c) => c.categoryId.equals(fromId)))
        .write(ModePlannedCostsCompanion(categoryId: Value(intoId)));
    await (update(reminders)..where((r) => r.categoryId.equals(fromId))).write(
      RemindersCompanion(categoryId: Value(intoId)),
    );
    await (update(recurringRules)..where((r) => r.categoryId.equals(fromId)))
        .write(RecurringRulesCompanion(categoryId: Value(intoId)));
    await (update(merchantRules)..where((r) => r.categoryId.equals(fromId)))
        .write(MerchantRulesCompanion(categoryId: Value(intoId)));
    await (update(transactionTemplates)
          ..where((t) => t.categoryId.equals(fromId)))
        .write(TransactionTemplatesCompanion(categoryId: Value(intoId)));
    await (update(goalDetails)..where((g) => g.categoryId.equals(fromId)))
        .write(GoalDetailsCompanion(categoryId: Value(intoId)));
    await (update(loanDetails)..where((l) => l.categoryId.equals(fromId)))
        .write(LoanDetailsCompanion(categoryId: Value(intoId)));
    await (update(categories)..where((c) => c.parentId.equals(fromId))).write(
      CategoriesCompanion(parentId: Value(intoId)),
    );

    await (delete(categories)..where((c) => c.id.equals(fromId))).go();
    return moved.length;
  });

  Future<int> countTransactionsForCategory(int categoryId) async {
    final rows = await (select(
      transactions,
    )..where((t) => t.categoryId.equals(categoryId))).get();
    return rows.length;
  }

  // ── Category templates (GitHub #101) ────────────────────────────────────
  //
  // A template is a named snapshot of a category/sub-category structure.
  // Switching to one never touches `Transactions` — it only changes which
  // `Categories` rows are archived vs. active, the same as a manual archive.
  // See docs/superpowers/specs/2026-09-06-category-templates-design.md.

  /// Matches a live category or template item to "the same" one elsewhere —
  /// by kind, name and parent *name*, never by id (a template's own ids are
  /// meaningless once applied on a different device/dataset).
  String _categoryMatchKey(CategoryKind kind, String name, String? parentName) {
    final normalizedParent = parentName?.trim().toLowerCase() ?? '';
    return '${kind.name}|$normalizedParent|${name.trim().toLowerCase()}';
  }

  Stream<List<CategoryTemplateRow>> watchCategoryTemplates() =>
      (select(categoryTemplates)..orderBy([
            (t) =>
                OrderingTerm(expression: t.createdAt, mode: OrderingMode.desc),
          ]))
          .watch();

  Stream<List<CategoryTemplateItemRow>> watchCategoryTemplateItems(
    int templateId,
  ) =>
      (select(categoryTemplateItems)
            ..where((i) => i.templateId.equals(templateId))
            ..orderBy([(i) => OrderingTerm(expression: i.sortOrder)]))
          .watch();

  /// Snapshots every currently-active category (both kinds) into a brand new
  /// template. A child whose parent isn't itself active (a dangling
  /// `parentId`, same edge case `_flatten` in the Categories screen guards)
  /// is skipped rather than saved half-nested.
  Future<int> saveCategoriesAsTemplate(String name) => transaction(() async {
    final templateId = await into(
      categoryTemplates,
    ).insert(CategoryTemplatesCompanion.insert(name: name));

    final active = await (select(
      categories,
    )..where((c) => c.isArchived.equals(false))).get();
    final parents = active.where((c) => c.parentId == null).toList();
    final itemIdByCategoryId = <int, int>{};

    for (final p in parents) {
      final itemId = await into(categoryTemplateItems).insert(
        CategoryTemplateItemsCompanion.insert(
          templateId: templateId,
          name: p.name,
          kind: p.kind,
          colorValue: p.colorValue,
          iconKey: p.iconKey,
          sortOrder: Value(p.sortOrder),
        ),
      );
      itemIdByCategoryId[p.id] = itemId;
    }
    for (final c in active.where((c) => c.parentId != null)) {
      final parentItemId = itemIdByCategoryId[c.parentId];
      if (parentItemId == null) continue;
      await into(categoryTemplateItems).insert(
        CategoryTemplateItemsCompanion.insert(
          templateId: templateId,
          name: c.name,
          kind: c.kind,
          colorValue: c.colorValue,
          iconKey: c.iconKey,
          sortOrder: Value(c.sortOrder),
          parentItemId: Value(parentItemId),
        ),
      );
    }
    return templateId;
  });

  /// Saves a shared [file] as a new template (GitHub #187) — nothing
  /// changes until the user switches to it.
  Future<int> importCategoryTemplate(CategoryTemplateFile file) =>
      transaction(() async {
        final templateId = await into(
          categoryTemplates,
        ).insert(CategoryTemplatesCompanion.insert(name: file.name));
        var order = 0;
        Future<void> add(CategoryKind kind, List<TemplateCategory> top) async {
          for (final p in top) {
            final parentItemId = await into(categoryTemplateItems).insert(
              CategoryTemplateItemsCompanion.insert(
                templateId: templateId,
                name: p.name,
                kind: kind,
                colorValue: p.colorValue,
                iconKey: p.iconKey,
                sortOrder: Value(order++),
              ),
            );
            for (final c in p.children) {
              await into(categoryTemplateItems).insert(
                CategoryTemplateItemsCompanion.insert(
                  templateId: templateId,
                  name: c.name,
                  kind: kind,
                  colorValue: c.colorValue,
                  iconKey: c.iconKey,
                  sortOrder: Value(order++),
                  parentItemId: Value(parentItemId),
                ),
              );
            }
          }
        }

        await add(CategoryKind.income, file.income);
        await add(CategoryKind.expense, file.expense);
        return templateId;
      });

  /// The saved template with the same categories as [file], if there is
  /// one — also called [name], when that's given.
  Future<int?> _templateLike(CategoryTemplateFile file, {String? name}) async {
    final query = select(categoryTemplates)
      ..orderBy([(t) => OrderingTerm(expression: t.id)]);
    if (name != null) query.where((t) => t.name.equals(name));
    for (final t in await query.get()) {
      final saved = await exportCategoryTemplate(t.id);
      if (saved.sameCategoriesAs(file)) return t.id;
    }
    return null;
  }

  /// Saves [file] as a template, unless that very template is saved already:
  /// a file opened twice is still one template.
  Future<int> addTemplateFile(CategoryTemplateFile file) => transaction(
    () async =>
        await _templateLike(file, name: file.name) ??
        await importCategoryTemplate(file),
  );

  /// Saves [file] as a template and switches to it, first keeping the
  /// categories in use as a template called [keepAs] — unless they're saved
  /// already — so there's always a way back.
  ///
  /// Returns the template to switch to for that, or null when [file] is what
  /// was in use, or nothing was.
  Future<int?> switchToTemplateFile(
    CategoryTemplateFile file, {
    required String keepAs,
  }) => transaction(() async {
    final active = await (select(
      categories,
    )..where((c) => c.isArchived.equals(false))).get();
    final inUse = CategoryTemplateFile.fromItems(keepAs, [
      for (final c in active)
        CategoryTemplateItemRow(
          id: c.id,
          templateId: 0,
          name: c.name,
          kind: c.kind,
          colorValue: c.colorValue,
          iconKey: c.iconKey,
          sortOrder: c.sortOrder,
          parentItemId: c.parentId,
        ),
    ]);
    int? before;
    if (inUse.categoryCount > 0 && !inUse.sameCategoriesAs(file)) {
      before =
          await _templateLike(inUse) ?? await saveCategoriesAsTemplate(keepAs);
    }
    await applyCategoryTemplate(await addTemplateFile(file));
    return before;
  });

  /// [templateId] as a file to share — see [CategoryTemplateFile].
  Future<CategoryTemplateFile> exportCategoryTemplate(int templateId) async {
    final template = await (select(
      categoryTemplates,
    )..where((t) => t.id.equals(templateId))).getSingle();
    final items = await (select(
      categoryTemplateItems,
    )..where((i) => i.templateId.equals(templateId))).get();
    return CategoryTemplateFile.fromItems(template.name, items);
  }

  Future<void> renameCategoryTemplate(int id, String name) =>
      (update(categoryTemplates)..where((t) => t.id.equals(id))).write(
        CategoryTemplatesCompanion(name: Value(name)),
      );

  Future<void> deleteCategoryTemplate(int id) => transaction(() async {
    await (delete(
      categoryTemplateItems,
    )..where((i) => i.templateId.equals(id))).go();
    await (delete(categoryTemplates)..where((t) => t.id.equals(id))).go();
  });

  /// Switches the live category set to match [templateId]'s structure,
  /// without ever touching a transaction:
  ///
  /// - A template item that matches an existing category (by
  ///   [_categoryMatchKey], active **or** archived) relabels that category
  ///   in place (name, colour, icon) and unarchives it if needed, instead of
  ///   making a duplicate — this is what makes switching back to a template
  ///   used before a free "revert" rather than a fresh rebuild.
  /// - A template item with no match gets created fresh.
  /// - A live active category that no template item matches gets archived —
  ///   exactly like a manual archive, so its transactions keep it and only
  ///   disappear from new-entry pickers.
  Future<void> applyCategoryTemplate(int templateId) => transaction(() async {
    final items = await (select(
      categoryTemplateItems,
    )..where((i) => i.templateId.equals(templateId))).get();
    if (items.isEmpty) {
      throw ArgumentError(tr('This template has no categories to switch to.'));
    }
    final itemsById = {for (final i in items) i.id: i};
    String keyOf(CategoryTemplateItemRow i) {
      final parentName = i.parentItemId == null
          ? null
          : itemsById[i.parentItemId]?.name;
      return _categoryMatchKey(i.kind, i.name, parentName);
    }

    final all = await select(categories).get();
    final byId = {for (final c in all) c.id: c};
    String keyOfCategory(CategoryRow c) {
      final parentName = c.parentId == null ? null : byId[c.parentId]?.name;
      return _categoryMatchKey(c.kind, c.name, parentName);
    }

    // Archived rows first, active rows second — if a key somehow matches
    // both (a stray duplicate), the map ends up pointing at the active one,
    // so an already-live category is never displaced by reactivating a
    // stale archived duplicate of itself.
    final byKey = <String, CategoryRow>{};
    for (final c in all.where((c) => c.isArchived)) {
      byKey[keyOfCategory(c)] = c;
    }
    for (final c in all.where((c) => !c.isArchived)) {
      byKey[keyOfCategory(c)] = c;
    }
    final active = all.where((c) => !c.isArchived).toList();

    // An item with no exact match takes a category of the same kind and
    // name wherever it sits now, and the switch moves it into place — a
    // shared template that groups Rent under Needs takes the Rent you have,
    // history and all, rather than archiving it and starting another
    // (#187). Exact matches are reserved first, and an active category is
    // preferred to an archived one.
    final reserved = {
      for (final i in items)
        if (byKey[keyOf(i)] case final c?) c.id,
    };
    final byName = <String, List<CategoryRow>>{};
    for (final c in [
      ...all.where((c) => !c.isArchived),
      ...all.where((c) => c.isArchived),
    ]) {
      if (reserved.contains(c.id)) continue;
      byName
          .putIfAbsent(
            '${c.kind.name}|${c.name.trim().toLowerCase()}',
            () => [],
          )
          .add(c);
    }
    CategoryRow? matchFor(CategoryTemplateItemRow i) {
      final exact = byKey[keyOf(i)];
      if (exact != null) return exact;
      final pool = byName['${i.kind.name}|${i.name.trim().toLowerCase()}'];
      return pool == null || pool.isEmpty ? null : pool.removeAt(0);
    }

    final matchedIds = <int>{};
    final liveIdByItemId = <int, int>{};

    Future<void> reuse(
      CategoryRow existing,
      CategoryTemplateItemRow item,
      Value<int?> parentId,
    ) async {
      matchedIds.add(existing.id);
      if (existing.isArchived) {
        await (update(categories)..where((cc) => cc.id.equals(existing.id)))
            .write(const CategoriesCompanion(isArchived: Value(false)));
      }
      try {
        await updateCategory(
          id: existing.id,
          name: item.name,
          colorValue: item.colorValue,
          iconKey: item.iconKey,
          parentId: parentId,
        );
      } on ArgumentError {
        // Most likely: `existing` still has children of its own, so the
        // two-level cap in `updateCategory` refuses to nest it under
        // someone else. Keep its current placement rather than aborting the
        // whole switch over one awkward re-nest.
        if (parentId.present && parentId.value != null) {
          await updateCategory(
            id: existing.id,
            name: item.name,
            colorValue: item.colorValue,
            iconKey: item.iconKey,
          );
        } else {
          rethrow;
        }
      }
    }

    // Parents first, so children below can resolve their live parent id.
    for (final item in items.where((i) => i.parentItemId == null)) {
      final existing = matchFor(item);
      if (existing != null) {
        liveIdByItemId[item.id] = existing.id;
        await reuse(existing, item, const Value(null));
      } else {
        liveIdByItemId[item.id] = await addCategory(
          name: item.name,
          kind: item.kind,
          colorValue: item.colorValue,
          iconKey: item.iconKey,
        );
      }
    }
    for (final item in items.where((i) => i.parentItemId != null)) {
      final existing = matchFor(item);
      final liveParentId = liveIdByItemId[item.parentItemId];
      if (existing != null) {
        await reuse(existing, item, Value(liveParentId));
      } else if (liveParentId != null) {
        await addCategory(
          name: item.name,
          kind: item.kind,
          colorValue: item.colorValue,
          iconKey: item.iconKey,
          parentId: liveParentId,
        );
      }
    }

    for (final c in active) {
      if (!matchedIds.contains(c.id)) {
        await (update(categories)..where((cc) => cc.id.equals(c.id))).write(
          const CategoriesCompanion(isArchived: Value(true)),
        );
      }
    }
  });

  // ── Per-account history ───────────────────────────────────────────────────

  /// Every transaction touching this account, including transfers in *and* out,
  /// and anything paid via a debit card linked to it.
  Stream<List<TransactionRow>> watchTransactionsForAccount(
    int accountId,
  ) async* {
    final instruments = await (select(
      accounts,
    )..where((a) => a.linkedAccountId.equals(accountId))).get();
    final ids = <int>{accountId, ...instruments.map((a) => a.id)};

    yield* (select(transactions)
          ..where((t) => t.accountId.isIn(ids) | t.toAccountId.isIn(ids))
          ..orderBy([
            (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
            (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
          ]))
        .watch();
  }

  /// Statement lines for [accountId] between [start] and [end] inclusive
  /// (both calendar days), with [AccountStatement.openingBalance] carried in
  /// from everything that happened before [start] — exactly what a paper
  /// bank statement shows above its first row.
  Future<AccountStatement> accountStatement({
    required int accountId,
    required DateTime start,
    required DateTime end,
  }) async {
    final account = await (select(
      accounts,
    )..where((a) => a.id.equals(accountId))).getSingle();
    final allAccounts = await select(accounts).get();
    final accountsById = {for (final a in allAccounts) a.id: a};
    final categoriesById = {
      for (final c in await select(categories).get()) c.id: c,
    };
    final personsById = {for (final p in await select(persons).get()) p.id: p};
    final ownIds = <int>{
      accountId,
      for (final a in allAccounts)
        if (a.linkedAccountId == accountId) a.id,
    };

    final endOfEnd = DateTime(end.year, end.month, end.day, 23, 59, 59, 999);
    final all =
        await (select(transactions)
              ..where(
                (t) =>
                    (t.accountId.isIn(ownIds) | t.toAccountId.isIn(ownIds)) &
                    t.date.isSmallerOrEqualValue(endOfEnd),
              )
              ..orderBy([
                (t) => OrderingTerm(expression: t.date),
                (t) => OrderingTerm(expression: t.id),
              ]))
            .get();

    String describe(TransactionRow t) {
      switch (t.type) {
        case TxType.transfer:
          final out = ownIds.contains(t.accountId);
          final otherId = out ? t.toAccountId : t.accountId;
          final other = otherId == null ? null : accountsById[otherId]?.name;
          return out
              ? 'Transfer to ${other ?? '-'}'
              : 'Transfer from ${other ?? '-'}';
        case TxType.personOut:
        case TxType.personIn:
          final person = t.personId == null
              ? null
              : personsById[t.personId]?.name;
          return t.type == TxType.personOut
              ? 'Given to ${person ?? 'person'}'
              : 'Received from ${person ?? 'person'}';
        case TxType.correctionIn:
        case TxType.correctionOut:
          return 'Balance correction';
        case TxType.income:
        case TxType.expense:
          final category = t.categoryId == null
              ? null
              : categoriesById[t.categoryId];
          final base = category?.name ?? 'Uncategorised';
          final payee = t.payee?.trim();
          var desc = (payee != null && payee.isNotEmpty)
              ? '$base - $payee'
              : base;
          // Folded into the description rather than a new PDF column, and
          // kept plain ASCII (no symbol/rate) — this file's fonts can't
          // reliably render non-ASCII glyphs (GitHub #85).
          if (t.foreignCurrencyCode != null && t.foreignAmount != null) {
            desc +=
                ' (${(t.foreignAmount!.paise / 100).toStringAsFixed(2)} '
                '${t.foreignCurrencyCode})';
          }
          return desc;
      }
    }

    var running = account.openingBalance;
    Money? openingBalance;
    final lines = <StatementLine>[];
    for (final t in all) {
      final movement = accountMovement(t, ownIds);
      running += movement;
      if (t.date.isBefore(start)) continue;
      openingBalance ??= running - movement;
      lines.add((
        transactionId: t.id,
        date: t.date,
        description: describe(t),
        note: _statementNote(
          t,
          t.personId == null ? null : personsById[t.personId]?.name,
        ),
        debit: movement.isNegative ? movement.abs : const Money.zero(),
        credit: movement.isPositive ? movement : const Money.zero(),
        balance: running,
      ));
    }
    openingBalance ??= running; // nothing fell inside the range

    return (
      openingBalance: openingBalance,
      lines: lines,
      closingBalance: running,
    );
  }

  /// Planned vs. actual for every budgeted category in [month]'s period
  /// (see [startDay]) — a subcategory budget rolls up under its own line; a
  /// parent's budget rolls its children's spend into it, exactly like
  /// [budgetProgressProvider] shows on screen (duplicated here rather than
  /// shared, since that provider is a Riverpod composition this data-only
  /// layer must not depend on). `budgeted` includes Rollover's carried-in
  /// amount when applicable (Pro only), matching
  /// `effectiveBudgetAmountsProvider` — but `spent` is NOT Overflow-adjusted
  /// (see `overflowAdjustedSpendProvider`), so a category with an overflow
  /// target can show as over budget here even though the in-app view, which
  /// reassigns the excess, does not. Known gap, not planned to be closed.
  Future<List<BudgetStatementLine>> budgetStatement(
    DateTime month,
    int startDay,
  ) async {
    final period = budgetPeriodFor(month, startDay);
    final budgetRows = await select(budgets).get();
    final categoriesById = {
      for (final c in await select(categories).get()) c.id: c,
    };
    final spend = await watchSpendByCategory(period.start, period.end).first;

    final isPro = (await getSettings()).appMode == AppMode.pro;
    Map<int, Money> prevSpend = const {};
    if (isPro && budgetRows.any((b) => b.rolloverEnabled)) {
      final prevAnchor = DateTime(month.year, month.month - 1);
      final prevPeriod = budgetPeriodFor(prevAnchor, startDay);
      prevSpend = await watchSpendByCategory(
        prevPeriod.start,
        prevPeriod.end,
      ).first;
    }

    final out = <BudgetStatementLine>[];
    for (final b in budgetRows) {
      final category = categoriesById[b.categoryId];
      if (category == null) continue;
      var spent = spend[b.categoryId] ?? const Money.zero();
      for (final c in categoriesById.values) {
        if (c.parentId == b.categoryId) {
          spent += spend[c.id] ?? const Money.zero();
        }
      }
      var budgeted = b.amount;
      if (isPro && b.rolloverEnabled) {
        final prevSpent = prevSpend[b.categoryId] ?? const Money.zero();
        final unspent = b.amount - prevSpent;
        final carried = unspent.isPositive ? unspent : const Money.zero();
        budgeted += Money.fromPaise(
          (carried.paise * b.rolloverDecayPct) ~/ 100,
        );
      }
      out.add((category: category, budgeted: budgeted, spent: spent));
    }
    out.sort((a, b) => a.category.name.compareTo(b.category.name));
    return out;
  }

  /// One category's statement for [month]'s period (see [startDay]) — its
  /// budget line plus every expense in it, a parent rolling up its children's
  /// the same way [budgetStatement] and [categoryTransactionsProvider] both
  /// do (duplicated here rather than shared, since that provider is a
  /// Riverpod composition this data-only layer must not depend on).
  Future<CategoryStatement> categoryStatement({
    required int categoryId,
    required DateTime month,
    required int startDay,
  }) async {
    final category = await categoryById(categoryId);
    if (category == null) {
      throw ArgumentError(tr('That category no longer exists.'));
    }
    final period = budgetPeriodFor(month, startDay);
    final start = period.start;
    final end = period.end;

    final categoriesById = {
      for (final c in await select(categories).get()) c.id: c,
    };
    final categoryIds = {
      categoryId,
      for (final c in categoriesById.values)
        if (c.parentId == categoryId) c.id,
    };

    final budget = await (select(
      budgets,
    )..where((b) => b.categoryId.equals(categoryId))).getSingleOrNull();

    final allSplits = await select(transactionSplits).get();
    final splitsByTx = <int, List<TransactionSplitRow>>{};
    for (final s in allSplits) {
      (splitsByTx[s.transactionId] ??= []).add(s);
    }

    final txs =
        await (select(transactions)
              ..where(
                (t) =>
                    t.type.equalsValue(TxType.expense) &
                    t.date.isBetweenValues(start, end),
              )
              ..orderBy([(t) => OrderingTerm(expression: t.date)]))
            .get();

    var spent = const Money.zero();
    final lines = <CategoryStatementLine>[];
    for (final t in txs) {
      final payee = t.payee?.trim();
      final note = t.note?.trim();
      if (t.categoryId != null) {
        if (!categoryIds.contains(t.categoryId)) continue;
        spent += t.amount;
        lines.add((
          date: t.date,
          description: (note != null && note.isNotEmpty)
              ? note
              : (payee != null && payee.isNotEmpty ? payee : 'Money out'),
          amount: t.amount,
          isSplit: false,
        ));
        continue;
      }
      for (final s in splitsByTx[t.id] ?? const []) {
        if (!categoryIds.contains(s.categoryId)) continue;
        spent += s.amount;
        lines.add((
          date: t.date,
          description: (note != null && note.isNotEmpty)
              ? note
              : (payee != null && payee.isNotEmpty ? payee : 'Money out'),
          amount: s.amount,
          isSplit: true,
        ));
      }
    }
    lines.sort((a, b) => a.date.compareTo(b.date));

    return (
      category: category,
      budgeted: budget?.amount ?? const Money.zero(),
      spent: spent,
      lines: lines,
    );
  }

  /// Every account's transactions between [start] and [end] inclusive, merged
  /// date-wise rather than grouped by account — a real bank-style combined
  /// statement. Each row is one ledger transaction, named by its own
  /// [Transactions.accountId] (the source, for a transfer or expense; the
  /// destination, for income) — never expanded into two legs, so this list
  /// stays in step with the underlying ledger row-for-row.
  Future<List<CombinedStatementLine>> combinedStatement({
    required DateTime start,
    required DateTime end,
  }) async {
    final endOfEnd = DateTime(end.year, end.month, end.day, 23, 59, 59, 999);
    final accountsById = {
      for (final a in await select(accounts).get()) a.id: a,
    };
    final categoriesById = {
      for (final c in await select(categories).get()) c.id: c,
    };
    final personsById = {for (final p in await select(persons).get()) p.id: p};

    final txs =
        await (select(transactions)
              ..where((t) => t.date.isBetweenValues(start, endOfEnd))
              ..orderBy([
                (t) => OrderingTerm(expression: t.date),
                (t) => OrderingTerm(expression: t.id),
              ]))
            .get();

    String typeLabel(TxType type) => switch (type) {
      TxType.income => 'Money in',
      TxType.expense => 'Money out',
      TxType.transfer => 'Transfer',
      TxType.personOut => 'Lending out',
      TxType.personIn => 'Lending in',
      TxType.correctionIn || TxType.correctionOut => 'Correction',
    };

    String describe(TransactionRow t) {
      switch (t.type) {
        case TxType.transfer:
          final dest = t.toAccountId == null
              ? null
              : accountsById[t.toAccountId]?.name;
          return 'To ${dest ?? '-'}';
        case TxType.personOut:
        case TxType.personIn:
          final person = t.personId == null
              ? null
              : personsById[t.personId]?.name;
          return person ?? 'Person';
        case TxType.correctionIn:
        case TxType.correctionOut:
          return 'Balance correction';
        case TxType.income:
        case TxType.expense:
          final category = t.categoryId == null
              ? null
              : categoriesById[t.categoryId]?.name;
          // The note has a column of its own now (GitHub #152).
          return category ?? 'Uncategorised';
      }
    }

    return [
      for (final t in txs)
        (
          date: t.date,
          accountName: accountsById[t.accountId]?.name ?? 'Unknown',
          type: typeLabel(t.type),
          description: describe(t),
          note: _statementNote(
            t,
            t.personId == null ? null : personsById[t.personId]?.name,
          ),
          amount: t.amount,
        ),
    ];
  }

  // ── Export / Import ───────────────────────────────────────────────────────

  static const backupFormatVersion = 1;

  /// Values must survive `jsonEncode`. Drift hands back real `DateTime`s (and
  /// already applies the Money converter, so amounts arrive as integer paise).
  static Object? _jsonSafe(Object? v) =>
      v is DateTime ? v.toIso8601String() : v;

  /// Undo [_jsonSafe], guided by the column's declared type. JSON has no date
  /// type, so an ISO string going into a `dateTime` column becomes a DateTime.
  // `type` is the column's `GeneratedColumn.type` (drift keeps its class
  // internal, so it arrives as Object and is compared by value).
  static Object? _fromJson(Object? value, Object type) {
    if (value == null) return null;
    if (type == DriftSqlType.dateTime) {
      if (value is String) return DateTime.parse(value);
      // Tolerate an older backup that stored raw unix seconds.
      if (value is int) {
        return DateTime.fromMillisecondsSinceEpoch(value * 1000);
      }
    }
    if (type == DriftSqlType.bool && value is int) return value != 0;
    if (type == DriftSqlType.double && value is int) return value.toDouble();
    return value;
  }

  /// A complete, portable snapshot. Money is exported as **integer paise**, the
  /// same way it is stored — never as a float.
  Future<Map<String, dynamic>> exportAll() async {
    Map<String, dynamic> m(Insertable<dynamic> row) => row
        .toColumns(false)
        .map((k, v) => MapEntry(k, _jsonSafe((v as Variable).value)));

    return {
      'formatVersion': backupFormatVersion,
      'schemaVersion': schemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'accounts': (await select(accounts).get()).map(m).toList(),
      'currencyRates': (await select(currencyRates).get()).map(m).toList(),
      'categories': (await select(categories).get()).map(m).toList(),
      'recurringRules': (await select(recurringRules).get()).map(m).toList(),
      'transactions': (await select(transactions).get()).map(m).toList(),
      'budgets': (await select(budgets).get()).map(m).toList(),
      'multiBudgets': (await select(multiBudgets).get()).map(m).toList(),
      'multiBudgetCategories': (await select(
        multiBudgetCategories,
      ).get()).map(m).toList(),
      'persons': (await select(persons).get()).map(m).toList(),
      'personEntries': (await select(personEntries).get()).map(m).toList(),
      'personEntryTags': (await select(personEntryTags).get()).map(m).toList(),
      'customCurrencies': (await select(
        customCurrencies,
      ).get()).map(m).toList(),
      'reminders': (await select(reminders).get()).map(m).toList(),
      'merchantRules': (await select(merchantRules).get()).map(m).toList(),
      'senderRules': (await select(senderRules).get()).map(m).toList(),
      'tags': (await select(tags).get()).map(m).toList(),
      'transactionTags': (await select(transactionTags).get()).map(m).toList(),
      'recurringRuleTags': (await select(
        recurringRuleTags,
      ).get()).map(m).toList(),
      'tagGroups': (await select(tagGroups).get()).map(m).toList(),
      'tagGroupTags': (await select(tagGroupTags).get()).map(m).toList(),
      'transactionSplits': (await select(
        transactionSplits,
      ).get()).map(m).toList(),
      'transactionLinks': (await select(
        transactionLinks,
      ).get()).map(m).toList(),
      'goalDetails': (await select(goalDetails).get()).map(m).toList(),
      'creditCardDetails': (await select(
        creditCardDetails,
      ).get()).map(m).toList(),
      'allocations': (await select(allocations).get()).map(m).toList(),
      'shoppingLists': (await select(shoppingLists).get()).map(m).toList(),
      'shoppingItems': (await select(shoppingItems).get()).map(m).toList(),
      'loanDetails': (await select(loanDetails).get()).map(m).toList(),
      'groups': (await select(groups).get()).map(m).toList(),
      'groupMembers': (await select(groupMembers).get()).map(m).toList(),
      'groupExpenses': (await select(groupExpenses).get()).map(m).toList(),
      'groupExpenseShares': (await select(
        groupExpenseShares,
      ).get()).map(m).toList(),
      'transactionTemplates': (await select(
        transactionTemplates,
      ).get()).map(m).toList(),
      'transactionTemplateTags': (await select(
        transactionTemplateTags,
      ).get()).map(m).toList(),
      'categoryTemplates': (await select(
        categoryTemplates,
      ).get()).map(m).toList(),
      'categoryTemplateItems': (await select(
        categoryTemplateItems,
      ).get()).map(m).toList(),
      'modes': (await select(modes).get()).map(m).toList(),
      'modeAccounts': (await select(modeAccounts).get()).map(m).toList(),
      'modeCategories': (await select(modeCategories).get()).map(m).toList(),
      'modeTags': (await select(modeTags).get()).map(m).toList(),
      'modeCategoryLimits': (await select(
        modeCategoryLimits,
      ).get()).map(m).toList(),
      'modePlannedCosts': (await select(
        modePlannedCosts,
      ).get()).map(m).toList(),
      // `importAll` clears these two, so they MUST be exported. Otherwise
      // restoring the app's own backup silently wipes un-reviewed capture cards
      // and resets the budget-alert dedupe (re-firing alerts already seen).
      'pendingTxns': (await select(pendingTxns).get()).map(m).toList(),
      'budgetAlerts': (await select(budgetAlerts).get()).map(m).toList(),
      'investmentGroups': (await select(
        investmentGroups,
      ).get()).map(m).toList(),
      'holdings': (await select(holdings).get()).map(m).toList(),
      'holdingEvents': (await select(holdingEvents).get()).map(m).toList(),
      'settings': (await select(
        settings,
      ).get()).map(m).map(_withoutDeviceLock).toList(),
    };
  }

  /// This phone's lock, not the ledger's: [importAll] keeps the importing
  /// phone's own values for every one of these, so a backup has no use for
  /// them. Left in, each backup file carries a plaintext TOTP secret and a
  /// PIN hash a million guesses crack — and once the Connector app uploads
  /// it, so does the GitHub repo's history, for good.
  static const _deviceLockColumns = [
    'passcode_hash',
    'passcode_salt',
    'passcode_length',
    'master_phrase_hash',
    'master_phrase_salt',
    'totp_secret',
    'duress_pin_hash',
    'duress_pin_salt',
    'key_file_hash',
    'key_file_salt',
  ];

  static Map<String, dynamic> _withoutDeviceLock(Map<String, dynamic> row) => {
    ...row,
    for (final column in _deviceLockColumns)
      if (row.containsKey(column)) column: null,
  };

  /// Replace everything with the contents of a backup.
  ///
  /// Runs in a single transaction: if any row is malformed the whole restore
  /// rolls back and the existing ledger survives untouched. Order matters —
  /// parents before children, or the foreign keys reject the insert.
  Future<void> importAll(Map<String, dynamic> data) async {
    final version = data['formatVersion'];
    if (version is! int || version > backupFormatVersion) {
      throw ArgumentError(
        tr('This backup was made by a newer version of the app.'),
      );
    }
    if (data['accounts'] is! List || data['transactions'] is! List) {
      throw ArgumentError(tr('This file is not an XPENC backup.'));
    }

    List<Map<String, Object?>> rows(String key) =>
        ((data[key] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => e.cast<String, Object?>())
            .toList();

    // A backup carries a *ledger*, not the look of the phone it was taken on.
    // Restoring your data onto a new device must not repaint that device, so
    // the theme is read before the wipe and put back after the load. The
    // passcode gets the same treatment for a sharper reason: a backup taken
    // before one was ever set would otherwise silently turn the lock off by
    // importing a null hash over it.
    final localSettings = await select(settings).getSingleOrNull();
    final localTheme = localSettings?.themeName;
    // Whether this phone's backups carry receipt photos (GitHub #233) is a
    // choice about this phone's backups, not part of the ledger.
    final localBackupIncludesReceipts =
        localSettings?.backupIncludesReceipts ?? false;
    final localGlassStyle = localSettings?.glassStyle;
    final localPasscodeHash = localSettings?.passcodeHash;
    final localPasscodeSalt = localSettings?.passcodeSalt;
    // The lock screen takes exactly this many digits, so another phone's
    // length over this phone's hash would make its own PIN untypeable.
    final localPasscodeLength = localSettings?.passcodeLength;
    final localBiometricEnabled = localSettings?.biometricEnabled ?? false;
    // Same reasoning as the passcode fields above, plus: the phrase can
    // never be recovered if lost, so importing a backup must never be able
    // to silently swap in a different (or null) one.
    final localMasterPhraseHash = localSettings?.masterPhraseHash;
    final localMasterPhraseSalt = localSettings?.masterPhraseSalt;
    final localMasterPhraseAttemptThreshold =
        localSettings?.masterPhraseAttemptThreshold ?? 5;
    final localFailedPasscodeAttempts =
        localSettings?.failedPasscodeAttempts ?? 0;
    // Same reasoning again (GitHub #104): which method is shown first, and
    // its TOTP secret if any, describe *this device's* lock, not the
    // ledger — an import must never silently switch it or turn it off.
    final localUnlockMethod = localSettings?.unlockMethod ?? UnlockMethod.pin;
    final localTotpSecret = localSettings?.totpSecret;
    // Same again for which methods are turned on — a backup from a device
    // with a different toggle combination (or one predating these columns
    // entirely, defaulting them) must never silently change which methods
    // unlock *this* device.
    final localPinUnlockEnabled = localSettings?.pinUnlockEnabled ?? true;
    final localMasterPhraseUnlockEnabled =
        localSettings?.masterPhraseUnlockEnabled ?? false;
    final localTotpUnlockEnabled = localSettings?.totpUnlockEnabled ?? false;
    // The duress PIN (GitHub #245) is this phone's too — a restore must
    // neither drop it nor bring in another phone's.
    final localDuressPinHash = localSettings?.duressPinHash;
    final localDuressPinSalt = localSettings?.duressPinSalt;
    final localDuressAction = localSettings?.duressAction ?? DuressAction.decoy;
    // So is the key file (GitHub #242).
    final localKeyFileHash = localSettings?.keyFileHash;
    final localKeyFileSalt = localSettings?.keyFileSalt;
    final localKeyFileUnlockEnabled =
        localSettings?.keyFileUnlockEnabled ?? false;

    // Foreign keys stay ON throughout (SQLite ignores the `foreign_keys` pragma
    // inside a transaction anyway). That is deliberate: a backup pointing at a
    // missing account must blow up and roll back, not import a broken ledger.
    await transaction(() async {
      // Children first, or the deletes violate the foreign keys.
      await _deleteLedger();
      await delete(senderRules).go();
      await delete(settings).go();
      await delete(customCurrencies).go();

      Future<void> load<T extends Table, D>(
        TableInfo<T, D> table,
        String key,
      ) async {
        final columns = table.columnsByName;
        for (final row in rows(key)) {
          final values = <String, Expression<Object>>{};
          for (final entry in row.entries) {
            final column = columns[entry.key];
            // A column this build no longer knows about — skip it rather than
            // fail, so an older backup still restores.
            if (column == null) continue;
            values[entry.key] = Variable(_fromJson(entry.value, column.type));
          }
          await into(table).insert(RawValuesInsertable<D>(values));
        }
      }

      // Parents first, or the inserts violate the foreign keys.
      // `persons` before `transactions` (transactions.person_id), and
      // `transactions` before `person_entries` (person_entries.transaction_id).
      // No foreign key points at it — first, so every currency code below
      // already resolves. An older backup simply has no rows for it.
      await load(customCurrencies, 'customCurrencies');
      await _refreshCustomCurrencies();
      // Categories, tags and transactions point at modes; modes at groups
      // and (a trip wallet) accounts.
      await load(groups, 'groups');
      await load(accounts, 'accounts');
      await load(modes, 'modes');
      // No foreign key references currencyRates, so it can load anywhere —
      // grouped with accounts since that's the other half of "an account's
      // currency resolves to a rate" (AppDatabase.latestRate).
      await load(currencyRates, 'currencyRates');
      await load(categories, 'categories');
      await load(persons, 'persons');
      await load(tags, 'tags');
      // References tags, already loaded above. An older backup simply has no
      // rows for either, so `rows()` yields nothing.
      await load(tagGroups, 'tagGroups');
      await load(tagGroupTags, 'tagGroupTags');
      // A backup taken before v21 has no `goalDetails` key — its (old-shaped)
      // goals live under `savingsGoals` instead. `accounts` is already
      // loaded above, so the linked account's balance is there to snapshot.
      if (data['goalDetails'] != null) {
        await load(goalDetails, 'goalDetails');
      } else {
        for (final row in rows('savingsGoals')) {
          await _createGoalAccountFromLegacy(
            name: row['name'] as String,
            colorValue: row['color_value'] as int,
            iconKey: row['icon_key'] as String,
            isArchived:
                _fromJson(row['is_archived'], DriftSqlType.bool) as bool? ??
                false,
            createdAt:
                _fromJson(row['created_at'], DriftSqlType.dateTime)
                    as DateTime? ??
                DateTime.now(),
            targetAmount: Money(row['target_amount'] as int),
            targetDate:
                _fromJson(row['target_date'], DriftSqlType.dateTime)
                    as DateTime?,
            linkedAccountId: row['account_id'] as int,
          );
        }
      }
      // References accounts, already loaded above. An older backup simply
      // has no rows for it, so `rows()` yields nothing.
      await load(creditCardDetails, 'creditCardDetails');
      await load(loanDetails, 'loanDetails');
      await load(groupMembers, 'groupMembers');
      await load(modeAccounts, 'modeAccounts');
      await load(modeCategories, 'modeCategories');
      await load(modeTags, 'modeTags');
      await load(modeCategoryLimits, 'modeCategoryLimits');
      await load(shoppingLists, 'shoppingLists');
      // Before `transactions`, whose `recurringRuleId` references it — and an
      // older backup simply has no rows for it, so `rows()` yields nothing.
      await load(recurringRules, 'recurringRules');
      // References recurringRules and tags, both already loaded above. An
      // older backup simply has no rows for it, so `rows()` yields nothing.
      await load(recurringRuleTags, 'recurringRuleTags');
      await load(transactions, 'transactions');
      await load(budgets, 'budgets');
      await load(multiBudgets, 'multiBudgets');
      if ((data['schemaVersion'] as int? ?? 0) < 123) await _keepOverAlerts();
      await load(multiBudgetCategories, 'multiBudgetCategories');
      // References accounts and categories, both already loaded above. An
      // older backup simply has no rows for it, so `rows()` yields nothing.
      await load(allocations, 'allocations');
      await load(personEntries, 'personEntries');
      // References personEntries and tags, both loaded above. An older
      // backup simply has no rows for it, so `rows()` yields nothing.
      await load(personEntryTags, 'personEntryTags');
      // Shares point at the transactions and person entries an expense
      // created, so both load after those.
      await load(groupExpenses, 'groupExpenses');
      await load(groupExpenseShares, 'groupExpenseShares');
      await load(transactionTemplates, 'transactionTemplates');
      await load(transactionTemplateTags, 'transactionTemplateTags');
      await load(categoryTemplates, 'categoryTemplates');
      await load(categoryTemplateItems, 'categoryTemplateItems');
      // Points at a transaction once paid.
      await load(modePlannedCosts, 'modePlannedCosts');
      await load(reminders, 'reminders');
      await load(merchantRules, 'merchantRules');
      await load(senderRules, 'senderRules');
      // These reference accounts/transactions/categories, so they come last.
      // An older backup simply has no rows for them — `rows()` yields nothing.
      await load(pendingTxns, 'pendingTxns');
      await load(budgetAlerts, 'budgetAlerts');
      // Both reference transactions/categories/tags, so they come after all
      // three are loaded.
      await load(transactionTags, 'transactionTags');
      await load(transactionSplits, 'transactionSplits');
      await load(transactionLinks, 'transactionLinks');
      await load(shoppingItems, 'shoppingItems');
      // Investments point only at each other. An older backup simply has no
      // rows for them.
      await load(investmentGroups, 'investmentGroups');
      await load(holdings, 'holdings');
      await load(holdingEvents, 'holdingEvents');
      await load(settings, 'settings');

      if (localTheme != null) {
        await update(settings).write(
          SettingsCompanion(
            themeName: Value(localTheme),
            glassStyle: Value(localGlassStyle),
            passcodeHash: Value(localPasscodeHash),
            passcodeSalt: Value(localPasscodeSalt),
            passcodeLength: Value(localPasscodeLength),
            biometricEnabled: Value(localBiometricEnabled),
            masterPhraseHash: Value(localMasterPhraseHash),
            masterPhraseSalt: Value(localMasterPhraseSalt),
            masterPhraseAttemptThreshold: Value(
              localMasterPhraseAttemptThreshold,
            ),
            failedPasscodeAttempts: Value(localFailedPasscodeAttempts),
            unlockMethod: Value(localUnlockMethod),
            totpSecret: Value(localTotpSecret),
            pinUnlockEnabled: Value(localPinUnlockEnabled),
            masterPhraseUnlockEnabled: Value(localMasterPhraseUnlockEnabled),
            totpUnlockEnabled: Value(localTotpUnlockEnabled),
            duressPinHash: Value(localDuressPinHash),
            duressPinSalt: Value(localDuressPinSalt),
            duressAction: Value(localDuressAction),
            backupIncludesReceipts: Value(localBackupIncludesReceipts),
            keyFileHash: Value(localKeyFileHash),
            keyFileSalt: Value(localKeyFileSalt),
            keyFileUnlockEnabled: Value(localKeyFileUnlockEnabled),
          ),
        );
      }
    });

    // The cache is only as good as the ledger it was built from.
    await recalculateBalances();
    // A backup from before 1.6.5 carries loan accounts but no loan rows.
    await repairLoansWithoutDetails();

    if ((await select(settings).get()).isEmpty) {
      await into(settings).insert(const SettingsCompanion());
    }

    // A backup made with "Include receipt photos" (GitHub #233) brings
    // them back here — after the ledger, which is what they belong to.
    final receipts = data[receiptsBackupKey];
    if (receipts is Map) await restoreReceiptImages(receipts);
  }

  // ── Receipt photos in backups (GitHub #233) ─────────────────────────────

  /// Where a backup keeps its receipt photos: file name → base64 bytes.
  /// Only in a backup made with [Settings.backupIncludesReceipts] on; a
  /// backup without it restores exactly as before.
  static const receiptsBackupKey = 'receipts';

  /// The last part of a receipt reference — a phone's file path or XPENC
  /// web's image reference — which is what a backup files the photo under.
  /// Each one is a microsecond timestamp, so they don't collide.
  static String receiptFileName(String ref) {
    final slash = ref.lastIndexOf(RegExp(r'[/\\:]'));
    return slash == -1 ? ref : ref.substring(slash + 1);
  }

  /// Every receipt photo the ledger points at and this device still has,
  /// for a backup: file name → base64.
  Future<Map<String, String>> receiptImagesForBackup() async {
    final refs = await _receiptRefs();
    final out = <String, String>{};
    for (final ref in refs) {
      final bytes = await StoredImages.read(ref);
      if (bytes == null) continue;
      out[receiptFileName(ref)] = base64Encode(bytes);
    }
    return out;
  }

  /// How many receipt photos the ledger points at, and how many bytes they
  /// take — what "Include receipt photos" would add to a backup.
  Future<({int count, int bytes})> receiptImagesSize() async {
    var count = 0, bytes = 0;
    for (final ref in await _receiptRefs()) {
      final data = await StoredImages.read(ref);
      if (data == null) continue;
      count++;
      bytes += data.length;
    }
    return (count: count, bytes: bytes);
  }

  Future<Set<String>> _receiptRefs() async {
    final rows =
        await (selectOnly(transactions, distinct: true)
              ..addColumns([transactions.imagePath])
              ..where(transactions.imagePath.isNotNull()))
            .get();
    return {for (final r in rows) ?r.read(transactions.imagePath)};
  }

  /// Puts a backup's receipt photos ([receipts], file name → base64) back
  /// on this device and points each transaction at its photo. One already
  /// here — restoring onto the same phone — is left alone. Returns how many
  /// were written. A photo that can't be read is skipped, never fatal: the
  /// ledger is already in.
  Future<int> restoreReceiptImages(Map<dynamic, dynamic> receipts) async {
    var written = 0;
    for (final ref in await _receiptRefs()) {
      final name = receiptFileName(ref);
      final encoded = receipts[name];
      if (encoded is! String) continue;
      // (A read, not `existsSync`: on the web that only checks the
      // reference's shape.)
      if (await StoredImages.read(ref) != null) continue;
      try {
        final stored = await StoredImages.store(
          'receipts',
          base64Decode(encoded),
          extension: StoredImages.extensionOf(name),
        );
        await (update(transactions)..where((t) => t.imagePath.equals(ref)))
            .write(TransactionsCompanion(imagePath: Value(stored)));
        written++;
      } catch (_) {
        // That one photo stays missing; the rest go on.
      }
    }
    return written;
  }

  /// Accountant / Tally friendly. Amounts as plain decimal rupees.
  Future<String> transactionsCsv() async {
    final txs = await (select(
      transactions,
    )..orderBy([(t) => OrderingTerm(expression: t.date)])).get();
    final accs = {for (final a in await select(accounts).get()) a.id: a.name};
    final cats = {for (final c in await select(categories).get()) c.id: c.name};
    final ppl = {for (final p in await select(persons).get()) p.id: p.name};

    String esc(String? s) {
      final v = s ?? '';
      return v.contains(RegExp('[",\n]')) ? '"${v.replaceAll('"', '""')}"' : v;
    }

    final b = StringBuffer(
      'Date,Type,Amount,Account,To Account,Category,Person,Note,'
      'Foreign Amount,Foreign Currency\n',
    );
    for (final t in txs) {
      final d = t.date;
      final date =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';
      b
        ..write(date)
        ..write(',')
        ..write(t.type.name)
        ..write(',')
        ..write((t.amount.paise / 100).toStringAsFixed(2))
        ..write(',')
        ..write(esc(accs[t.accountId]))
        ..write(',')
        ..write(esc(t.toAccountId == null ? '' : accs[t.toAccountId]))
        ..write(',')
        ..write(esc(t.categoryId == null ? '' : cats[t.categoryId]))
        ..write(',')
        ..write(esc(t.personId == null ? '' : ppl[t.personId]))
        ..write(',')
        ..write(esc(t.note))
        ..write(',')
        ..write(
          t.foreignAmount == null
              ? ''
              : (t.foreignAmount!.paise / 100).toStringAsFixed(2),
        )
        ..write(',')
        ..write(esc(t.foreignCurrencyCode))
        ..write('\n');
    }
    return b.toString();
  }
}

/// [AppDatabase.linkPersonFriend]: that Connector friend is already
/// [person].
class FriendAlreadyLinked implements Exception {
  const FriendAlreadyLinked(this.person);
  final PersonRow person;
}

/// What [AppDatabase.payRecurringRuleNowResult] did.
enum PayNowResult {
  /// One occurrence posted today; the rule moved to the one after.
  posted,

  /// A card bill with nothing left on the statement — nothing posted, and
  /// the date stands.
  nothingOwed,

  /// The occurrence the user confirmed had already posted (the app caught
  /// it up meanwhile) — nothing more was paid (GitHub #203).
  alreadyPosted,
}
