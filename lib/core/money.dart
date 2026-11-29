import 'dart:ui' show FontFeature;

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import 'currency.dart';

/// Money is stored as an **integer number of paise**. Never use `double` for
/// money — floating point silently corrupts totals.
///
/// `Money(1250)` == ₹12.50
@immutable
class Money implements Comparable<Money> {
  const Money(this.paise);

  const Money.zero() : paise = 0;

  const Money.fromPaise(this.paise);

  /// Build from a rupee amount. Rounds to the nearest paisa.
  factory Money.fromRupees(num rupees) => Money((rupees * 100).round());

  /// Parse user input like `"1,250.50"`, `"₹1250"`, `"1250"`.
  /// Returns `null` when the text isn't a valid amount.
  static Money? tryParse(String input) {
    final cleaned = input.replaceAll(RegExp(r'[^0-9.\-]'), '');
    if (cleaned.isEmpty) return null;
    final rupees = double.tryParse(cleaned);
    if (rupees == null) return null;
    return Money.fromRupees(rupees);
  }

  /// Text typed on the phone's own keyboard (a notification reply), where
  /// either mark can be the decimal one: `12,50` is 12.50 in most of Europe
  /// and must not become 1250, which is what [tryParse] makes of it. Per
  /// value, the same rule the CSV importer's detection uses (GitHub #207):
  ///
  /// - both marks: the last one is the decimal (`1.234,56`, `1,25,000.50`);
  /// - one mark followed by one or two digits: the decimal (`12,5`,
  ///   `12,50`, `12.50`);
  /// - otherwise a comma groups thousands (`1,250`, `1,25,000`), and so do
  ///   repeated dots (`1.234.567`). A lone `1.234` stays 1.234, as
  ///   [tryParse] always read it.
  static Money? tryParseTyped(String input) {
    final s = input.replaceAll(RegExp(r'[^0-9.,\-]'), '');
    final lastDot = s.lastIndexOf('.');
    final lastComma = s.lastIndexOf(',');
    final String decimal;
    if (lastDot >= 0 && lastComma >= 0) {
      decimal = lastDot > lastComma ? '.' : ',';
    } else if (lastComma >= 0) {
      decimal = ','.allMatches(s).length == 1 && _endsInCents.hasMatch(s)
          ? ','
          : '.';
    } else {
      decimal = '.'.allMatches(s).length > 1 ? ',' : '.';
    }
    final grouping = decimal == '.' ? ',' : '.';
    return tryParse(s.replaceAll(grouping, '').replaceAll(',', '.'));
  }

  static final _endsInCents = RegExp(r'[.,]\d{1,2}$');

  final int paise;

  double get rupees => paise / 100;

  bool get isZero => paise == 0;
  bool get isNegative => paise < 0;
  bool get isPositive => paise > 0;

  Money get abs => Money(paise.abs());

  Money operator +(Money other) => Money(paise + other.paise);
  Money operator -(Money other) => Money(paise - other.paise);
  Money operator -() => Money(-paise);
  Money operator *(int factor) => Money(paise * factor);

  bool operator <(Money other) => paise < other.paise;
  bool operator <=(Money other) => paise <= other.paise;
  bool operator >(Money other) => paise > other.paise;
  bool operator >=(Money other) => paise >= other.paise;

  @override
  int compareTo(Money other) => paise.compareTo(other.paise);

  @override
  bool operator ==(Object other) => other is Money && other.paise == paise;

  @override
  int get hashCode => paise.hashCode;

  @override
  String toString() => 'Money($paise paise)';
}

/// Single source of truth for rendering money. Do not format amounts anywhere
/// else — locale, symbol and decimal rules live here.
///
/// The active [currency] and whether to show its [showSymbol] are global and
/// change rarely (only from Settings). Call [configure] when they do; widgets
/// re-read the new formats on their next build. Defaults to [kDefaultCurrency]
/// with the symbol shown, so amounts render correctly before any configuration.
class MoneyFormat {
  const MoneyFormat._();

  static Currency _currency = kDefaultCurrency;
  static bool _showSymbol = true;

  static Currency get currency => _currency;
  static bool get showSymbol => _showSymbol;

  static NumberFormat _withSymbol = _buildWithSymbol(_currency);
  static NumberFormat _bare = _buildBare(_currency);
  static NumberFormat _compact = _buildCompact(_currency, _showSymbol);

