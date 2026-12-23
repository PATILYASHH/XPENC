import '../../../core/money.dart';
import '../../../data/tables.dart';
import 'bank_message.dart';

/// Currency marks as they stand before a number. The letters need a word
/// boundary, or "yours 500" would be rupees.
const _currency =
    r'[₹€£¥₱₩₫₦₺₽฿₴₪₵৳]|(?:\b(?:R|US|A|C|S|HK|NZ|NT|MX))?\$|'
    // ₱ comes out as a plain P.
    r'\bP(?=\d)|'
    r'\b(?:rs\.?|inr|usd|eur|gbp|aud|cad|sgd|aed|sar|php|idr|rp\.?|myr|rm|'
    r'kshs?\.?|kes|ngn|zar|brl|mxn|thb|vnd|bdt|tk\.?|pkr|lkr|npr|chf|sek|nok|'
    r'dkk|pln|try|jpy|cny|hkd|nzd|egp|ghs|ugx|tzs)';
const _currencyAfter =
    r'[€£₹¥₫₺₽₴₪]|(?:inr|usd|eur|gbp|aud|cad|sgd|aed|sar|php|idr|myr|kes|ngn|'
    r'zar|brl|mxn|thb|vnd|bdt|pkr|lkr|npr|chf|sek|nok|dkk|pln|z[lł]|kr|try|jpy|'
    r'cny|hkd|nzd|egp|ghs)\b';
const _number = r'[0-9](?:[0-9.,]*[0-9])?';

/// Parses OCR'd text from a shared payment-app screenshot (PhonePe/GPay/
/// Paytm "payment successful"/"payment received" screens) on-device.
///
/// Unlike [MessageParser] — which parses one prose sentence — the input here
/// is scattered UI labels, one per line, in roughly screen order:
/// ```
/// Payment successful
/// ₹500
/// To John Doe
/// 15 Aug 2026, 10:30 am
/// UPI transaction ID
/// 123456789012
/// ```
/// so the heuristics here are line-based rather than sentence-based. Output
/// is the exact same [ParseResult] shape [MessageParser] produces, so a
/// screenshot-derived card flows through `AppDatabase.ingestMessage`, the
/// dedupe pass and the Review Inbox completely unchanged — only the
/// extraction step is new. See GitHub #25.
///
/// A bill or till receipt has no "paid" or "sent" on it, only a list of prices
/// and a total, so those go to [_BillReader] instead.
///
/// Deliberately conservative, same philosophy as [MessageParser]: OCR
/// misreads an amount far more easily than a clean SMS string does, so a
/// screenshot-derived card is never allowed to auto-post regardless of
/// confidence — see the guard in `CaptureService._tryAutoApprove`.
class ScreenshotParser {
  const ScreenshotParser();

  /// `₹1,000`, `Rs.500`, `$45.00`, `KSh 500`, `R$ 20,00`, or the currency
  /// after the number: `18,40 €`, `45.00 USD`.
  static final _amount = RegExp(
    '(?:$_currency)\\s*($_number)|($_number)\\s*(?:$_currencyAfter)',
    caseSensitive: false,
  );

  /// A real PhonePe screenshot (GitHub #25) showed ML Kit dropping the ₹
  /// glyph entirely — some apps render it as part of a styled icon/font
  /// rather than a recognisable text character, so ML Kit reads only the
  /// bare number. A short number alone on its own line, with no letters and
  /// not part of a longer digit run (a UPI ref/UTR is 10+ digits, always
  /// much longer), is the best signal left once the currency-prefixed
  /// search above has failed everywhere.
  static final _bareAmount = RegExp(r'^((?!0\d)[0-9][0-9,]*(?:\.[0-9]{1,2})?)$');
  static const _maxBareAmountDigits = 7; // up to ~99,99,999 — generous for
  // a personal expense/income entry, tight enough to reject a bare
  // reference number if one is ever shown with no label at all.

  /// A real Paytm screenshot showed ML Kit reading ₹ as a bare "T" glued
  /// directly onto the digits with no space: "T20.00". One non-digit
  /// character immediately followed by a money-shaped number, alone on its
  /// own line — the same "glyph got mangled" failure as [_bareAmount], just
  /// with a leftover character instead of nothing.
  static final _glyphPrefixedAmount = RegExp(
    r'^[^\d\s]([0-9][0-9,]*(?:\.[0-9]{1,2})?)$',
  );

