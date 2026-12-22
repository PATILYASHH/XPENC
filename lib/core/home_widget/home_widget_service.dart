import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';

import '../l10n/l10n.dart';
import '../money.dart';
import '../platform/platform_features.dart';
import '../routing/app_router.dart';
import 'widget_charts.dart';

/// One budget on a widget: its category's name, colour and icon, and what's
/// spent of what limit — see [HomeWidgetService.updateBudgetSummary] and
/// [HomeWidgetService.updateBudgetCharts].
typedef WidgetBudgetLine = ({
  String name,
  Color color,
  IconData icon,
  Money spent,
  Money limit,
});

/// One goal or loan on its widget: [done] of [total] — saved of the target,
/// or paid off of the loan.
typedef WidgetProgressLine = ({
  String name,
  Color color,
  Money done,
  Money total,
});

double _fractionOf(Money part, Money whole) =>
    whole.isZero || !part.isPositive ? 0.0 : part.paise / whole.paise;

/// Bridges the app to the Android home-screen widgets — see
/// `android/app/src/main/kotlin/com/yash/xpenc/` for the native side that
/// renders whatever this saves. Eight widgets share this one service:
/// Balance (net worth + shortcuts), Budgets (top budgets by usage), Quick
/// Add (the shortcuts, enlarged, plus Type it and Voice), This Month
/// (income vs expense for the current calendar month), and, from GitHub
/// #256, Budget ring (every budget as one arc of a ring), Budget rings (the
/// top three as rings inside each other), Goals and Loans.
///
/// There is no background refresh: like message capture, this app has no
/// background service, so a widget only updates while the app itself is
/// open (on start, and live thereafter — see `app.dart`).
///
/// Every call is a no-op where there are no widgets to drive — see
/// [PlatformFeatures.homeWidgets].
class HomeWidgetService {
  const HomeWidgetService();

  static const _balanceAndroidName = 'BalanceWidgetProvider';
  static const _budgetAndroidName = 'BudgetWidgetProvider';
  static const _quickAddAndroidName = 'QuickAddWidgetProvider';
  static const _monthSummaryAndroidName = 'MonthSummaryWidgetProvider';
  static const _budgetRingAndroidName = 'BudgetRingWidgetProvider';
  static const _budgetRingsAndroidName = 'BudgetRingsWidgetProvider';
  static const _goalsAndroidName = 'GoalsWidgetProvider';
  static const _loansAndroidName = 'LoansWidgetProvider';

  /// How many arcs the Budget ring has room for.
  static const maxRingSlices = 6;

  /// How many rows the Goals and Loans widgets have — see their layouts.
  static const maxProgressLines = 3;

  /// How many lines the Budgets widget's static layout has rows for — see
  /// `budget_widget.xml`.
  static const maxBudgetLines = 3;

  Future<void> updateBalance(Money netWorth) async {
    if (!PlatformFeatures.homeWidgets) return;
    try {
      await HomeWidget.saveWidgetData<String>(
        'net_worth',
        MoneyFormat.symbol(netWorth),
      );
      await HomeWidget.updateWidget(androidName: _balanceAndroidName);
    } catch (e) {
      // A widget that fails to refresh must never take the app down with it.
      debugPrint('HomeWidgetService.updateBalance failed: $e');
    }
  }

  /// [lines] should already be capped to [maxBudgetLines] and ordered
  /// most-pressing first — this saves exactly what it's given, formatted,
  /// as JSON the native side reads with no formatting logic of its own
  /// (RemoteViews has no access to the app's currency/locale config).
  Future<void> updateBudgetSummary(List<WidgetBudgetLine> lines) async {
    if (!PlatformFeatures.homeWidgets) return;
    try {
      final json = jsonEncode([
        for (final line in lines)
          {
            'name': line.name,
            'value':
                '${MoneyFormat.symbol(line.spent)} / '
                '${MoneyFormat.symbol(line.limit)}',
            'percent': (_fractionOf(line.spent, line.limit) * 100).round(),
            'color': line.color.toARGB32(),
          },
      ]);
      await HomeWidget.saveWidgetData<String>('budget_summary', json);
      await HomeWidget.updateWidget(androidName: _budgetAndroidName);
    } catch (e) {
      debugPrint('HomeWidgetService.updateBudgetSummary failed: $e');
    }
  }

