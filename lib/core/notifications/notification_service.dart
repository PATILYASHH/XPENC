import 'dart:async';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../data/database.dart';
import '../budget_cycle.dart';
import '../../data/modes_db.dart';
import '../../data/multi_budgets_db.dart';
import '../../data/tables.dart';
import '../money.dart';
import '../platform/platform_features.dart';
import '../../core/l10n/l10n.dart';
import '../l10n/pack_store.dart';
import 'quick_add_summary.dart';

/// Local notifications only. Nothing leaves the device.
/// Which of a budget's alert [levels] (ascending percents, GitHub #186) to
/// act on now that [pct] of it is spent: the one to [fire] — the highest
/// newly reached, so a purchase that jumps past several says so once — and
/// the rest to [pass], marked as seen so they don't trail in after it. Past
/// the budget (`pct > 1`) nothing fires: the overspent alert speaks for
/// them all. [claimed] levels have fired already this period, and so has
/// every level up to [legacyUpTo] — the one threshold an older build
/// alerted at.
({int? fire, List<int> pass}) budgetAlertStep({
  required List<int> levels,
  required double pct,
  required Set<int> claimed,
  int? legacyUpTo,
}) {
  final fresh = [
    for (final l in levels)
      if (pct >= l / 100 &&
          !claimed.contains(l) &&
          (legacyUpTo == null || l > legacyUpTo))
        l,
  ];
  if (fresh.isEmpty) return (fire: null, pass: const []);
  if (pct > 1.0) return (fire: null, pass: fresh);
  return (fire: fresh.last, pass: fresh.sublist(0, fresh.length - 1));
}

class NotificationService {
  NotificationService(this._db);

  final AppDatabase _db;
  final _plugin = FlutterLocalNotificationsPlugin();
  var _ready = false;

  static const _budgetChannel = AndroidNotificationChannel(
    'budgets',
    'Budget alerts',
    description: 'Warns when a category nears or passes its limit.',
    importance: Importance.high,
  );

  static const _reminderChannel = AndroidNotificationChannel(
    'reminders',
    'Payment reminders',
    description: 'Reminds you about a planned payment on its due date.',
    importance: Importance.high,
  );

  static const _captureChannel = AndroidNotificationChannel(
    'capture',
    'Detected transactions',
    description: 'A bank message was detected and is waiting for review.',
    importance: Importance.defaultImportance,
  );

  static const _autoChannel = AndroidNotificationChannel(
    'auto',
    'Auto money in & out',
    description: 'Warns ahead of an auto-post, and confirms once one lands.',
    importance: Importance.high,
  );

  static const _expenseNudgeChannel = AndroidNotificationChannel(
    'expense_nudge',
    'Daily logging reminder',
    description:
        "A daily nudge to log today's spending — not tied to any "
        'specific bill.',
    importance: Importance.defaultImportance,
  );

  static const _quickAddChannel = AndroidNotificationChannel(
    'quick_add',
    'Quick add shortcut',
    description:
        'A standing, silent notification with "Add money out" / "Add '
        'money in" buttons.',
    importance: Importance.low,
  );

  static const _quickAddExpenseAction = 'quick_add_expense';
  static const _quickAddIncomeAction = 'quick_add_income';