  static final _labelledAmount = RegExp(
    '^(?:total\\s+)?(?:amount|valor|importe|montant|betrag|jumlah)\\b'
    '[^\\d\\n]*($_number)[^A-Za-z0-9]*\$',
    caseSensitive: false,
  );

  /// A line mentioning any of these is never the transaction amount, even if
  /// it also carries a currency figure.
  static final _amountNoise = RegExp(
    r'\b(cashback|rewards?|balance|avl\.?\s*bal|fees?|charges?|limit|'
    r'transaction cost|discount|you saved|exchange rate|saldo|taxa|tarifa)\b|'
    r'\b1\s*[a-z]{3}\s*=',
    caseSensitive: false,
  );

  /// The payment didn't go through: booking it would invent spending. Only as
  /// the screen's own status — "if the payment failed, …" is small print.
  static final _failed = RegExp(
    r'^\W*(?:(?:your|upi)\s+)?(?:payment|transaction|transfer|money transfer)\s+'
    r'(?:has\s+|was\s+|is\s+)?'
    r'(?:failed|declined|unsuccessful|cancel+ed|not completed)\b|'
    r'^\W*(?:failed|declined|payment not sent)\W*$',
    caseSensitive: false,
    multiLine: true,
  );

  static final _expenseWords = RegExp(
    r'\b(paid to|you paid|payment (?:was )?sent|money sent|sent to|debited|'
    r'payment successful|transaction successful|payment to|transfer(?:red)? to|'
    r'transfer successful|express send|send money|purchase|paid|sent|'
    // Spanish, Portuguese, French, German, Indonesian — with and without the
    // accents, which the English model often drops.
    r'enviaste|enviado|pagaste|pagado|pago realizado|transferencia realizada|'
    r'pagamento|pix enviado|transfer[eê]ncia enviada|'
    r'pay[eé]|envoy[eé]|paiement|bezahlt|gesendet|[uü]berweisung|'
    r'(?:pembayaran|transfer) berhasil)\b|'
    // A card payment's own page (Apple Pay, Google Wallet).
    r'\bstatus\s*:?\s*approved\b',
    caseSensitive: false,
  );

  static final _incomeWords = RegExp(
    r'\b(payment received|money received|you received|you got|received from|'
    r'payment from|sent you|paid you|credited|added to|refunded|received|'
    r'recibiste|recibido|recebeu|recebid[oa]|erhalten|diterima)\b',
    caseSensitive: false,
  );

  /// `-$45.00` or `+ ₱1,500.00` alone on its line: a wallet's own way of
  /// saying which way the money went.
  static final _signed = RegExp(
    '^(?:amount\\s+)?([+\\-\u2212\u2013])\\s*(?:$_currency)?\\s*$_number(?:\\s*(?:$_currencyAfter))?\$',
    caseSensitive: false,
    multiLine: true,
  );

  /// GPay/PhonePe's "transaction details" screen sometimes carries no verb
  /// at all — just `From <sender>` or `To <recipient>` as its own line, full
  /// stop (real screenshots showed both, with no "sent"/"received"/"paid"
  /// anywhere else in the OCR text). Anchored to actual line starts
  /// (multiline `^`) so this can never fire mid-sentence ("Unable to
  /// process...").
  static final _fromToLine = RegExp(
    r'^(from|to)\b',
    caseSensitive: false,
    multiLine: true,
  );

  /// A payee *label* line — either `Paid to X` on one line, or the label
  /// alone with the name on a line shortly after it. Which labels count
  /// follows the money: on a payment out, "From" is the user themself.
  static final _toLabel = RegExp(
    r'^(?:(?:paid|sent|payment|transfer(?:red)?|sending|send money)\s+to|to|'
    r'you\s+paid(?!\s*[\d₹€£¥₱$])|'
    r'recipient(?:\s+name)?|payee|merchant|beneficiary|para|destinat[aá]rio)'
    r'\b[:\s]*(.*)$',
    caseSensitive: false,
  );
  static final _fromLabel = RegExp(
    r'^(?:(?:received|payment|transfer|money)\s+from|from|sender|de)\b[:\s]*(.*)$',
    caseSensitive: false,
  );

