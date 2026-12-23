/// Pure keypad-buffer rules for the amount field — no `Money`, no widget
/// tree, so this is testable without pumping a screen.
///
/// Extracted from `_AddTransactionScreenState._onKey`/`_onBackspace` after
/// GitHub #45: editing an existing transaction prefills the buffer with its
/// full amount (e.g. "15.44"), which already has two decimal digits. Every
/// digit tap always appends at the *end* of the buffer, so once two decimal
/// digits are already there, an appended digit is always a third one — the
/// guard below correctly rejects that, but that made a prefilled value look
/// permanently stuck, since there was no way to distinguish "still composing
/// a fresh number" from "showing a complete one, about to be replaced".
/// `freshEntry` is that distinction: the caller clears the buffer on the
/// first tap after loading a prefilled value, same as a calculator starting
/// a new number after a result.
///
/// Calculator keys (GitHub #257): the buffer can also hold a sum —
/// `120+45×2` — written with the four [operators]. Each number in it follows
/// the same rules a lone amount does (two decimals, 12 digits, no leading
/// zero). [evaluate] works it out, × and ÷ before + and −.
class AmountBuffer {
  const AmountBuffer._();

  static const _maxSignificantDigits = 12;

  /// The operator keys, as they're shown and stored in the buffer.
  static const plus = '+';
  static const minus = '−';
  static const times = '×';
  static const divide = '÷';
  static const operators = {plus, minus, times, divide};

  /// Whether [buffer] is a sum rather than a single number.
  static bool hasOperator(String buffer) =>
      buffer.split('').any(operators.contains);

  /// The number being typed: everything after the last operator.
  static String _lastNumber(String b) {
    for (var i = b.length - 1; i >= 0; i--) {
      if (operators.contains(b[i])) return b.substring(i + 1);
    }
    return b;
  }

  /// Applies one keypad tap — a digit, `.`, `00` or an operator — to
  /// [buffer].
  static String applyKey(String buffer, String key, {bool freshEntry = false}) {
    if (key == '00') {
      final once = applyKey(buffer, '0', freshEntry: freshEntry);
      return applyKey(once, '0');
    }
    if (operators.contains(key)) {
      // An operator carries on from the number shown — even a prefilled
      // one: 450 on an edit, then "+ 30", is 480.
      var b = buffer;
      if (b.isEmpty) return b; // nothing to add to yet
      if (b.endsWith('.')) b = b.substring(0, b.length - 1);
      // A second operator in a row replaces the first.
      if (operators.contains(b[b.length - 1])) b = b.substring(0, b.length - 1);
      if (b.isEmpty) return b;
      return '$b$key';
    }
    final b = freshEntry ? '' : buffer;
    final head = b.substring(0, b.length - _lastNumber(b).length);
    final number = _lastNumber(b);
    if (key == '.') {
      if (number.contains('.')) return b;
      return number.isEmpty ? '${head}0.' : '$b.';
    }
    final dot = number.indexOf('.');
    if (dot != -1 && number.length - dot - 1 >= 2) return b; // 2 decimals
    if (number == '0') return '$head$key'; // replace a lone leading zero
    if (number.replaceAll('.', '').length >= _maxSignificantDigits) return b;
    return '$b$key';
  }

  /// Removes the last character of [buffer], or leaves it alone if empty.
  static String applyBackspace(String buffer) =>
      buffer.isEmpty ? buffer : buffer.substring(0, buffer.length - 1);

  /// What [buffer] comes to, in rupees (or the currency's main unit),
  /// rounded to two decimals. A trailing operator or `.` is ignored while
  /// the sum is still being typed: `120+` is 120. Null for an empty buffer,
  /// a division by zero, or a sum that comes to less than zero — no amount
  /// is negative; money in or out is the entry's type, not its sign.
  static double? evaluate(String buffer) {
    var b = buffer;
    while (b.isNotEmpty &&
        (operators.contains(b[b.length - 1]) || b.endsWith('.'))) {
      b = b.substring(0, b.length - 1);
    }
    if (b.isEmpty) return null;

    final numbers = <double>[];
    final ops = <String>[];
    var current = '';
    for (final ch in b.split('')) {
      if (operators.contains(ch)) {
        numbers.add(double.tryParse(current) ?? 0);
        ops.add(ch);
        current = '';
      } else {
        current += ch;
      }
    }
    numbers.add(double.tryParse(current) ?? 0);

    // × and ÷ first, folding each run into one term.
    final terms = <double>[numbers.first];
    final termOps = <String>[];
    for (var i = 0; i < ops.length; i++) {
      final next = numbers[i + 1];
      switch (ops[i]) {
        case times:
          terms.last = terms.last * next;
        case divide:
          if (next == 0) return null;
          terms.last = terms.last / next;
        default:
          terms.add(next);
          termOps.add(ops[i]);
      }
    }
    var total = terms.first;
    for (var i = 0; i < termOps.length; i++) {
      total = termOps[i] == plus ? total + terms[i + 1] : total - terms[i + 1];
    }
    if (!total.isFinite || total < 0) return null;
    return (total * 100).round() / 100;
  }

  /// [evaluate] as buffer text — `"165"`, `"165.5"`, `"165.55"` — the
  /// plain number every caller reading the field already understands.
  /// Empty when there's nothing to show. A buffer with no operator comes
  /// back exactly as it is, trailing dot and all.
  static String resolve(String buffer) {
    if (!hasOperator(buffer)) return buffer;
    final value = evaluate(buffer);
    if (value == null) return '';
    final paise = (value * 100).round();
    final whole = paise ~/ 100;
    final fraction = paise % 100;
    if (fraction == 0) return '$whole';
    if (fraction % 10 == 0) return '$whole.${fraction ~/ 10}';
    return '$whole.${fraction.toString().padLeft(2, '0')}';
  }

  /// [buffer] for showing, with a space around each operator:
  /// `120 + 45 × 2`.
  static String spaced(String buffer) {
    final out = StringBuffer();
    for (final ch in buffer.split('')) {
      out.write(operators.contains(ch) ? ' $ch ' : ch);
    }
    return out.toString();
  }
}
