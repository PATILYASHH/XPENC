const _months = [
  'jan', 'feb', 'mar', 'apr', 'may', 'jun', //
  'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
];

final _pattern = RegExp(
  r'(?<![\d/.-])(\d{1,2})[-/ ]?'
  r'(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[-/, ]*'
  r'(\d{4}|\d{2})(?!\d)'
  r'|(?<![\d/.-])(\d{1,2})([-/.])(\d{1,2})\5(\d{4}|\d{2})(?![\d/-])'
  r'|(?<![\d/.-])(\d{4})[-/](\d{2})[-/](\d{2})(?!\d)'
  // "Dec 15, 2026", as US apps and bills write it.
  r'|\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.? '
  r'(\d{1,2})(?:st|nd|rd|th)?,? (\d{4})(?!\d)',
  caseSensitive: false,
);

/// The day a bank message says it happened — "on 09-07-26", "12Dec26" — or
/// null. A shared message arrives without its own date, only its text
/// (GitHub #259).
///
/// Offered, never applied: numbers are read day first, as banks outside the
/// US write them, so the person sees the day before choosing it. Only a real
/// day in the year up to [receivedAt] counts — not a card's expiry or a due
/// date.
DateTime? dateInMessage(String text, DateTime receivedAt) {
  final latest = DateTime(receivedAt.year, receivedAt.month, receivedAt.day);
  final earliest = DateTime(latest.year - 1, latest.month, latest.day);
  for (final m in _pattern.allMatches(text)) {
    var (String y, int month, String d) = m[1] != null
        ? (m[3]!, _months.indexOf(m[2]!.toLowerCase()) + 1, m[1]!)
        : m[4] != null
        ? (m[7]!, int.parse(m[6]!), m[4]!)
        : m[8] != null
        ? (m[8]!, int.parse(m[9]!), m[10]!)
        : (m[13]!, _months.indexOf(m[11]!.toLowerCase()) + 1, m[12]!);
    // 12/25/2026 can only be month first.
    if (month > 12 && int.parse(d) <= 12) (month, d) = (int.parse(d), '$month');
    final year = y.length == 2 ? 2000 + int.parse(y) : int.parse(y);
    final day = int.parse(d);
    final date = DateTime(year, month, day);
    // DateTime rolls 31 Feb over into March; that wasn't a date.
    if (date.month != month || date.day != day) continue;
    if (date.isAfter(latest) || date.isBefore(earliest)) continue;
    return date;
  }
  return null;
}