  /// "You sent $45.00 to Maria Lopez", "Ksh500.00 sent to JOHN DOE 0712…",
  /// "You received £20 from Tom".
  static final _toInSentence = RegExp(
    '\\b(?:sent|paid|transferred)\\s+(?:(?:$_currency)?\\s*$_number\\s*'
    '(?:$_currencyAfter)?\\s+)?to\\s+([^\\d\\n]{2,60})',
    caseSensitive: false,
  );
  static final _fromInSentence = RegExp(
    '\\breceived\\s+(?:(?:$_currency)?\\s*$_number\\s*'
    '(?:$_currencyAfter)?\\s+)?from\\s+([^\\d\\n]{2,60})',
    caseSensitive: false,
  );

  /// "Maria Lopez sent you $45", "Maria Lopez paid you".
  static final _sentYou = RegExp(
    r'^(.{2,60}?)\s+(?:sent|paid)\s+you\b',
    caseSensitive: false,
  );

  /// A UPI VPA (`name@bank`) — searched for anywhere in a line, not
  /// anchored, since it often arrives prefixed with scrambled OCR chrome
  /// (`: UP• name@bank`).
  static final _vpa = RegExp(r'[a-zA-Z0-9._-]+@[a-zA-Z]+');

  /// `ref`/`txn`/`transaction` alone, without a `no`/`id`/`num` suffix, is
  /// too common as ordinary chrome ("Transaction Successful", "Transaction
  /// Details") to trust as a reference-number label — a real screenshot
  /// (GitHub #25) showed "Transaction Successful" getting misread as a
  /// reference otherwise, capturing "Successful" itself as the value. `utr`
  /// needs no such guard: it's never used except as a labelled reference.
  static final _referenceLabel = RegExp(
    r'(?:upi\s*)?(?:ref(?:erence)?\.?\s*(?:no|id|num(?:ber)?|code)|'
    r'(?:txn|transaction|order|payment|transfer)\s*(?:id|no|num(?:ber)?)|'
    r'confirmation\s*(?:code|no|num(?:ber)?)|utr|rrn)\b'
    r'[\s.:#]*(?:no\b[\s.:#]*)?([A-Za-z0-9][A-Za-z0-9 ]{4,28})?',
    caseSensitive: false,
  );
  static final _utrLabel = RegExp(r'\b(?:utr|rrn)\b', caseSensitive: false);

  static final _trailingAmount = RegExp(
    '\\s+(?:$_currency)\\s*$_number\$',
    caseSensitive: false,
  );

  /// UI chrome that can never be a payee name.
  static const _chromeWords = <String>{
    'successful', 'success', 'done', 'ok', 'close', 'share', 'home', 'back',
    'payment', 'transaction', 'details', 'cancel', 'retry', 'help', 'copy',
    'view', 'download', 'receipt', 'sent', 'received', 'completed', 'amount',
    'date', 'total', 'you', 'transfer details', 'transaction details',
    'payment details', 'debited from', 'credited to', 'paid from', 'bank',
    'upi id', 'upiid', 'transaction id', 'reference number', 'status', 'successful!',
  };

  ParseResult parse(RawMessage msg) {
    final lines = msg.body
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return const Rejected(RejectReason.notATransaction);

    final body = lines.join('\n');
    if (_failed.hasMatch(body)) return const Rejected(RejectReason.declined);

    final bill = const _BillReader().read(lines);
    if (bill != null) return bill;

    final amount = _extractAmount(lines);
    if (amount == null) return const Rejected(RejectReason.noAmount);

    final direction = _extractDirection(body);
    if (direction == null) return const Rejected(RejectReason.noDirection);

    final payee = _extractPayee(lines, direction);
    final reference = _extractReference(lines);

    return ParsedMessage(
      amount: amount,
      direction: direction,
      merchant: payee,
      reference: reference,
      confidence: _score(hasPayee: payee != null, hasRef: reference != null),
    );
  }

