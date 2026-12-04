import '../../core/l10n/l10n.dart';
import '../../data/tables.dart';

/// The most steps apart a rule's occurrences can be (GitHub #228).
const kMaxRepeatEvery = 99;

/// "Every 3 months", "Every 28 days": a rule that repeats every [every]
/// [f] steps (GitHub #228). Null for every single step, which keeps its own
/// wording ("Monthly on the 5th").
String? everyNLabel(RecurringFrequency f, int every) {
  if (every <= 1) return null;
  return switch (f) {
    RecurringFrequency.daily => tr('Every {0} days', [every]),
    RecurringFrequency.weekly => tr('Every {0} weeks', [every]),
    RecurringFrequency.biweekly => tr('Every {0} weeks', [every * 2]),
    RecurringFrequency.monthly => tr('Every {0} months', [every]),
    RecurringFrequency.yearly => tr('Every {0} years', [every]),
  };
}

/// How often a rule repeats, in a word or two: Daily, Every 2 weeks,
/// Every 3 months.
String repeatLabel(RecurringFrequency f, int every) =>
    everyNLabel(f, every) ??
    switch (f) {
      RecurringFrequency.daily => tr('Daily'),
      RecurringFrequency.weekly => tr('Weekly'),
      RecurringFrequency.biweekly => tr('Every 2 weeks'),
      RecurringFrequency.monthly => tr('Monthly'),
      RecurringFrequency.yearly => tr('Yearly'),
    };

/// The unit the sheet's "Repeat every [N] …" field counts in.
String repeatUnit(RecurringFrequency f, int every) => switch (f) {
  RecurringFrequency.daily => every == 1 ? tr('day') : tr('days'),
  RecurringFrequency.weekly ||
  RecurringFrequency.biweekly => every == 1 ? tr('week') : tr('weeks'),
  RecurringFrequency.monthly => every == 1 ? tr('month') : tr('months'),
  RecurringFrequency.yearly => every == 1 ? tr('year') : tr('years'),
};