  /// Point every formatter at [currency], honouring [showSymbol]. Cheap enough
  /// to call on each app build — it only rebuilds three `NumberFormat`s.
  static void configure({required Currency currency, required bool showSymbol}) {
    _currency = currency;
    _showSymbol = showSymbol;
    _withSymbol = _buildWithSymbol(currency);
    _bare = _buildBare(currency);
    _compact = _buildCompact(currency, showSymbol);
  }

  // Digit grouping follows the currency's home convention: the rupee groups in
  // lakhs (12,34,567), everyone else in thousands (1,234,567).
  static String _localeFor(Currency c) => c.code == 'INR' ? 'en_IN' : 'en_US';

  /// [Currency.shownSymbol] as an amount's prefix: a code standing in for a
  /// symbol keeps a (non-breaking) space before the digits — "JOD 99.991".
  static String _prefixOf(Currency c) =>
      c.showsCodeForSymbol ? '${c.code} ' : c.shownSymbol;

  static NumberFormat _buildWithSymbol(Currency c) => NumberFormat.currency(
        locale: _localeFor(c),
        symbol: _prefixOf(c),
        decimalDigits: c.decimalDigits,
      );

  static NumberFormat _buildBare(Currency c) =>
      NumberFormat.decimalPatternDigits(
        locale: _localeFor(c),
        decimalDigits: c.decimalDigits,
      );

  static NumberFormat _buildCompact(Currency c, bool showSymbol) =>
      NumberFormat.compactCurrency(
        locale: _localeFor(c),
        symbol: showSymbol ? _prefixOf(c) : '',
      );

  /// `₹12,50,000.00` — or the bare number when the symbol is hidden.
  static String symbol(Money m) =>
      _showSymbol ? _withSymbol.format(m.rupees) : _bare.format(m.rupees);

  /// Formats [m] against an explicit [currency], ignoring whatever
  /// [MoneyFormat] is globally configured to. For rendering one specific
  /// account's or transaction's own (possibly foreign) amount — every
  /// aggregate total (Dashboard, Net Worth, Reports, Budgets) stays on
  /// [symbol] as before, since those are always parent-currency figures.
  /// Not cached like [_withSymbol] — this path is only ever used per-row,
  /// not hot enough to need it.
  static String symbolIn(Money m, Currency currency) {
    if (!_showSymbol) return _buildBare(currency).format(m.rupees);
    return _buildWithSymbol(currency).format(m.rupees);
  }

  /// [bare], but against an explicit [currency] instead of the globally
  /// configured one — for a PDF statement's account-specific figures, where
  /// [symbolIn]'s glyph can't be trusted to render (see `statement_pdf.dart`)
  /// but the decimal-place/grouping rule still needs to match that account's
  /// own currency, not the parent's.
  static String bareIn(Money m, Currency currency) =>
      _buildBare(currency).format(m.rupees);

  /// `12,50,000.00` — never carries a symbol, whatever the setting.
  static String bare(Money m) => _bare.format(m.rupees);

  /// `₹12.5L` — for tight spaces like chart labels.
  static String compact(Money m) => _compact.format(m.rupees).trim();

  /// `12.5K` — [compact] with no symbol ever, for a figure too small to
  /// carry one (a Calendar day cell, GitHub #218).
  static String compactBare(Money m) =>
      NumberFormat.compact(locale: _localeFor(_currency)).format(m.rupees);

  /// `+₹500.00` / `-₹500.00` — for signed ledger rows.
  static String signed(Money m) {
    final sign = m.isNegative ? '-' : '+';
    return '$sign${symbol(m.abs)}';
  }

  /// `₹ ` — for an amount [TextField]'s `prefixText`. Empty when the symbol
  /// is hidden, so the field never shows a stale currency the user turned off.
  static String get inputPrefix =>
      _showSymbol ? '${_currency.shownSymbol} ' : '';

  /// Formats [amount] using [currency]'s own symbol/decimal digits, without
  /// touching the app-wide [configure]d currency — for displaying a foreign-
  /// currency annotation (GitHub #85) alongside the home-currency amount.
  static String forCurrency(Money amount, Currency currency) =>
      _buildWithSymbol(currency).format(amount.rupees);
}

/// Amounts must render with tabular figures so columns of numbers line up.
const kTabularFigures = <FontFeature>[FontFeature.tabularFigures()];