  Money? _extractAmount(List<String> lines) {
    // Pass 1: a line that is *only* a currency-prefixed amount — the big
    // number alone on its own line is how every UPI app shows what moved.
    for (final line in lines) {
      if (_amountNoise.hasMatch(line)) continue;
      final m = _amount.firstMatch(line);
      if (m == null) continue;
      final withoutMatch = line
          .replaceRange(m.start, m.end, '')
          .replaceAll(RegExp(r'[+\-\u2212\u2013\s]'), '');
      if (withoutMatch.isEmpty) {
        final parsed = _moneyIn(m);
        if (parsed != null && parsed.isPositive) return parsed;
      }
    }
    // Pass 2: the first plausible currency-prefixed amount anywhere, even
    // sharing a line with other text.
    for (final line in lines) {
      if (_amountNoise.hasMatch(line)) continue;
      final m = _amount.firstMatch(line);
      if (m == null) continue;
      final parsed = _moneyIn(m);
      if (parsed != null && parsed.isPositive) return parsed;
    }
    // A row that says it's the amount, with no currency: "Amount  +1,500.00".
    for (final line in lines) {
      if (_amountNoise.hasMatch(line)) continue;
      final m = _labelledAmount.firstMatch(line);
      if (m == null) continue;
      final parsed = Money.tryParseTyped(m.group(1)!);
      if (parsed != null && parsed.isPositive) return parsed;
    }
    // Pass 3: a misread currency glyph glued onto the number, alone on its
    // own line (see [_glyphPrefixedAmount] — a real Paytm screenshot showed
    // "T20.00").
    for (final line in lines) {
      if (_amountNoise.hasMatch(line)) continue;
      final m = _glyphPrefixedAmount.firstMatch(line);
      if (m == null) continue;
      final parsed = Money.tryParseTyped(m.group(1)!);
      if (parsed != null && parsed.isPositive) return parsed;
    }
    // Pass 4: the same misread-glyph idea, but split across two lines
    // instead of glued — a short one-or-two-character artifact (the ₹ glyph
    // landing alone, or — a real PhonePe screenshot showed this too — a
    // contact avatar's initial letter) immediately followed by the bare
    // amount. Checked before the plain first-bare-number fallback below so
    // an unrelated short number earlier on screen (a masked account suffix)
    // can't win first.
    for (var idx = 0; idx < lines.length - 1; idx++) {
      final glyph = lines[idx];
      if (glyph.length > 2 || RegExp(r'[0-9]').hasMatch(glyph)) continue;
      final next = lines[idx + 1];
      if (_amountNoise.hasMatch(next)) continue;
      final m = _bareAmount.firstMatch(next);
      if (m == null) continue;
      final digits = m.group(1)!.replaceAll(RegExp(r'[,.]'), '');
      if (digits.length > _maxBareAmountDigits) continue;
      final parsed = Money.tryParseTyped(m.group(1)!);
      if (parsed != null && parsed.isPositive) return parsed;
    }
    // Pass 5: no currency symbol recognised anywhere — fall back to a bare
    // number alone on its own line (see the doc on [_bareAmount]).
    for (final line in lines) {
      if (_amountNoise.hasMatch(line)) continue;
      final m = _bareAmount.firstMatch(line);
      if (m == null) continue;
      final digits = m.group(1)!.replaceAll(RegExp(r'[,.]'), '');
      if (digits.length > _maxBareAmountDigits) continue;
      final parsed = Money.tryParseTyped(m.group(1)!);
      if (parsed != null && parsed.isPositive) return parsed;
    }
    return null;
  }

  static Money? _moneyIn(RegExpMatch m) =>
      Money.tryParseTyped((m.group(1) ?? m.group(2))!);

  /// Whichever verb appears first wins — same rule as [MessageParser].
  TxDirection? _extractDirection(String body) {
    final e = _expenseWords.firstMatch(body)?.start;
    final i = _incomeWords.firstMatch(body)?.start;
    if (e != null || i != null) {
      if (e == null) return TxDirection.credit;
      if (i == null) return TxDirection.debit;
      return e < i ? TxDirection.debit : TxDirection.credit;
    }
    final signed = _signed.firstMatch(body);
    if (signed != null) {
      return signed.group(1) == '+' ? TxDirection.credit : TxDirection.debit;
    }
    // No verb anywhere — fall back to a bare "From"/"To" header line (see
    // [_fromToLine]).
    final header = _fromToLine.firstMatch(body);
    if (header == null) return null;
    return header.group(1)!.toLowerCase() == 'from'
        ? TxDirection.credit
        : TxDirection.debit;
  }