  Future<void> updateMonthSummary(Money income, Money expense) async {
    if (!PlatformFeatures.homeWidgets) return;
    try {
      await HomeWidget.saveWidgetData<String>(
        'month_income',
        MoneyFormat.symbol(income),
      );
      await HomeWidget.saveWidgetData<String>(
        'month_expense',
        MoneyFormat.symbol(expense),
      );
      await HomeWidget.updateWidget(androidName: _monthSummaryAndroidName);
    } catch (e) {
      debugPrint('HomeWidgetService.updateMonthSummary failed: $e');
    }
  }

  /// The two ring widgets (GitHub #256). [ring] is every budget that isn't
  /// inside another budgeted one, for the Budget ring; [rings] the most
  /// pressing three, for the Budget rings. The rings are drawn here as
  /// pictures — see [WidgetCharts] — and every figure is sent as text.
  Future<void> updateBudgetCharts({
    required List<WidgetBudgetLine> ring,
    required List<WidgetBudgetLine> rings,
  }) {
    // One at a time: a newer ledger mustn't be overwritten by an older
    // picture finishing late.
    return _charts = _charts.then((_) async {
      if (!PlatformFeatures.homeWidgets) return;
      try {
        RingSlice slice(WidgetBudgetLine l) => (
          color: l.color,
          icon: l.icon,
          fraction: _fractionOf(l.spent, l.limit),
        );

        final ringLines = ring.take(maxRingSlices).toList();
        var spent = const Money.zero();
        var limit = const Money.zero();
        for (final l in ringLines) {
          spent += l.spent;
          limit += l.limit;
        }
        final ringPath = await WidgetCharts.save(
          'budget_ring.png',
          await WidgetCharts.png(
            (c, box) => WidgetCharts.paintBudgetRing(c, box, [
              for (final l in ringLines) slice(l),
            ]),
          ),
        );
        await HomeWidget.saveWidgetData<String>('budget_ring_image', ringPath);
        await HomeWidget.saveWidgetData<String>(
          'budget_ring_spent',
          ringLines.isEmpty ? null : MoneyFormat.symbol(spent),
        );
        await HomeWidget.saveWidgetData<String>(
          'budget_ring_limit',
          ringLines.isEmpty ? null : tr('of {0}', [MoneyFormat.symbol(limit)]),
        );
        await HomeWidget.saveWidgetData<bool>(
          'budget_ring_over',
          spent > limit,
        );

        final ringsLines = rings.take(3).toList();
        final ringsPath = await WidgetCharts.save(
          'budget_rings.png',
          await WidgetCharts.png(
            (c, box) => WidgetCharts.paintRings(c, box, [
              for (final l in ringsLines) slice(l),
            ]),
          ),
        );
        await HomeWidget.saveWidgetData<String>(
          'budget_rings_image',
          ringsPath,
        );
        await HomeWidget.saveWidgetData<String>(
          'budget_rings_lines',
          jsonEncode([
            for (final l in ringsLines)
              {
                'name': l.name,
                'value':
                    '${(_fractionOf(l.spent, l.limit) * 100).round()}% · '
                    '${MoneyFormat.symbol(l.spent)}',
                'percent': (_fractionOf(l.spent, l.limit) * 100).round(),
                'color': l.color.toARGB32(),
              },
          ]),
        );

        await HomeWidget.updateWidget(androidName: _budgetRingAndroidName);
        await HomeWidget.updateWidget(androidName: _budgetRingsAndroidName);
      } catch (e) {
        debugPrint('HomeWidgetService.updateBudgetCharts failed: $e');
      }
    });
  }

  static Future<void> _charts = Future.value();

