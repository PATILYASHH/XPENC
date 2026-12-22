import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n/l10n.dart';
import '../money.dart';

/// What the quick-add notification shows above its reply buttons (GitHub
/// #256): this budget period's spending, already worded and formatted in the
/// user's language and currency — see `quickAddSummaryProvider`.
///
/// Kept in a small file as well as in memory: a reply is handled on a
/// background isolate with no providers, and the notification it re-posts
/// (to stop the reply spinner) must still carry the summary. A quick-add
/// reply is uncategorised, so it never moves a budget line; the summary it
/// re-posts stays right until the app next opens and rebuilds it.
@immutable
class QuickAddSummary {
  const QuickAddSummary({
    required this.title,
    required this.body,
    this.detail,
    this.percent,
  });

  /// `₹12,400 of ₹20,000 spent`.
  final String title;

  /// `₹7,600 left · 9 days to go`.
  final String body;

  /// The top categories, shown when the notification is expanded.
  final String? detail;

  /// How full the bar is, 0-100; null for no bar (no budgets set).
  final int? percent;

  /// [body], then [detail] on a line of its own.
  String get expanded => detail == null ? body : '$body\n$detail';

  Map<String, Object?> toJson() => {
    'title': title,
    'body': body,
    'detail': detail,
    'percent': percent,
  };

  static QuickAddSummary? fromJson(Object? json) {
    if (json is! Map) return null;
    final title = json['title'];
    final body = json['body'];
    if (title is! String || body is! String) return null;
    final detail = json['detail'];
    final percent = json['percent'];
    return QuickAddSummary(
      title: title,
      body: body,
      detail: detail is String ? detail : null,
      percent: percent is int ? percent : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is QuickAddSummary &&
      other.title == title &&
      other.body == body &&
      other.detail == detail &&
      other.percent == percent;

  @override
  int get hashCode => Object.hash(title, body, detail, percent);

  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/quick_add_summary.json');
  }

  /// Saves [summary] for the background isolate; null removes it.
  static Future<void> store(QuickAddSummary? summary) async {
    try {
      final file = await _file();
      if (summary == null) {
        if (await file.exists()) await file.delete();
        return;
      }
      await file.writeAsString(jsonEncode(summary.toJson()));
    } catch (e) {
      debugPrint('quick add summary not saved: $e');
    }
  }

  /// What [store] last saved, or null.
  static Future<QuickAddSummary?> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      return fromJson(jsonDecode(await file.readAsString()));
    } catch (e) {
      debugPrint('quick add summary not read: $e');
      return null;
    }
  }
}

/// One budget line as [buildQuickAddSummary] needs it.
typedef SummaryBudgetLine = ({
  int? parentId,
  int categoryId,
  Money spent,
  Money limit,
});

/// The words on the quick-add notification (GitHub #256), from this budget
/// period's figures:
///
/// - with budgets: "₹12,400 of ₹20,000 spent", a bar, "₹7,600 left · 9 days
///   to go" — a child budget whose parent is budgeted too is left out of
///   the totals, as on the Budgets screen, so nothing counts twice;
/// - without: "₹12,400 spent" and "₹30,000 in", no bar.
///
/// [topCategories] (name, spent; largest first) fill the expanded line.
/// With [hideAmounts] on, no figure is shown — only how full the budget is.
QuickAddSummary buildQuickAddSummary({
  required List<SummaryBudgetLine> budgets,
  required Money periodSpent,
  required Money periodIncome,
  required List<(String, Money)> topCategories,
  required DateTime periodEnd,
  required DateTime now,
  required bool hideAmounts,
}) {
  final budgeted = {for (final b in budgets) b.categoryId};
  var limit = const Money.zero();
  var spent = const Money.zero();
  for (final b in budgets) {
    if (b.parentId != null && budgeted.contains(b.parentId)) continue;
    limit += b.limit;
    spent += b.spent;
  }

  final today = DateTime(now.year, now.month, now.day);
  final lastDay = DateTime(periodEnd.year, periodEnd.month, periodEnd.day);
  final daysLeft = lastDay.difference(today).inDays + 1;
  final daysText = daysLeft <= 1
      ? tr('Last day')
      : tr('{0} days to go', [daysLeft]);

  final detail = topCategories.isEmpty || hideAmounts
      ? null
      : topCategories
            .take(3)
            .map((c) => '${c.$1} ${MoneyFormat.symbol(c.$2)}')
            .join(' · ');

  if (limit.isPositive) {
    final fraction = spent.isPositive ? spent.paise / limit.paise : 0.0;
    final percent = (fraction * 100).round();
    final left = limit - spent;
    if (hideAmounts) {
      return QuickAddSummary(
        title: tr('{0}% of your budget spent', [percent]),
        body: daysText,
        percent: percent,
      );
    }
    return QuickAddSummary(
      title: tr('{0} of {1} spent', [
        MoneyFormat.symbol(spent),
        MoneyFormat.symbol(limit),
      ]),
      body:
          '${left.isNegative ? tr('{0} over', [MoneyFormat.symbol(-left)]) : tr('{0} left', [MoneyFormat.symbol(left)])}'
          ' · $daysText',
      detail: detail,
      percent: percent,
    );
  }

  if (hideAmounts) {
    return QuickAddSummary(title: tr('Quick add'), body: daysText);
  }
  return QuickAddSummary(
    title: tr('{0} spent', [MoneyFormat.symbol(periodSpent)]),
    body: '${tr('{0} in', [MoneyFormat.symbol(periodIncome)])} · $daysText',
    detail: detail,
  );
}