  String? _extractPayee(List<String> lines, TxDirection direction) {
    final out = direction == TxDirection.debit;
    final label = out ? _toLabel : _fromLabel;
    final sentence = out ? _toInSentence : _fromInSentence;

    // Strategy 1: a label with the name right there on the same line
    // ("Paid to Swiggy", "From Samruddhi Patil") — unambiguous, so it
    // outranks the adjacency guess below. This also covers GPay/PhonePe's
    // "transaction details" screen, which sometimes carries no verb at all,
    // just a bare "From <sender>" / "To <recipient>" header line.
    for (final line in lines) {
      final m = label.firstMatch(line);
      final sameLine = m?.group(1)?.trim();
      if (sameLine == null || sameLine.isEmpty) continue;
      final cleaned = _cleanPayee(sameLine);
      if (cleaned != null) return cleaned;
    }

    for (final line in lines) {
      final name =
          sentence.firstMatch(line)?.group(1) ??
          (out ? null : _sentYou.firstMatch(line)?.group(1));
      if (name == null) continue;
      final cleaned = _cleanPayee(
        name.split(RegExp(r'\s+(?:on|at|for|via|using)\s')).first,
      );
      if (cleaned != null) return cleaned;
    }

    // Strategy 2: the payee's UPI VPA (name@bank) almost always sits right
    // next to their name on screen — a real screenshot (GitHub #25) showed
    // this is more reliable than the "Paid to"/"To" label, whose very next
    // line is sometimes a misread logo/icon rather than the actual name.
    for (var i = 0; i < lines.length; i++) {
      if (!_vpa.hasMatch(lines[i]) || i == 0) continue;
      final cleaned = _cleanPayee(lines[i - 1]);
      if (cleaned != null) return cleaned;
      break; // don't keep hunting past the first VPA sighting
    }

    // Strategy 3: a label with nothing on its own line — the name is on one
    // of the next couple of lines instead (skipping a misread icon/logo).
    for (var i = 0; i < lines.length; i++) {
      final m = label.firstMatch(lines[i]);
      if (m == null) continue;
      for (var j = i + 1; j < lines.length && j <= i + 2; j++) {
        final cleaned = _cleanPayee(lines[j]);
        if (cleaned != null) return cleaned;
      }
    }

    // Strategy 4: no label at all — the name stands above their phone number
    // (GCash), or right above or below the amount (PayPal, Revolut, a card).
    for (var i = 0; i < lines.length; i++) {
      final m = _amount.firstMatch(lines[i]);
      final amountAlone =
          m != null &&
          !lines[i].replaceRange(m.start, m.end, '').contains(_letterOrDigit);
      final phone = _phone.hasMatch(lines[i]);
      if (!amountAlone && !phone) continue;
      for (final j in [i - 1, if (amountAlone) i + 1]) {
        if (j < 0 || j >= lines.length) continue;
        final near = lines[j];
        if (near.contains(RegExp(r'\d{2}')) ||
            _expenseWords.hasMatch(near) ||
            _incomeWords.hasMatch(near)) {
          continue;
        }
        final cleaned = _cleanPayee(near);
        if (cleaned != null && cleaned.length >= 4) return cleaned;
      }
    }
    return null;
  }

  static final _letterOrDigit = RegExp('[A-Za-z0-9]');
  static final _phone = RegExp(r'^\+?\d[\d *-]{8,16}$');

  String? _cleanPayee(String raw) {
    // A bare field label ("Notes:", "Transaction ID:") with nothing after
    // it on the line — never a name, even though it'll otherwise clean up
    // fine (a real Paytm screenshot showed this sitting right before an
    // unrelated VPA and getting picked up as the payee).
    if (raw.trimRight().endsWith(':')) return null;
    final cleaned = raw
        // Its own column, or a name with its amount on the same row
        // ("Shree Foods      ₹700").
        .trim()
        .split(RegExp(r'\s{3,}'))
        .first
        .replaceFirst(_trailingAmount, '')
        // "ROHAN MEHTA (HDFC Bank)" — or cut off at the screen's edge.
        .replaceFirst(RegExp(r'\s*\([^)]*\)?$'), '')
        .replaceAll(RegExp(r'[.,;:]+$'), '')
        .trim();
    if (cleaned.length < 2 || cleaned.length > 60) return null;
    if (_vpa.hasMatch(cleaned)) return null;
    if (RegExp(r'^\d+$').hasMatch(cleaned)) return null;
    if (_amount.hasMatch(cleaned)) return null;
    if (_chromeWords.contains(cleaned.toLowerCase())) return null;
    // Must contain a real run of letters — filters out OCR noise from a
    // misread icon (e.g. "o(") that would otherwise pass every check above.
    if (!RegExp(r'[A-Za-z]{2,}').hasMatch(cleaned)) return null;
    final oddChars = RegExp(r"[^A-Za-z0-9 &.'-]").allMatches(cleaned).length;
    if (oddChars > 1) return null;
    return cleaned;
  }