  /// The Goals widget: saved of each goal's target, most funded first.
  Future<void> updateGoals(List<WidgetProgressLine> lines) => _updateProgress(
    key: 'goals_lines',
    androidName: _goalsAndroidName,
    lines: lines,
    value: (l) => tr('{0} of {1}', [
      MoneyFormat.symbol(l.done),
      MoneyFormat.symbol(l.total),
    ]),
  );

  /// The Loans widget: what's left on each loan, the bar showing how much
  /// is paid off.
  Future<void> updateLoans(List<WidgetProgressLine> lines) => _updateProgress(
    key: 'loans_lines',
    androidName: _loansAndroidName,
    lines: lines,
    value: (l) => tr('{0} left', [MoneyFormat.symbol(l.total - l.done)]),
  );

  Future<void> _updateProgress({
    required String key,
    required String androidName,
    required List<WidgetProgressLine> lines,
    required String Function(WidgetProgressLine) value,
  }) async {
    if (!PlatformFeatures.homeWidgets) return;
    try {
      await HomeWidget.saveWidgetData<String>(
        key,
        jsonEncode([
          for (final l in lines.take(maxProgressLines))
            {
              'name': l.name,
              'value': value(l),
              'percent': (_fractionOf(l.done, l.total) * 100).round(),
              'color': l.color.toARGB32(),
            },
        ]),
      );
      await HomeWidget.updateWidget(androidName: androidName);
    } catch (e) {
      debugPrint('HomeWidgetService.$key failed: $e');
    }
  }

  /// Prompts the launcher to offer pinning [widget] directly to the home
  /// screen, from inside the app — Settings > Widgets' "Add to home
  /// screen" buttons. Android 8+ and launcher-dependent; callers should
  /// check [canRequestPin] first and hide the button otherwise.
  Future<void> requestPin(HomeScreenWidget widget) async {
    if (!PlatformFeatures.homeWidgets) return;
    try {
      await HomeWidget.requestPinWidget(androidName: _androidNameOf(widget));
    } catch (e) {
      debugPrint('HomeWidgetService.requestPin failed: $e');
    }
  }

  Future<bool> canRequestPin() async {
    if (!PlatformFeatures.homeWidgets) return false;
    try {
      return await HomeWidget.isRequestPinWidgetSupported() ?? false;
    } catch (_) {
      return false;
    }
  }

  static String _androidNameOf(HomeScreenWidget widget) => switch (widget) {
    HomeScreenWidget.balance => _balanceAndroidName,
    HomeScreenWidget.budgets => _budgetAndroidName,
    HomeScreenWidget.quickAdd => _quickAddAndroidName,
    HomeScreenWidget.monthSummary => _monthSummaryAndroidName,
    HomeScreenWidget.budgetRing => _budgetRingAndroidName,
    HomeScreenWidget.budgetRings => _budgetRingsAndroidName,
    HomeScreenWidget.goals => _goalsAndroidName,
    HomeScreenWidget.loans => _loansAndroidName,
  };

  /// Call once at startup. Covers both a cold start launched *from* a
  /// widget and a tap on one while the app is already running.
  void init() {
    if (!PlatformFeatures.homeWidgets) return;
    HomeWidget.widgetClicked.listen(_handleUri);
    HomeWidget.initiallyLaunchedFromHomeWidget()
        .then(_handleUri)
        .catchError((_) {});
  }

  void _handleUri(Uri? uri) {
    if (uri == null) return;
    // The Quick Add widget's Type it / Voice (GitHub #256): one line typed,
    // or said — `listen=1` starts the mic.
    if (uri.host == 'type') {
      appRouter.go(
        uri.queryParameters['listen'] == '1' ? '/type?listen=1' : '/type',
      );
      return;
    }
    if (uri.host != 'add') return;
    // Only `expense`/`income` are ever sent by a widget — anything else
    // falls back to the screen's own default rather than a broken deep link.
    final type = uri.queryParameters['type'];
    appRouter.go(type == null ? '/add' : '/add?type=$type');
  }
}

/// The preset home-screen widgets — see the doc on [HomeWidgetService].
enum HomeScreenWidget {
  balance,
  budgets,
  quickAdd,
  monthSummary,
  budgetRing,
  budgetRings,
  goals,
  loans,
}