  Future<void> init() async {
    // Never ready on the web: every reminder and alert below no-ops there.
    if (_ready || !PlatformFeatures.notifications) return;
    try {
      tzdata.initializeTimeZones();
      // The app is India-first. Period boundaries and scheduled reminders must
      // agree with the user's wall clock, not UTC.
      tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));

      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          // Nothing asked at launch — same as Android, the grant is
          // requested when the user turns notifications on.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestSoundPermission: false,
            requestBadgePermission: false,
          ),
        ),
        // Neither quick-add action sets `showsUserInterface`, so Android
        // never brings the app to the foreground — the reply is delivered
        // to `_quickAddBackgroundResponse` on its own background isolate.
        // `onDidReceiveNotificationResponse` (foreground) has nothing to
        // handle right now — nothing else in the app defines an action.
        onDidReceiveBackgroundNotificationResponse: _quickAddBackgroundResponse,
      );

      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        await android.createNotificationChannel(_budgetChannel);
        await android.createNotificationChannel(_reminderChannel);
        await android.createNotificationChannel(_captureChannel);
        await android.createNotificationChannel(_autoChannel);
        await android.createNotificationChannel(_expenseNudgeChannel);
        await android.createNotificationChannel(_quickAddChannel);
      }
      _ready = true;
    } catch (e, s) {
      // A notification failure must never take the app down.
      debugPrint('NotificationService.init failed: $e\n$s');
    }
  }

  /// Android 13+ requires an explicit runtime grant; iOS always does.
  Future<bool> requestPermission() async {
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      return await ios.requestPermissions(alert: true, sound: true) ?? false;
    }
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return false;
    return await android.requestNotificationsPermission() ?? false;
  }

  NotificationDetails _details(AndroidNotificationChannel c) =>
      NotificationDetails(
        android: AndroidNotificationDetails(
          c.id,
          c.name,
          channelDescription: c.description,
          importance: c.importance,
          priority: Priority.high,
        ),
      );

  /// Returns whether the notification was actually delivered. Callers that
  /// "claim" a one-shot alert must release the claim when this returns false,
  /// or the alert is lost for the rest of the period.
  Future<bool> _show(
    int id,
    String title,
    String body,
    AndroidNotificationChannel channel,
  ) async {
    if (!_ready) return false;
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: _details(channel),
      );
      return true;
    } catch (e) {
      debugPrint('notification show failed: $e');
      return false;
    }
  }

  // ── Budgets ───────────────────────────────────────────────────────────────

  /// Fires **at most once per category per period per level**, enforced by the
  /// `budget_alerts` table — otherwise every purchase would notify.
  ///
  /// Only expenses count. Transfers and person movements are excluded upstream
  /// by `watchSpendByCategory`, which is what makes these numbers trustworthy.
  Future<void> checkBudgets() async {
    final settings = await _db.getSettings();
    if (!settings.notificationsEnabled) return;

    // Bail out BEFORE claiming anything. `checkBudgets` fires from a provider
    // listener that can run before `init()` completes; claiming an alert we
    // cannot show would silence it for the whole period.
    if (!_ready) return;

    // The budgets' own period — payday to payday on a custom cycle (#182),
    // as Budgets shows it — not the calendar month. On the default cycle
    // the two are the same month, under the same key.
    final anchor = budgetPeriodAnchorFor(
      DateTime.now(),
      settings.budgetStartDay,
    );
    final (:start, :end) = budgetPeriodFor(anchor, settings.budgetStartDay);
    final periodKey = AppDatabase.periodKeyOf(anchor);

    final alerting = budgetsThatAlert(
      await _db.watchMultiBudgets().first,
      settings.mainBudgetId,
      DateTime.now(),
    );
    await _checkMultiBudgets(
      alerting.named,
      anchor,
      settings.budgetStartDay,
      periodKey,
    );
    if (!alerting.monthly) return;

    final budgets = await _db.watchBudgets().first;
    if (budgets.isEmpty) return;
    final spend = await _db.watchSpendByCategory(start, end).first;

    for (final b in budgets) {
      if (b.amount.isZero) continue;
      final spent = spend[b.categoryId] ?? const Money.zero();
      final pct = spent.paise / b.amount.paise;

      final category = await _db.categoryById(b.categoryId);
      if (category == null) continue;

      if (pct > 1.0) {
        await _fireOnce(
          categoryId: b.categoryId,
          periodKey: periodKey,
          level: AlertLevel.overspent,
          id: 100000 + b.categoryId,
          title: tr('Overspent on {0}', [category.name]),
          body: tr(
            'You have spent {0} of '
            '{1}.',
            [MoneyFormat.symbol(spent), MoneyFormat.symbol(b.amount)],
          ),
        );
      }
      await _checkLevels(
        b,
        category.name,
        pct: pct,
        spent: spent,
        periodKey: periodKey,
      );
    }
  }

  /// A budget's own alert levels (GitHub #186) — see [budgetAlertStep]
  /// for which fire.
  ///
  /// Each level is claimed under its own key (`2026-11@50`). A claim under
  /// the bare period key is the single "almost used" alert from before
  /// levels existed, and stands for every level up to the old threshold —
  /// so updating mid-month doesn't repeat an alert already seen.
  Future<void> _checkLevels(
    BudgetRow b,
    String categoryName, {
    required double pct,
    required Money spent,
    required String periodKey,
  }) async {
    String keyFor(int level) => '$periodKey@$level';
    Future<bool> claimed(String key) => _db.hasBudgetAlert(
      categoryId: b.categoryId,
      periodKey: key,
      level: AlertLevel.threshold,
    );
    final levels = b.alertLevelsPct;
    if (!levels.any((l) => pct >= l / 100)) return;
    final step = budgetAlertStep(
      levels: levels,
      pct: pct,
      claimed: {
        for (final l in levels)
          if (await claimed(keyFor(l))) l,
      },
      legacyUpTo: await claimed(periodKey) ? b.alertThresholdPct : null,
    );
    for (final level in step.pass) {
      await _db.claimBudgetAlert(
        categoryId: b.categoryId,
        periodKey: keyFor(level),
        level: AlertLevel.threshold,
      );
    }
    final top = step.fire;
    if (top == null) return;
    final usedUp = top >= 100;
    await _fireOnce(
      categoryId: b.categoryId,
      periodKey: keyFor(top),
      level: AlertLevel.threshold,
      // One notification per budget, replaced as it climbs rather than
      // piling up in the shade.
      id: 200000 + b.categoryId,
      title: usedUp
          ? tr('{0} budget used up', [categoryName])
          : tr('{0} budget {1}% used', [categoryName, top]),
      body: usedUp
          ? tr('You have spent all {0}.', [MoneyFormat.symbol(b.amount)])
          : tr(
              'You have spent {0} of '
              '{1} ({2}%).',
              [
                MoneyFormat.symbol(spent),
                MoneyFormat.symbol(b.amount),
                (pct * 100).round(),
              ],
            ),
    );
  }

  /// The same alerts for budgets over several categories (GitHub #229): each
  /// level once a period, and once for going over. One with its own dates
  /// has a single period, and stays quiet after its last day.
  Future<void> _checkMultiBudgets(
    List<MultiBudget> budgets,
    DateTime month,
    int startDay,
    String monthKey,
  ) async {
    if (budgets.isEmpty) return;
    final all = await _db.select(_db.categories).get();
    final now = DateTime.now();
    for (final (:budget, :categoryIds, limits: _) in budgets) {
      if (budget.amount.isZero) continue;
      final window = budget.windowFor(month, startDay);
      if (now.isAfter(window.end)) continue;
      final periodKey = budget.hasDates
          ? '${DateFormat('yyyyMMdd', 'en').format(window.start)}-'
                '${DateFormat('yyyyMMdd', 'en').format(window.end)}'
          : monthKey;
      final spend = await _db
          .watchSpendByCategory(window.start, window.end)
          .first;
      var spent = const Money.zero();
      for (final id in multiBudgetCoverage(categoryIds, all)) {
        spent += spend[id] ?? const Money.zero();
      }
      final pct = spent.paise / budget.amount.paise;
      final sent = _db.multiBudgetAlertsSent(budget, periodKey);
      final step = budgetAlertStep(
        levels: budget.alertLevelsPct,
        pct: pct,
        claimed: {for (final s in sent) ?int.tryParse(s)},
      );
      final over = pct > 1.0 && !sent.contains('over');
      final top = step.fire;
      if (!over && top == null) continue;
      final marks = {
        for (final l in step.pass) '$l',
        if (top != null) '$top',
        if (over) 'over',
      };
      if (!await _db.claimMultiBudgetAlerts(budget.id, periodKey, marks)) {
        continue;
      }
      final amounts = [
        MoneyFormat.symbol(spent),
        MoneyFormat.symbol(budget.amount),
      ];
      final shown = await _show(
        900000 + budget.id,
        over
            ? tr('Overspent on {0}', [budget.name])
            : top! >= 100
            ? tr('{0} budget used up', [budget.name])
            : tr('{0} budget {1}% used', [budget.name, top]),
        over
            ? tr('You have spent {0} of {1}.', amounts)
            : top! >= 100
            ? tr('You have spent all {0}.', [amounts.last])
            : tr('You have spent {0} of {1} ({2}%).', [
                ...amounts,
                (pct * 100).round(),
              ]),
        _budgetChannel,
      );
      if (!shown) {
        await _db.releaseMultiBudgetAlerts(budget.id, periodKey, marks);
      }
    }
  }

  /// Claim the one-shot alert, show it, and **release the claim if the show
  /// failed**. Without the release, a single failed delivery would silence this
  /// alert for the entire period.
  Future<void> _fireOnce({
    required int categoryId,
    required String periodKey,
    required AlertLevel level,
    required int id,
    required String title,
    required String body,
  }) async {
    final fresh = await _db.claimBudgetAlert(
      categoryId: categoryId,
      periodKey: periodKey,
      level: level,
    );
    if (!fresh) return;

    final shown = await _show(id, title, body, _budgetChannel);
    if (!shown) {
      await _db.releaseBudgetAlert(
        categoryId: categoryId,
        periodKey: periodKey,
        level: level,
      );
    }
  }

  // ── Reminders ─────────────────────────────────────────────────────────────

  /// Reschedules every open reminder. Safe to call on every app start.
  Future<void> syncReminders() async {
    if (!_ready) return;
    final settings = await _db.getSettings();
    final all = await _db.watchReminders().first;

    for (final r in all) {
      await _cancel(_reminderId(r.id));
      if (!settings.notificationsEnabled) continue;
      if (r.status != ReminderStatus.open) continue;

      final fireAt = _fireTimeFor(r);
      if (fireAt == null) continue;

      final amount = r.amount == null
          ? ''
          : ' — ${MoneyFormat.symbol(r.amount!)}';
      final verb = r.direction == ReminderDirection.pay
          ? tr('Pay')
          : tr('Collect');

      try {
        await _plugin.zonedSchedule(
          id: _reminderId(r.id),
          title: '$verb: ${r.title}',
          body: tr(
            'Due {0}{1}. Nothing has been posted — '
            'confirm it in the app.',
            [_dayLabel(r.dueDate), amount],
          ),
          scheduledDate: tz.TZDateTime.from(fireAt, tz.local),
          notificationDetails: _details(_reminderChannel),
          // Inexact avoids needing SCHEDULE_EXACT_ALARM. A bill reminder does
          // not need second precision.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      } catch (e) {
        debugPrint('reminder schedule failed: $e');
      }
    }
  }

  /// When a reminder should actually buzz, or `null` if it is genuinely past.
  ///
  /// `dueDate` is a calendar day, i.e. midnight. Naively firing at
  /// `dueDate - notifyDaysBefore` means a reminder created for **today** has a
  /// fire time in the past and is silently dropped — you would never be told
  /// about the bill due today. Fire it shortly, and prefer a civilised
  /// [_reminderHour] on future days rather than midnight.
  static const _reminderHour = 9;

  static DateTime? _fireTimeFor(ReminderRow r) {
    final now = DateTime.now();
    final day = r.dueDate.subtract(Duration(days: r.notifyDaysBefore));
    final at = DateTime(day.year, day.month, day.day, _reminderHour);

    if (at.isAfter(now)) return at;

    // Fire time already passed. If the due date itself has not, nudge it to
    // just after now so a same-day reminder still arrives.
    final endOfDueDay = DateTime(
      r.dueDate.year,
      r.dueDate.month,
      r.dueDate.day,
      23,
      59,
    );
    if (endOfDueDay.isAfter(now)) {
      return now.add(const Duration(minutes: 1));
    }
    return null; // genuinely overdue — the Calendar shows it instead
  }

  static int _reminderId(int id) => 300000 + id;

  Future<void> _cancel(int id) async {
    try {
      await _plugin.cancel(id: id);
    } catch (_) {
      /* already gone */
    }
  }

  Future<void> cancelReminder(int reminderId) =>
      _cancel(_reminderId(reminderId));

  static String _dayLabel(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

  // ── Capture ───────────────────────────────────────────────────────────────

  Future<void> notifyDetected(int count) async {
    if (count <= 0) return;
    final settings = await _db.getSettings();
    if (!settings.notificationsEnabled) return;
    await _show(
      400000,
      count == 1
          ? tr('1 transaction detected')
          : tr('{0} transactions detected', [count]),
      tr('Open the app to review and categorise.'),
      _captureChannel,
    );
  }

  // ── Recurring rules (Auto) ────────────────────────────────────────────────

  /// Reschedules the "coming up" alert for every active rule. Safe to call on
  /// every app start/resume, and right after [AppDatabase.runDueRecurringRules]
  /// advances each rule's `nextDueDate` — this always reads that fresh value,
  /// so it never warns about an occurrence that already posted.
  Future<void> syncRecurringNotifications() async {
    if (!_ready) return;
    final settings = await _db.getSettings();
    final rules = await _db.watchRecurringRules().first;

    for (final r in rules) {
      await _cancel(_recurringId(r.id));
      if (!settings.notificationsEnabled || !r.isActive) continue;

      final fireAt = _recurringFireTimeFor(r);
      if (fireAt == null) continue;

      final account = await _db.watchAccount(r.accountId).first;
      final accountName = account?.name ?? tr('your account');
      final isExpense = r.kind == CategoryKind.expense;
      final title = isExpense
          ? tr('{0}: auto-pay coming up', [r.name])
          : tr('{0}: expected soon', [r.name]);
      final body = r.payCardStatement
          // A card bill's amount is the statement's, known only on the day.
          ? tr(
              "What's left of the statement will be paid from {0} on "
              '{1}. Keep it ready.',
              [accountName, _dayLabel(r.nextDueDate)],
            )
          : isExpense
          ? tr(
              '{0} will be auto-deducted from '
              '{1} on {2}. Keep that much ready.',
              [
                MoneyFormat.symbol(r.amount),
                accountName,
                _dayLabel(r.nextDueDate),
              ],
            )
          : tr(
              '{0} is expected in {1} '
              'on {2}.',
              [
                MoneyFormat.symbol(r.amount),
                accountName,
                _dayLabel(r.nextDueDate),
              ],
            );

      try {
        await _plugin.zonedSchedule(
          id: _recurringId(r.id),
          title: title,
          body: body,
          scheduledDate: tz.TZDateTime.from(fireAt, tz.local),
          notificationDetails: _details(_autoChannel),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      } catch (e) {
        debugPrint('recurring rule schedule failed: $e');
      }
    }
  }

  /// Mirrors [_fireTimeFor]: a same-day rule (or one whose warning window has
  /// already passed) still fires shortly rather than silently never firing.
  static DateTime? _recurringFireTimeFor(RecurringRuleRow r) {
    final now = DateTime.now();
    final day = r.nextDueDate.subtract(Duration(days: r.notifyDaysBefore));
    final at = DateTime(day.year, day.month, day.day, _reminderHour);

    if (at.isAfter(now)) return at;

    final endOfDueDay = DateTime(
      r.nextDueDate.year,
      r.nextDueDate.month,
      r.nextDueDate.day,
      23,
      59,
    );
    if (endOfDueDay.isAfter(now)) {
      return now.add(const Duration(minutes: 1));
    }
    return null; // the next run of runDueRecurringRules will post it instead
  }

  static int _recurringId(int id) => 600000 + id;

  // ── Credit card statements (GitHub #91) ──────────────────────────────────

  /// Reschedules the payment-due reminder for every credit card tracking a
  /// statement cycle. Safe to call on every app open/resume — unlike a
  /// stored [ReminderRow], there is nothing to "advance": the due date is
  /// always recomputed fresh from [AppDatabase.creditCardNextDueDate], so a
  /// sync after the due date has passed naturally schedules the *next* one.
  Future<void> syncCreditCardReminders() async {
    if (!_ready) return;
    final settings = await _db.getSettings();
    final details = await _db.allCreditCardDetails();
    // A card whose bill pays itself (#183) is warned about by that rule's
    // own coming-up alert; "pay by" would tell the user to do it twice.
    final paysItself = {
      for (final r in await _db.watchRecurringRules().first)
        if (r.payCardStatement && r.isActive) r.toAccountId,
    };

    for (final d in details) {
      await _cancel(_creditCardReminderId(d.accountId));
      if (!settings.notificationsEnabled) continue;
      if (paysItself.contains(d.accountId)) continue;

      final dueDate = AppDatabase.creditCardNextDueDate(
        today: DateTime.now(),
        statementDay: d.statementDay,
        dueDay: d.dueDay,
      );
      final fireAt = _fireTimeForDueDate(dueDate, d.notifyDaysBefore);
      if (fireAt == null) continue;

      final account = await _db.watchAccount(d.accountId).first;
      final cardName = account?.name ?? tr('your card');

      try {
        await _plugin.zonedSchedule(
          id: _creditCardReminderId(d.accountId),
          title: tr('{0}: payment due {1}', [cardName, _dayLabel(dueDate)]),
          body: tr('Pay by {0} to avoid interest or a late fee.', [
            _dayLabel(dueDate),
          ]),
          scheduledDate: tz.TZDateTime.from(fireAt, tz.local),
          notificationDetails: _details(_reminderChannel),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      } catch (e) {
        debugPrint('credit card reminder schedule failed: $e');
      }
    }
  }

  /// Mirrors [_fireTimeFor]/[_recurringFireTimeFor]: a same-day due date (or
  /// one whose warning window already passed) still fires shortly rather
  /// than silently never firing.
  static DateTime? _fireTimeForDueDate(DateTime dueDate, int notifyDaysBefore) {
    final now = DateTime.now();
    final day = dueDate.subtract(Duration(days: notifyDaysBefore));
    final at = DateTime(day.year, day.month, day.day, _reminderHour);

    if (at.isAfter(now)) return at;

    final endOfDueDay = DateTime(
      dueDate.year,
      dueDate.month,
      dueDate.day,
      23,
      59,
    );
    if (endOfDueDay.isAfter(now)) {
      return now.add(const Duration(minutes: 1));
    }
    return null; // genuinely overdue — the account's own page shows it
  }

  static int _creditCardReminderId(int accountId) => 700000 + accountId;

  /// One-shot confirmation after [AppDatabase.runDueRecurringRules] posts
  /// something — nothing about "auto" should ever land in the ledger silently.
  /// The ON mode's (trip's) budget and category limits at 80% and 100% —
  /// each alert once per mode (see `Modes.alerts`). Run whenever the ledger
  /// changes, like [checkBudgets].
  Future<void> checkModeAlerts() async {
    if (!_ready) return;
    final settings = await _db.getSettings();
    final modeId = settings.activeModeId;
    if (modeId == null || !settings.notificationsEnabled) return;
    final sent = <String>[];
    for (final (i, a) in (await _db.dueModeAlerts(modeId)).indexed) {
      if (await _show(
        800000 + modeId * 100 + i,
        a.title,
        a.body,
        _budgetChannel,
      )) {
        sent.add(a.key);
      }
    }
    if (sent.isNotEmpty) await _db.markModeAlerts(modeId, sent);
  }

  Future<void> notifyAutoPosted(int count) async {
    if (count <= 0) return;
    final settings = await _db.getSettings();
    if (!settings.notificationsEnabled) return;
    await _show(
      500000,
      count == 1
          ? tr('1 auto-transaction posted')
          : tr('{0} auto-transactions posted', [count]),
      tr('Open Auto to review what was posted.'),
      _autoChannel,
    );
  }

  // ── Expense reminder ─────────────────────────────────────────────────────

  static const _expenseNudgeId = 700000;

  /// A daily repeat at the chosen wall-clock time — [DateTimeComponents.time]
  /// is what makes `zonedSchedule` re-fire every day instead of once. Safe to
  /// call on every app start/resume, same as the other `sync*` methods.
  Future<void> syncExpenseReminder() async {
    if (!_ready) return;
    await _cancel(_expenseNudgeId);

    final settings = await _db.getSettings();
    if (!settings.notificationsEnabled || !settings.expenseReminderEnabled) {
      return;
    }

    final now = tz.TZDateTime.now(tz.local);
    var fireAt = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      settings.expenseReminderHour,
      settings.expenseReminderMinute,
    );
    if (fireAt.isBefore(now)) {
      fireAt = fireAt.add(const Duration(days: 1));
    }

    try {
      await _plugin.zonedSchedule(
        id: _expenseNudgeId,
        title: tr('Log today\'s spending'),
        body: tr("A minute now beats reconstructing it from memory later."),
        scheduledDate: fireAt,
        notificationDetails: _details(_expenseNudgeChannel),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    } catch (e) {
      debugPrint('expense reminder schedule failed: $e');
    }
  }

  // ── Quick add ─────────────────────────────────────────────────────────────

  static const _quickAddId = 800000;
  static const _quickAddResultId = 810000;

  /// Shows or cancels the standing "Add expense" / "Add income" notification
  /// to match [Settings.notificationQuickAddEnabled]. Safe to call on every
  /// app start/resume and right after the setting changes, same as the
  /// other `sync*` methods.
  ///
  /// Also gated on [Settings.notificationsEnabled] — the master switch is
  /// what requests the Android 13+ runtime permission in the first place
  /// (see [requestPermission]), so a shortcut nobody granted permission for
  /// would just silently fail to show.
  Future<void> syncQuickAddNotification() async {
    if (!_ready) return;
    final settings = await _db.getSettings();
    if (!PlatformFeatures.quickAddNotification ||
        !settings.notificationsEnabled ||
        !settings.notificationQuickAddEnabled) {
      await _cancel(_quickAddId);
      return;
    }

    try {
      await _showQuickAddShortcut(
        _plugin,
        settings.notificationSummaryEnabled ? _summary : null,
      );
    } catch (e) {
      debugPrint('quick add notification failed: $e');
    }
  }

  /// This period's spending, for the quick-add notification (GitHub #256)
  /// — built by `quickAddSummaryProvider`, null until the ledger is read.
  static QuickAddSummary? _summary;

  /// Puts [summary] on the quick-add notification, if it changed. Saved
  /// for the background isolate too — see [QuickAddSummary].
  Future<void> updateQuickAddSummary(QuickAddSummary? summary) async {
    if (summary == _summary) return;
    _summary = summary;
    await QuickAddSummary.store(summary);
    await syncQuickAddNotification();
  }

  /// Posts the standing shortcut. Also re-posted, unchanged, after every
  /// reply: Android keeps the reply field spinning until the notification
  /// it was typed into is posted again — a result shown under another id
  /// never stops it.
  ///
  /// With a [summary] it reads like a progress card (GitHub #256): "X of Y
  /// spent", a bar, what's left and, expanded, the top categories — the
  /// reply buttons stay underneath. Private on the lock screen, since it
  /// carries amounts.
  static Future<void> _showQuickAddShortcut(
    FlutterLocalNotificationsPlugin plugin, [
    QuickAddSummary? summary,
  ]) => plugin.show(
    id: _quickAddId,
    title: summary?.title ?? tr('Quick add'),
    body: summary?.body ?? tr('Reply with an amount to log money out or in.'),
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _quickAddChannel.id,
        _quickAddChannel.name,
        channelDescription: _quickAddChannel.description,
        importance: _quickAddChannel.importance,
        priority: Priority.low,
        playSound: false,
        enableVibration: false,
        // Re-posting after a reply must not buzz or flash again.
        onlyAlertOnce: true,
        subText: summary == null ? null : tr('Quick add'),
        styleInformation: summary == null
            ? null
            : BigTextStyleInformation(
                summary.expanded,
                contentTitle: summary.title,
              ),
        showProgress: summary?.percent != null,
        maxProgress: 100,
        progress: (summary?.percent ?? 0).clamp(0, 100),
        visibility: summary == null ? null : NotificationVisibility.private,
        // A shortcut, not an alert — stays until the setting is turned
        // back off, and a swipe shouldn't quietly disable the feature.
        ongoing: true,
        autoCancel: false,
        actions: [
          AndroidNotificationAction(
            _quickAddExpenseAction,
            tr('Add money out'),
            cancelNotification: false,
            inputs: [AndroidNotificationActionInput(label: tr('Amount'))],
          ),
          AndroidNotificationAction(
            _quickAddIncomeAction,
            tr('Add money in'),
            cancelNotification: false,
            inputs: [AndroidNotificationActionInput(label: tr('Amount'))],
          ),
        ],
      ),
    ),
  );
}

/// The other half of quick add: the user typed an amount into the reply
/// field and hit send. Neither action sets `showsUserInterface`, so Android
/// never brings the app to the foreground for this — it hands the reply to
/// a background isolate instead, which is why this has to be a top-level
/// function (`@pragma('vm:entry-point')` is required by
/// flutter_local_notifications for exactly this case), not a method on
/// [NotificationService]. It builds its own tiny, disposable copy of
/// everything it needs rather than reusing the running app's — there isn't
/// a running app instance to reuse, most of the time this fires.
///
/// Posts with no category — there is no UI to pick one from a reply, so it
/// waits to be categorised from the Transactions list, same as any other
/// transaction. This is the one place in the app that posts money without a
/// human looking at the account/category first; seeing that as *not* what
/// you want next is exactly why `Settings > Quick add from notification`
/// exists as an opt-in.
@pragma('vm:entry-point')
void _quickAddBackgroundResponse(NotificationResponse response) {
  unawaited(_handleQuickAddReply(response));
}

Future<void> _handleQuickAddReply(NotificationResponse response) async {
  final type = switch (response.actionId) {
    NotificationService._quickAddExpenseAction => TxType.expense,
    NotificationService._quickAddIncomeAction => TxType.income,
    _ => null,
  };
  if (type == null) return;

  WidgetsFlutterBinding.ensureInitialized();
  // This engine never ran main(): a plugin with a Dart side (path_provider,
  // which opening the database needs) isn't registered until this runs.
  DartPluginRegistrant.ensureInitialized();
  final plugin = FlutterLocalNotificationsPlugin();
  try {
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    await _postQuickAddReply(plugin, type, response.input);
  } catch (e) {
    debugPrint('quick add reply failed: $e');
  } finally {
    // Stops the reply field's spinner, whatever happened above. Before
    // this, it spun until the app was closed (reported on 1.6.4).
    try {
      // The summary the app last saved — null when it's switched off.
      await NotificationService._showQuickAddShortcut(
        plugin,
        await QuickAddSummary.load(),
      );
    } catch (e) {
      debugPrint('quick add shortcut re-post failed: $e');
    }
  }
}

/// Saves the reply and says how it went, in a notification of its own.
Future<void> _postQuickAddReply(
  FlutterLocalNotificationsPlugin plugin,
  TxType type,
  String? input,
) async {
  Future<void> result(String body) => plugin.show(
    id: NotificationService._quickAddResultId,
    title: tr('Quick add'),
    body: body,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        NotificationService._quickAddChannel.id,
        NotificationService._quickAddChannel.name,
        channelDescription: NotificationService._quickAddChannel.description,
        importance: Importance.low,
        priority: Priority.low,
        playSound: false,
        enableVibration: false,
      ),
    ),
  );

  final db = AppDatabase();
  // A background isolate starts in English; answer in the app's language.
  await _loadLanguage(db);

  // The phone's own keyboard: `12,50` is twelve and a half, not 1,250.
  final amount = Money.tryParseTyped(input ?? '');
  if (amount == null || !amount.isPositive) {
    await db.close();
    await result(tr("Couldn't read that as an amount — nothing was added."));
    return;
  }

  try {
    final accountId = await db.resolveQuickAddAccountId();
    if (accountId == null) {
      await result(tr('No account to post to — nothing was added.'));
      return;
    }
    // Added by hand, so it joins the mode (trip) that's ON, if any.
    final modeId = await db.activeModeId();
    final txId = await db.addTransaction(
      type: type,
      amount: amount,
      accountId: accountId,
      date: DateTime.now(),
      modeId: modeId,
    );
    await db.applyStartingTags(txId, modeId);
    final account = await db.watchAccount(accountId).first;
    await result(
      tr(
        '{0} of '
        '{1} added to {2}.',
        [
          type == TxType.expense ? tr('Money out') : tr('Money in'),
          MoneyFormat.symbol(amount),
          account?.name ?? tr('your account'),
        ],
      ),
    );
  } catch (e) {
    await result(tr("Couldn't save that — nothing was added."));
    debugPrint('quick add background insert failed: $e');
  } finally {
    await db.close();
  }
}

/// Loads the interface language the app is set to (GitHub #191), for code
/// running where the app itself isn't — a background isolate. English if
/// anything goes wrong; a notification is better in English than not at all.
Future<void> _loadLanguage(AppDatabase db) async {
  try {
    await LanguagePackStore.loadAll();
    final saved = (await db.getSettings()).languageCode;
    await L10n.load(L10n.resolve(saved));
  } catch (e) {
    debugPrint('Notification language not loaded: $e');
  }
}