  /// Same two-shape idea as [_extractPayee]'s label strategy: a value on the
  /// same line as its label, or on the very next line. Applied per *line*
  /// rather than once over the whole joined body — matching within a single
  /// line only, on purpose, so a label with nothing after it can never
  /// accidentally swallow the start of the *next*, unrelated line (found
  /// against a real screenshot, GitHub #25: "PhonePe Transaction ID" sitting
  /// right above an unrelated "Debited from" line).
  String? _extractReference(List<String> lines) =>
      // A UPI screen often has the app's own id as well; the UTR is the one
      // the bank statement and the SMS carry.
      _referenceAfter(lines, _utrLabel) ?? _referenceAfter(lines, null);

  String? _referenceAfter(List<String> lines, RegExp? only) {
    for (var i = 0; i < lines.length; i++) {
      if (only != null && !only.hasMatch(lines[i])) continue;
      final m = _referenceLabel.firstMatch(lines[i]);
      if (m == null) continue;
      final sameLine = _cleanReference(m.group(1));
      if (sameLine != null) return sameLine;
      if (i + 1 < lines.length) {
        final next = _cleanReference(lines[i + 1]);
        if (next != null) return next;
      }
      // This label's value didn't check out — keep scanning; a different
      // label occurrence (e.g. UTR further down) may still have a clean one.
    }
    return null;
  }

  String? _cleanReference(String? raw) {
    if (raw == null) return null;
    var cleaned = raw.trim();
    // "3020 144 229530" is one number, printed in groups. Anything else ends
    // at its first space.
    cleaned = RegExp(r'^[\d ]+$').hasMatch(cleaned)
        ? cleaned.replaceAll(' ', '')
        : cleaned.split(' ').first;
    if (!RegExp(r'^[A-Za-z0-9]{6,25}$').hasMatch(cleaned)) return null;
    // A real screenshot showed a reference label immediately followed by a
    // "Completed" status line rather than its actual value — a reference is
    // always at least partly numeric, so a pure-letter candidate is always
    // wrong.
    if (!RegExp(r'[0-9]').hasMatch(cleaned)) return null;
    return cleaned;
  }

  /// Kept only for inbox sort order/display — never gates auto-approval (see
  /// class doc). Same base weight as [MessageParser]'s scoring for
  /// amount+direction; no sender or balance signal exists here to reward.
  int _score({required bool hasPayee, required bool hasRef}) {
    var score = 40;
    if (hasPayee) score += 30;
    if (hasRef) score += 30;
    return score.clamp(0, 100);
  }
}

/// Reads a bill or till receipt: the shop's name at the top, and the total —
/// not the subtotal, the tax, the cash handed over or the change.
class _BillReader {
  const _BillReader();

  /// Words a bill has and a payment screen doesn't. One alone is chance; a
  /// bill has several.
  static final _billWords = RegExp(
    r'\b(invoice|receipt|bill\s*(?:no|date|amount)|gstin?|[cs]gst|vat|tva|mwst|'
    r'iva|ptu|btw|tax|sub\s*-?\s*total|total|qty|quantity|items?|cash(?:ier)?|'
    r'change|table|price|rate|rounding|discount|mrp|nip|volume|pump|tendered|'
    r'petrol|diesel|fuel|kassa?|paragon|bon|fiscal|jumlah|summe|gesamt)\b',
    caseSensitive: false,
  );

  static final _paymentApp = RegExp(
    r'\b(paid to|sent to|you (?:paid|sent|received)|received from|money sent|'
    r'transaction successful|payment successful|paid successfully|'
    r'debited from|upi|utr|express send|total amount sent)\b',
    caseSensitive: false,
  );

