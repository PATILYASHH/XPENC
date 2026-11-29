import 'l10n/l10n.dart';

/// A currency the app can display amounts in. Money is always **stored** as an
/// integer number of minor units (hundredths); a currency only changes how that
/// number is *rendered* — its symbol, how many decimals to show, and (via
/// [MoneyFormat]) how digits are grouped.
///
/// [decimalDigits] is a display choice. Storage stays at two places regardless,
/// so switching currency never rewrites the ledger.
class Currency {
  const Currency(this.code, this.symbol, this.name, {this.decimalDigits = 2});

  /// ISO 4217 code, e.g. `INR`, `USD`, `BDT`.
  final String code;

  /// The glyph shown before the amount, e.g. `₹`, `$`, `৳`.
  final String symbol;

  /// Human name for the picker, e.g. `Indian Rupee`.
  final String name;

  /// How many fraction digits to show. Most currencies use 2; yen-like ones 0;
  /// a few Gulf currencies 3.
  final int decimalDigits;

  /// [symbol] as the interface writes it. A symbol spelt in Arabic or
  /// Cyrillic letters is noise in an interface written in neither — "د.ا"
  /// in English (GitHub #215) — so the code stands in: "JOD 99.991", as
  /// English writes it. A sign of its own (₹ ₽ ৳ ﷼) shows everywhere, and
  /// a currency the person made keeps the symbol they typed.
  String get shownSymbol {
    final languages = _arabicLetter.hasMatch(symbol)
        ? _arabicScript
        : _cyrillicLetter.hasMatch(symbol)
        ? _cyrillicScript
        : null;
    if (languages == null || languages.contains(L10n.code)) return symbol;
    return isBuiltInCurrency(code) ? code : symbol;
  }

  /// Whether [shownSymbol] is the code standing in for the symbol — an
  /// amount then needs a space after it ("JOD 99.991", not "JOD99.991").
  bool get showsCodeForSymbol => symbol != code && shownSymbol == code;
}

/// Languages the app may be shown in that are written in each script.
const _arabicScript = {'ar', 'fa', 'ur', 'ps', 'sd', 'ckb', 'ug'};
const _cyrillicScript = {'ru', 'uk', 'be', 'bg', 'mk', 'sr', 'kk', 'ky', 'mn'};

/// A letter (not a currency sign such as ؋ or ﷼) of each script.
final _arabicLetter = RegExp(r'(?=\p{L})\p{Script=Arabic}', unicode: true);
final _cyrillicLetter = RegExp(r'(?=\p{L})\p{Script=Cyrillic}', unicode: true);

/// The out-of-the-box currency. Kept as the default everywhere so nothing has
/// to be configured before the first frame, and so existing users (whose
/// `currencyCode` defaults to `INR`) see no change.
const Currency kDefaultCurrency = Currency('INR', '₹', 'Indian Rupee');

/// Look a currency up by code — built-in or one the person made
/// ([customCurrencyList]) — falling back to [kDefaultCurrency] for an unknown
/// code (an old backup, a corrupt setting) rather than crashing.
Currency currencyForCode(String? code) {
  if (code == null) return kDefaultCurrency;
  for (final c in kCurrencies) {
    if (c.code == code) return c;
  }
  for (final c in _customCurrencies) {
    if (c.code == code) return c;
  }
  return kDefaultCurrency;
}

/// Whether [code] is one of the app's own [kCurrencies] — a custom currency
/// can't take one of those codes.
bool isBuiltInCurrency(String code) => kCurrencies.any((c) => c.code == code);

List<Currency> _customCurrencies = const [];

/// Currencies the person made themselves, for one the app doesn't list.
/// A cache of the `CustomCurrencies` table — `AppDatabase` keeps it in step
/// on open and after every change, so [currencyForCode] resolves them
/// everywhere without a query.
List<Currency> get customCurrencyList => _customCurrencies;

