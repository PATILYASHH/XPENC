import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/currency.dart';
import 'package:xpenc/core/l10n/l10n.dart';
import 'package:xpenc/core/money.dart';

/// GitHub #215: the Jordanian Dinar showed "د.ا" in the English interface.
/// A symbol spelt in another script's letters gives way to the ISO code —
/// "JOD 99.991" — except in an interface written in that script.
void main() {
  tearDown(() => L10n.debugUse('en', const {}));

  test('Arabic letters give way to the code in English', () {
    L10n.debugUse('en', const {});
    final jod = currencyForCode('JOD');
    expect(jod.shownSymbol, 'JOD');
    expect(MoneyFormat.symbolIn(const Money(9999), jod), 'JOD 99.990');
    expect(currencyForCode('AED').shownSymbol, 'AED');
    expect(currencyForCode('SAR').shownSymbol, 'SAR');
  });

  test('an Arabic-script interface keeps the symbol', () {
    L10n.debugUse('ar', const {});
    expect(currencyForCode('JOD').shownSymbol, 'د.ا');
    L10n.debugUse('fa', const {});
    expect(currencyForCode('KWD').shownSymbol, 'د.ك');
  });

  test('Cyrillic letters follow the same rule', () {
    L10n.debugUse('en', const {});
    expect(currencyForCode('BGN').shownSymbol, 'BGN');
    L10n.debugUse('ru', const {});
    expect(currencyForCode('BGN').shownSymbol, 'лв');
  });

  test('currency signs and Latin symbols never change', () {
    L10n.debugUse('en', const {});
    // ﷼ and ؋ are signs, not letters, though they're Arabic script.
    for (final code in [
      'INR',
      'USD',
      'EUR',
      'IRR',
      'AFN',
      'RUB',
      'BDT',
      'CHF',
    ]) {
      final c = currencyForCode(code);
      expect(c.shownSymbol, c.symbol, reason: code);
      expect(c.showsCodeForSymbol, isFalse, reason: code);
    }
    expect(
      MoneyFormat.symbolIn(const Money(150), currencyForCode('INR')),
      '₹1.50',
    );
  });

  test("a currency the person made keeps the symbol they typed", () {
    L10n.debugUse('en', const {});
    const mine = Currency('XJD', 'د.ا', 'My dinar');
    expect(mine.shownSymbol, 'د.ا');
  });

  test('the app-wide formats and the amount field follow it', () {
    L10n.debugUse('en', const {});
    addTearDown(
      () => MoneyFormat.configure(currency: kDefaultCurrency, showSymbol: true),
    );
    MoneyFormat.configure(currency: currencyForCode('JOD'), showSymbol: true);
    expect(MoneyFormat.symbol(const Money(1250)), 'JOD 12.500');
    expect(MoneyFormat.inputPrefix, 'JOD ');
  });
}