  /// The figure to pay, in every way bills word it — surest first.
  static final _totals = [
    RegExp(
      r'\b(grand\s*total|net\s*(?:amount|amt|payable|total)|'
      r'(?:amount|amt)\s*(?:payable|due|paid)|balance\s*due|'
      r'(?:final|payable)\s*total|'
      r'total\s*(?:payable|due|paid|round\w*|after\s*round\w*)|'
      r'(?:rounded|round\s*d?)\s*total|bill\s*(?:amount|total)|'
      r'total\s*(?:sales?\s*)?\(?\s*incl\w*|'
      r'[aà]\s*pagar|net\s*[aà]\s*payer|te\s*betalen|zu\s*zahlen)',
      caseSensitive: false,
    ),
    RegExp(
      // "iotal", "Jotal", "Tota]": the T is where faint print goes first.
      r'\b([tijl1]?o[tl]a[l1\]](?:e|en)?(?![a-z])|totaal|gesamt\w*|summe|suma|razem|jumlah|importe)\b',
      caseSensitive: false,
    ),
    RegExp(r'\b(amount|amt|montant|betrag)\b', caseSensitive: false),
  ];

  /// Has "total" in it and still isn't the figure to pay.
  static final _notTheTotal = RegExp(
    r'sub\s*-?\s*tot|[tijl1]?o[tl]al\s*(?:it\w+|qty|quantity|pcs|savings?|discount|'
    r'tax|gst|vat|excl|saved|points?|no\b)|\bexcl|before\s*tax|taxable|'
    r'\btax\s*total|\bsupplies\b|'
    r'\b(?:qty|item|items|quantity)\b.*total|\bdescription\b|'
    r'\bsaved\b|\bpoints?\b|\btax\s*(?:amount|amt|total)|'
    r'gst\s*(?:amount|amt|total|summary)|\bdont\b',
    caseSensitive: false,
  );

  /// `1,364.00`, `18,40`, and `2000 .00` where the print was loose.
  static final _price = RegExp(
    r'(?<![\d.,])\d{1,3}(?:[ .,]\d{2,3})*\s?[.,]\s?\d{2}(?![\d%])|'
    r'(?<![\d.,])\d+\s?[.,]\s?\d{2}(?![\d%])',
  );
/// A figure without cents counts only when it is all there is on the row.
  static final _whole = RegExp(
    '^[^A-Za-z0-9]*(?:$_currency)?[\\s=:]*(\\d[\\d,]*)[^A-Za-z0-9]*\$',
    caseSensitive: false,
  );

  static final _handedOver = RegExp(
    r'\b(cash|tendered?|total\s*paid|paid)\b',
    caseSensitive: false,
  );
  static final _change = RegExp(r'\bchange\b', caseSensitive: false);

  ParsedMessage? read(List<String> lines) {
    final body = lines.join('\n');
    if (_paymentApp.hasMatch(body)) return null;
    final words = _billWords
        .allMatches(body)
        .map((m) => m[0]!.toLowerCase())
        .toSet();
    if (words.length < 2) return null;

    final printed = _total(lines);
    final total = _cashLessChange(lines, printed) ?? printed;
    if (total == null) return null;
    final shop = _shop(lines);
    return ParsedMessage(
      amount: total,
      direction: TxDirection.debit,
      merchant: shop,
      confidence: shop == null ? 40 : 60,
    );
  }

  Money? _total(List<String> lines) {
    // On a bill printed with cents, a bare 2840 is 28.40 with its dot lost.
    final cents = lines.expand(_pricesIn).length >= 3;
    for (final label in _totals) {
      final found = <Money>[];
      for (var i = 0; i < lines.length; i++) {
        final m = label.firstMatch(lines[i]);
        if (m == null || _notTheTotal.hasMatch(lines[i])) continue;
        final after = lines[i].substring(m.end);
        final amount =
            _priceIn(after, cents: cents) ??
            // The figure sits on the row below its label, alone.
            (RegExp(r'\d').hasMatch(after) || i + 1 >= lines.length
                ? null
                : RegExp(r'[A-Za-z]{3}').hasMatch(lines[i + 1])
                ? null
                : _priceIn(lines[i + 1], cents: cents));
        if (amount != null && amount.isPositive) found.add(amount);
      }
      if (found.isEmpty) continue;
      // Printed twice beats printed once; then the later one, which is after
      // tax and rounding.
      var best = found.last, times = 0;
      for (final a in found) {
        final n = found.where((o) => o == a).length;
        if (n > times || (n == times && a == found.last)) {
          best = a;
          times = n;
        }
      }
      return best;
    }
    return null;
  }