/// Replaces [customCurrencyList]. Returns whether anything changed.
bool setCustomCurrencyList(List<Currency> currencies) {
  final same =
      currencies.length == _customCurrencies.length &&
      [
        for (var i = 0; i < currencies.length; i++)
          currencies[i].code == _customCurrencies[i].code &&
              currencies[i].symbol == _customCurrencies[i].symbol &&
              currencies[i].name == _customCurrencies[i].name &&
              currencies[i].decimalDigits == _customCurrencies[i].decimalDigits,
      ].every((same) => same);
  if (same) return false;
  _customCurrencies = List.unmodifiable(currencies);
  return true;
}

/// Every currency a picker offers: the person's own first, then the rest.
List<Currency> get allCurrencies => [..._customCurrencies, ...kCurrencies];

/// A curated, alphabetical-by-name set of world currencies. Not exhaustive, but
/// broad — and easy to extend: add a row and it shows up in the picker. When a
/// user's currency is missing they can make their own (see
/// [customCurrencyList]) or pick the closest and hide the symbol (see the "Show
/// currency symbol" setting).
const List<Currency> kCurrencies = [
  Currency('AFN', '؋', 'Afghan Afghani'),
  Currency('ALL', 'L', 'Albanian Lek'),
  Currency('DZD', 'دج', 'Algerian Dinar'),
  Currency('ARS', r'$', 'Argentine Peso'),
  Currency('AMD', '֏', 'Armenian Dram'),
  Currency('AUD', r'$', 'Australian Dollar'),
  Currency('AZN', '₼', 'Azerbaijani Manat'),
  Currency('BHD', '.د.ب', 'Bahraini Dinar', decimalDigits: 3),
  Currency('BDT', '৳', 'Bangladeshi Taka'),
  Currency('BYN', 'Br', 'Belarusian Ruble'),
  Currency('BTN', 'Nu.', 'Bhutanese Ngultrum'),
  Currency('BOB', 'Bs.', 'Bolivian Boliviano'),
  Currency('BAM', 'KM', 'Bosnia-Herzegovina Mark'),
  Currency('BWP', 'P', 'Botswanan Pula'),
  Currency('BRL', r'R$', 'Brazilian Real'),
  Currency('BGN', 'лв', 'Bulgarian Lev'),
  Currency('KHR', '៛', 'Cambodian Riel'),
  Currency('CAD', r'$', 'Canadian Dollar'),
  Currency('XAF', 'FCFA', 'Central African CFA Franc', decimalDigits: 0),
  Currency('CLP', r'$', 'Chilean Peso', decimalDigits: 0),
  Currency('CNY', '¥', 'Chinese Yuan'),
  Currency('COP', r'$', 'Colombian Peso'),
  Currency('CRC', '₡', 'Costa Rican Colón'),
  Currency('HRK', 'kn', 'Croatian Kuna'),
  Currency('CZK', 'Kč', 'Czech Koruna'),
  Currency('DKK', 'kr', 'Danish Krone'),
  Currency('DOP', r'RD$', 'Dominican Peso'),
  Currency('EGP', 'E£', 'Egyptian Pound'),
  Currency('ETB', 'Br', 'Ethiopian Birr'),
  Currency('EUR', '€', 'Euro'),
  Currency('GEL', '₾', 'Georgian Lari'),
  Currency('GHS', '₵', 'Ghanaian Cedi'),
  Currency('GTQ', 'Q', 'Guatemalan Quetzal'),
  Currency('HNL', 'L', 'Honduran Lempira'),
  Currency('HKD', r'HK$', 'Hong Kong Dollar'),
  Currency('HUF', 'Ft', 'Hungarian Forint'),
  Currency('ISK', 'kr', 'Icelandic Króna', decimalDigits: 0),
  Currency('INR', '₹', 'Indian Rupee'),
  Currency('IDR', 'Rp', 'Indonesian Rupiah'),
  Currency('IRR', '﷼', 'Iranian Rial'),
  Currency('IQD', 'ع.د', 'Iraqi Dinar', decimalDigits: 3),
  Currency('ILS', '₪', 'Israeli New Shekel'),
  Currency('JMD', r'J$', 'Jamaican Dollar'),
  Currency('JPY', '¥', 'Japanese Yen', decimalDigits: 0),
  Currency('JOD', 'د.ا', 'Jordanian Dinar', decimalDigits: 3),
  Currency('KZT', '₸', 'Kazakhstani Tenge'),
  Currency('KES', 'KSh', 'Kenyan Shilling'),
  Currency('KWD', 'د.ك', 'Kuwaiti Dinar', decimalDigits: 3),
  Currency('LAK', '₭', 'Lao Kip'),
  Currency('LBP', 'ل.ل', 'Lebanese Pound'),
  Currency('LKR', 'Rs', 'Sri Lankan Rupee'),
  Currency('MOP', r'MOP$', 'Macanese Pataca'),
  Currency('MKD', 'ден', 'Macedonian Denar'),
  Currency('MYR', 'RM', 'Malaysian Ringgit'),
  Currency('MVR', 'Rf', 'Maldivian Rufiyaa'),
  Currency('MUR', '₨', 'Mauritian Rupee'),
  Currency('MXN', r'$', 'Mexican Peso'),
  Currency('MDL', 'L', 'Moldovan Leu'),
  Currency('MNT', '₮', 'Mongolian Tögrög'),
  Currency('MAD', 'د.م.', 'Moroccan Dirham'),
  Currency('MMK', 'K', 'Myanmar Kyat'),
  Currency('NPR', '₨', 'Nepalese Rupee'),
  Currency('TWD', r'NT$', 'New Taiwan Dollar'),
  Currency('NZD', r'$', 'New Zealand Dollar'),
  Currency('NGN', '₦', 'Nigerian Naira'),
  Currency('NOK', 'kr', 'Norwegian Krone'),
  Currency('OMR', 'ر.ع.', 'Omani Rial', decimalDigits: 3),
  Currency('PKR', '₨', 'Pakistani Rupee'),
  Currency('PAB', 'B/.', 'Panamanian Balboa'),
  Currency('PYG', '₲', 'Paraguayan Guaraní', decimalDigits: 0),
  Currency('PEN', 'S/', 'Peruvian Sol'),
  Currency('PHP', '₱', 'Philippine Peso'),
  Currency('PLN', 'zł', 'Polish Złoty'),
  Currency('QAR', 'ر.ق', 'Qatari Riyal'),
  Currency('RON', 'lei', 'Romanian Leu'),
  Currency('RUB', '₽', 'Russian Ruble'),
  Currency('RWF', 'FRw', 'Rwandan Franc', decimalDigits: 0),
  Currency('SAR', 'ر.س', 'Saudi Riyal'),
  Currency('RSD', 'дин.', 'Serbian Dinar'),
  Currency('SGD', r'S$', 'Singapore Dollar'),
  Currency('ZAR', 'R', 'South African Rand'),
  Currency('KRW', '₩', 'South Korean Won', decimalDigits: 0),
  Currency('GBP', '£', 'British Pound'),
  Currency('SEK', 'kr', 'Swedish Krona'),
  Currency('CHF', 'CHF', 'Swiss Franc'),
  Currency('TZS', 'TSh', 'Tanzanian Shilling'),
  Currency('THB', '฿', 'Thai Baht'),
  Currency('TND', 'د.ت', 'Tunisian Dinar', decimalDigits: 3),
  Currency('TRY', '₺', 'Turkish Lira'),
  Currency('UGX', 'USh', 'Ugandan Shilling', decimalDigits: 0),
  Currency('UAH', '₴', 'Ukrainian Hryvnia'),
  Currency('AED', 'د.إ', 'UAE Dirham'),
  Currency('USD', r'$', 'US Dollar'),
  Currency('UYU', r'$U', 'Uruguayan Peso'),
  Currency('UZS', "so'm", 'Uzbekistani Som'),
  Currency('VND', '₫', 'Vietnamese Dong', decimalDigits: 0),
  Currency('XOF', 'CFA', 'West African CFA Franc', decimalDigits: 0),
  Currency('ZMW', 'K', 'Zambian Kwacha'),
];
