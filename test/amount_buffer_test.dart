import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/features/add_transaction/amount_buffer.dart';

/// GitHub #45: opening an existing transaction for edit prefilled the
/// keypad buffer with its amount (e.g. "15.44"), which already has two
/// decimal digits — the old inline guard in `_onKey` then rejected every
/// digit tap, since appending always lands after the decimal point once two
/// digits are already there. Only backspace worked. `freshEntry` is what
/// fixes it: the very first tap after loading a prefilled value clears the
/// buffer instead of trying to extend it.
void main() {
  group('AmountBuffer.applyKey — composing from scratch', () {
    test('digits accumulate left to right', () {
      var b = '';
      for (final k in ['1', '5']) {
        b = AmountBuffer.applyKey(b, k);
      }
      expect(b, '15');
    });

    test('a lone leading zero is replaced, not extended', () {
      expect(AmountBuffer.applyKey('0', '7'), '7');
    });

    test('a dot starts the fraction, defaulting the integer part to 0', () {
      expect(AmountBuffer.applyKey('', '.'), '0.');
    });

    test('a second dot is ignored', () {
      expect(AmountBuffer.applyKey('12.5', '.'), '12.5');
    });

    test('a third decimal digit is rejected', () {
      expect(AmountBuffer.applyKey('12.34', '5'), '12.34');
    });

    test('caps at 12 significant digits', () {
      final twelve = '1' * 12;
      expect(AmountBuffer.applyKey(twelve, '9'), twelve);
    });
  });

  group('AmountBuffer.applyKey — freshEntry (GitHub #45)', () {
    test('the first tap after loading a prefilled value replaces it', () {
      expect(
        AmountBuffer.applyKey('15.44', '7', freshEntry: true),
        '7',
        reason: 'before the fix, this tap was silently swallowed',
      );
    });

    test('a dot as the first fresh tap starts a clean fraction', () {
      expect(AmountBuffer.applyKey('15.44', '.', freshEntry: true), '0.');
    });

    test('freshEntry only clears on that one call — callers must not '
        'repeat it', () {
      var b = AmountBuffer.applyKey('15.44', '7', freshEntry: true);
      b = AmountBuffer.applyKey(b, '9'); // freshEntry: false, the default
      expect(b, '79');
    });
  });

  group('AmountBuffer.applyBackspace', () {
    test('removes the last character', () {
      expect(AmountBuffer.applyBackspace('15.44'), '15.4');
    });

    test('an empty buffer stays empty', () {
      expect(AmountBuffer.applyBackspace(''), '');
    });

    test('backspacing a prefilled value then typing extends what is left', () {
      final afterBackspace = AmountBuffer.applyBackspace('15.44');
      expect(afterBackspace, '15.4');
      // Only the very first interaction after loading is "fresh" — a digit
      // right after a backspace must extend, not wipe, what's left.
      expect(AmountBuffer.applyKey(afterBackspace, '9'), '15.49');
    });
  });

  group('Calculator keys (GitHub #257)', () {
    String type(List<String> keys, [String start = '']) {
      var b = start;
      for (final k in keys) {
        b = AmountBuffer.applyKey(b, k);
      }
      return b;
    }

    const plus = AmountBuffer.plus;
    const minus = AmountBuffer.minus;
    const times = AmountBuffer.times;
    const divide = AmountBuffer.divide;

    test('00 appends two zeros', () {
      expect(type(['5', '00']), '500');
    });

    test('00 on an empty buffer is a single zero', () {
      expect(type(['00']), '0');
    });

    test('an operator on an empty buffer is ignored', () {
      expect(type([plus]), '');
    });

    test('a second operator replaces the first', () {
      expect(type(['1', '2', plus, times]), '12$times');
    });

    test('an operator after a trailing dot drops the dot', () {
      expect(type(['1', '2', '.', plus]), '12$plus');
    });

    test('each number in a sum keeps its own two-decimal cap', () {
      expect(type(['1', '.', '2', '5', plus, '3', '.', '7', '5', '9']),
          '1.25${plus}3.75');
    });

    test('a dot after an operator starts 0.', () {
      expect(type(['4', plus, '.']), '4${plus}0.');
    });

    test('a lone leading zero after an operator is replaced', () {
      expect(type(['4', plus, '0', '7']), '4${plus}7');
    });

    test('an operator continues a prefilled amount rather than replacing it',
        () {
      expect(AmountBuffer.applyKey('450', plus, freshEntry: true), '450$plus');
    });

    test('evaluates × and ÷ before + and −', () {
      expect(AmountBuffer.evaluate('120${plus}45${times}2'), 210);
      expect(AmountBuffer.evaluate('100${minus}20${divide}4'), 95);
    });

    test('rounds to two decimals', () {
      expect(AmountBuffer.evaluate('10${divide}3'), 3.33);
      expect(AmountBuffer.evaluate('0.1${plus}0.2'), 0.3);
    });

    test('a trailing operator is ignored while typing', () {
      expect(AmountBuffer.evaluate('120$plus'), 120);
    });

    test('division by zero and negative totals give nothing', () {
      expect(AmountBuffer.evaluate('5${divide}0'), isNull);
      expect(AmountBuffer.evaluate('5${minus}9'), isNull);
    });

    test('resolve gives the plain number callers parse', () {
      expect(AmountBuffer.resolve('120${plus}45'), '165');
      expect(AmountBuffer.resolve('10${divide}4'), '2.5');
      expect(AmountBuffer.resolve('10${divide}3'), '3.33');
      expect(AmountBuffer.resolve('12.'), '12.');
      expect(AmountBuffer.resolve('5${minus}9'), '');
    });

    test('spaced puts room around operators', () {
      expect(AmountBuffer.spaced('120${plus}45'), '120 $plus 45');
    });
  });
}