  /// Cash handed over less the change is what was paid, whatever faint print
  /// did to the total's own row — as long as that figure is on the bill too.
  static Money? _cashLessChange(List<String> lines, Money? printed) {
    final change = lines
        .where(_change.hasMatch)
        .map((l) => _priceIn(l, cents: true))
        .nonNulls
        .firstOrNull;
    if (change == null) return null;
    for (final line in lines.where(_handedOver.hasMatch)) {
      final cash = _priceIn(line, cents: true);
      if (cash == null || cash <= change) continue;
      final paid = cash - change;
      if (paid == printed) return paid;
      final near = printed != null && (paid - printed).abs <= const Money(5);
      if (near || lines.any((l) => _pricesIn(l).contains(paid))) return paid;
    }
    return null;
  }

  static Iterable<Money> _pricesIn(String text) => _price
      .allMatches(text)
      // A discount or a refunded row.
      .where((m) => !text.substring(0, m.start).trimRight().endsWith('-'))
      .map((m) => Money.tryParseTyped(m[0]!.replaceAll(' ', '')))
      .nonNulls;

  /// The largest price on the row: next to a total there may be its tax.
  /// With [cents], a figure must be printed with them.
  static Money? _priceIn(String text, {bool cents = false}) {
    Money? largest;
    for (final p in _pricesIn(text)) {
      if (largest == null || p > largest) largest = p;
    }
    if (largest != null || cents) return largest;
    final whole = _whole.firstMatch(text)?.group(1);
    return whole == null ? null : Money.tryParseTyped(whole);
  }

  static final _heading = RegExp(
    r'\b(invoice|receipt|welcome|bill|cash\s*memo|original|duplicate|copy|'
    r'gstin?|tel|phone|ph|fax|www|date|time|table|cashier|order|token|'
    r'thank|customer|tax|road|street|jalan|jln|lot|no|kawasan|seksyen|section|'
    r'bandar|floor|cash\s*sale)\b|\.com|@',
    caseSensitive: false,
  );
  static final _postcode = RegExp(r'\b\d{5,6}\b');
  static final _company = RegExp(
    r'\b(sdn|bhd|ltd|limited|pvt|llp|llc|inc|gmbh|enterprises?|trading|'
    r'restaurant|restoran|cafe|coffee|bakery|hotel|mart|supermarket|stores?|'
    r'shop|pharmacy|medicals?|hardware|stationery|petroleum|traders?)\b',
    caseSensitive: false,
  );

  /// The first line that reads like a name: a photo's edges leave scraps of
  /// letters above it.
  static String? _shop(List<String> lines) {
    String? first;
    for (final raw in lines.take(8)) {
      final line = raw
          .split(RegExp(r'\s{4,}'))
          .first
          .replaceAll(RegExp(r'\s*\([^)]*\)?$'), '')
          .replaceAll(RegExp(r"^[^A-Za-z0-9]+|[^A-Za-z0-9.')]+$"), '')
          .replaceAll(RegExp(r'\s{2,}'), ' ');
      if (line.length < 4 || line.length > 48) continue;
      if (_heading.hasMatch(line)) continue;
      if (_postcode.hasMatch(line)) continue;
      final letters = RegExp('[A-Za-z]').allMatches(line).length;
      if (letters < line.replaceAll(' ', '').length * 0.6) continue;
      final word = RegExp(r"[A-Za-z']{3,}").allMatches(line).any((w) {
        final l = w[0]!.toLowerCase();
        return l.split('').toSet().length >= 3 && l.contains(RegExp('[aeiouy]'));
      });
      if (!word) continue;
      // Handwriting and logos come first often enough: a line that says it's
      // a business wins.
      if (_company.hasMatch(line)) return line;
      first ??= line;
    }
    return first;
  }
}
