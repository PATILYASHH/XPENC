import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/message_capture/parser/bank_message.dart';
import 'package:xpenc/features/message_capture/parser/screenshot_parser.dart';

const parser = ScreenshotParser();

ParseResult run(String body) => parser.parse(
      RawMessage(
        body: body,
        sender: 'Screenshot',
        receivedAt: DateTime(2026, 8, 15),
        source: MessageSourceKind.screenshot,
      ),
    );

ParsedMessage ok(String body) {
  final r = run(body);
  expect(r, isA<ParsedMessage>(), reason: 'expected a parse, got $r');
  return r as ParsedMessage;
}

RejectReason rejected(String body) {
  final r = run(body);
  expect(r, isA<Rejected>(), reason: 'expected a reject, got $r');
  return (r as Rejected).reason;
}

void main() {
  group('a PhonePe/GPay "payment successful" screenshot — money out', () {
    test('label and name on separate lines', () {
      final p = ok(
        'Payment Successful\n'
        '₹500\n'
        'Paid to\n'
        'John Doe\n'
        '15 Aug 2026, 10:30 am\n'
        'UPI Transaction ID\n'
        '123456789012',
      );
      expect(p.amount, Money.fromRupees(500));
      expect(p.direction, TxDirection.debit);
      expect(p.merchant, 'John Doe');
      expect(p.reference, '123456789012');
    });

    test('label and name on the same line', () {
      final p = ok(
        'Payment Successful\n'
        'Paid to Swiggy\n'
        '₹350.50\n'
        'Txn ID: ABC123XYZ456',
      );
      expect(p.amount, Money.fromRupees(350.50));
      expect(p.direction, TxDirection.debit);
      expect(p.merchant, 'Swiggy');
      expect(p.reference, 'ABC123XYZ456');
    });
  });

  group('a "payment received" screenshot — money in', () {
    test('parses direction, amount and sender', () {
      final p = ok(
        '₹1,200\n'
        'Payment received\n'
        'Received from\n'
        'Priya Sharma\n'
        'UPI Ref No 987654321098',
      );
      expect(p.amount, Money.fromRupees(1200));
      expect(p.direction, TxDirection.credit);
      expect(p.merchant, 'Priya Sharma');
      expect(p.reference, '987654321098');
    });
  });

  test('a cashback figure is never mistaken for the paid amount', () {
    final p = ok(
      'Payment Successful\n'
      'Paid to Amazon\n'
      '₹999\n'
      'Cashback ₹20',
    );
    expect(p.amount, Money.fromRupees(999),
        reason: 'must pick the txn amount, not the cashback');
    expect(p.merchant, 'Amazon');
  });

  test('confidence rewards a found payee and reference', () {
    final withBoth = ok(
      'Payment Successful\nPaid to Swiggy\n₹350\nUPI Ref No 123456789012',
    );
    final amountAndDirectionOnly = ok('Payment Successful\n₹350');
    expect(withBoth.confidence, greaterThan(amountAndDirectionOnly.confidence));
    expect(amountAndDirectionOnly.confidence, 40);
  });

  test(
    'a real PhonePe screenshot (GitHub #25) — no ₹ glyph, scrambled block '
    'order, an icon misread as a name, and a stray "Transaction Successful" '
    "that must not be mistaken for a reference number",
    () {
      final p = ok(
        'Paid to\n'
        'o(\n'
        'Sent to\n'
        'Transaction Successful\n'
        '04:06 pm on 11 Aug 2026\n'
        'Shree Foods\n'
        'shrikantpatil6@bpunity\n'
        ':Transfer Details\n'
        ': UP• shrikantpatil6@bpunity\n'
        'UNIFIED PAYMENTS INTERFACE\n'
        'PhonePe Transaction ID\n'
        'Debited from\n'
        'T2608111606297137560 265\n'
        'Yash\n'
        'UTR: 243197130234\n'
        'Powered by\n'
        'UPIAXIS BANK\n'
        '700\n'
        'NIFIFD PAYAENTS INTERFACE\n'
        '700',
      );
      expect(p.amount, Money.fromRupees(700),
          reason: 'no currency symbol survived OCR — must fall back to the '
              'bare "700" line');
      expect(p.direction, TxDirection.debit);
      expect(p.merchant, 'Shree Foods',
          reason: 'the line right after "Paid to" is a misread icon ("o("), '
              'not the name — must recover via the VPA-adjacency strategy');
      expect(p.reference, '243197130234',
          reason: 'the UTR, not "Successful" misread off "Transaction '
              'Successful" and not "Debited" bleeding across the line after '
              'the label-only "PhonePe Transaction ID" line');
    },
  );

  test(
    'a real Paytm screenshot — QR-merchant payment with no ₹ glyph at all, '
    'misread as a bare "T" glued onto the digits, and a "Notes:" label that '
    'must not be mistaken for a payee name',
    () {
      final p = ok(
        'Sent from:\n'
        'Notes:\n'
        'paytmqr6udoom@ptys\n'
        'Transaction ID:\n'
        'Paid from\n'
        'Samsung Wallet\n'
        '12 AUG 2026, 06:15 PM\n'
        'T20.00\n'
        'Powered by\n'
        'Sent\n'
        'yashpatil6161@pingpay\n'
        '228896402246\n'
        'AXIS BANK |LFI\n'
        'UNIFIED PAYMENTS INTERFACE\n'
        'UPI',
      );
      expect(p.amount, Money.fromRupees(20),
          reason: '₹ misread as a bare "T" glued onto "20.00"');
      expect(p.direction, TxDirection.debit);
      expect(p.merchant, isNull,
          reason: 'the only name-shaped line is "Notes:", a bare field '
              'label with nothing after it — never a real payee');
    },
  );

  test(
    'a real Google Pay screenshot — "transaction details" for money '
    'received, with no "received"/"credited" verb anywhere and an '
    'unrelated VPA sitting right above the account owner\'s own name',
    () {
      final p = ok(
        'From Samruddhi Patil\n'
        '+91 88578 72913\n'
        '80\n'
        'UPI transaction ID\n'
        '126372525429\n'
        'S\n'
        '16 Jul 2026, 12:15 pm\n'
        'Pnank India Post Payment Bank 8149\n'
        'India)\n'
        'Khau\n'
        'Completed\n'
        'To: Yash Sandip Patil\n'
        'Google Pay parthmagadum1@okaxis\n'
        'From: SAMRUDDHI SUDHIR PATIL (Bank of\n'
        'CICAgLi4qpCOBA\n'
        'Google Pay •\n'
        'samruddhipatil568-1@okhdfcbank\n'
        'Google transaction ID\n'
        'Payments may take up to 3 working days to be\n'
        'reflected in yOur accOunt\n'
        'POWERED BY\n'
        'UPI»\n'
        'UNIFIED PAYMENTS INTERFACE\n'
        'G Pay',
      );
      expect(p.amount, Money.fromRupees(80));
      expect(p.direction, TxDirection.credit,
          reason: 'no "received"/"credited" verb anywhere — must fall back '
              'to the bare "From Samruddhi Patil" header line');
      expect(p.merchant, 'Samruddhi Patil',
          reason: 'the same-line "From X" header must win over the VPA '
              'sitting above "To: Yash Sandip Patil" (the account owner, '
              'not the sender)');
      expect(p.reference, '126372525429');
    },
  );

  test(
    'a real PhonePe screenshot — "transaction details" for money sent, '
    'with no "sent"/"paid" verb anywhere, a masked account suffix that '
    'must not be mistaken for the amount, and a "Completed" status line '
    'that must not be mistaken for the reference',
    () {
      final p = ok(
        'To KAMBALE BALVANT GOPAL\n'
        'Inda Post\n'
        '8149\n'
        'K\n'
        '70\n'
        '22 Jun 2026, 10:41 am\n'
        '653902148962\n'
        'Pay again\n'
        'India Post Payment Bank\n'
        'UPI transaction ID\n'
        'Completed\n'
        'To: KAMBALE BALVANT GOPAL\n'
        'PhonePe• 9552829783@axl\n'
        'From: YESH SANDIP PATIL (India Post\n'
        'Payment Bank)\n'
        'CICAgNjNKPPiBQ\n'
        'Google Pay • parthmagadum1@okicici\n'
        'Google transaction ID\n'
        'POWERED BY\n'
        'UPI\n'
        'UNIFIED PAYMENTS INTERFACE\n'
        'G Pay',
      );
      expect(p.amount, Money.fromRupees(70),
          reason: 'the masked account suffix "8149" appears earlier in '
              'reading order than the real amount — must not win');
      expect(p.direction, TxDirection.debit,
          reason: 'no "sent"/"paid" verb anywhere — must fall back to the '
              'bare "To KAMBALE BALVANT GOPAL" header line');
      expect(p.merchant, 'KAMBALE BALVANT GOPAL');
      expect(p.reference, isNull,
          reason: '"Completed" sits right after the "UPI transaction ID" '
              'label — a pure-letter status word must never be accepted '
              'as a reference, and the real ID nearby has no label at all');
    },
  );

  group('payment apps outside India', () {
    void reads(
      String name,
      String text, {
      required num amount,
      TxDirection direction = TxDirection.debit,
      String? payee,
      String? reference,
    }) => test(name, () {
      final p = ok(text);
      expect(p.amount, Money.fromRupees(amount));
      expect(p.direction, direction);
      expect(p.merchant, payee);
      expect(p.reference, reference);
    });

    reads(
      'PayPal, a sentence',
      'You sent \$120.50 to Daniel Reed\nWe\'ll let Daniel know.',
      amount: 120.50,
      payee: 'Daniel Reed',
    );
    reads(
      'PayPal, details',
      'Maria Lopez\n-\$45.00\nMoney Sent\nStatus     Completed\n'
          'Transaction ID     8XJ20541KT937262R',
      amount: 45,
      payee: 'Maria Lopez',
      reference: '8XJ20541KT937262R',
    );
    reads(
      'Venmo, money in',
      'Priya Shah paid you\n+ \$18.75\nTaxi\nStatus     Complete',
      amount: 18.75,
      direction: TxDirection.credit,
      payee: 'Priya Shah',
    );
    reads(
      'Wise: what they get, not the fee',
      'To Anna Schmidt\n300.00 EUR\nSent\nTransfer number     1284463920\n'
          'Our fee     1.42 EUR',
      amount: 300,
      payee: 'Anna Schmidt',
      reference: '1284463920',
    );
    reads(
      'Revolut: only a sign and a shop',
      '9:41\n-£23.90\nTesco Express\n19 December 2026, 18:05\nCompleted',
      amount: 23.90,
      payee: 'Tesco Express',
    );
    reads(
      'a real GCash screen — ₱ read as P, a reference in groups',
      'Express Send\nARVIN BAUTISTA\n+63 917 555 0123\nSent via GCash\n'
          'Amount     800.00\nTotal Amount Sent     P800.00\n'
          'Ref No. 0019 144 239168',
      amount: 800,
      payee: 'ARVIN BAUTISTA',
      reference: '0019144239168',
    );
    reads(
      'a real GCash details screen — a phone number is not the amount',
      'Transaction Details\nTransfer from\n0930215     to\n0999375\n'
          'Amount     +1,500.00\nDate & Time Oct 06, 2024 8:26 AM',
      amount: 1500,
      direction: TxDirection.credit,
    );
    reads(
      'M-Pesa: not the balance or the cost',
      'TLF4K2M9QX Confirmed. Ksh500.00 sent to JOHN KAMAU\n'
          '0712345678 on 15/12/26 at 7:02 PM. New M-PESA balance is\n'
          'Ksh1,240.50. Transaction cost, Ksh7.00.',
      amount: 500,
      payee: 'JOHN KAMAU',
    );
    reads(
      'PIX: a decimal comma, in Portuguese',
      'Comprovante de transferencia\nValor     R\$ 89,90\n'
          'Tipo     Pix enviado\nPara     Carlos Oliveira',
      amount: 89.90,
      payee: 'Carlos Oliveira',
    );
  });

  group('bills and receipts', () {
    test('the grand total, with the shop from the top', () {
      final p = ok(
        '— aE __\nSPICE GARDEN\n12 FC Road, Pune 411004\n'
        'GSTIN: 27ABCDE1234F1Z5\nBill No: 1482     13/12/2026\n'
        '2 Paneer Tikka     480.00\nSub Total     850.00\n'
        'CGST 2.5%     21.25\nSGST 2.5%     21.25\nGRAND TOTAL     892.50',
      );
      expect(p.amount, Money.fromRupees(892.50));
      expect(p.direction, TxDirection.debit);
      expect(p.merchant, 'SPICE GARDEN');
    });

    test('not the total before the discount, the cash or the change', () {
      final p = ok(
        'FRESH MART SUPERMARKET\nTAX INVOICE\nTotal Items: 5     Qty: 5\n'
        'Total Amount     1,434.00\nDiscount     70.00\n'
        'Net Payable     Rs. 1,364.00\nCash     1,500.00\nChange     136.00',
      );
      expect(p.amount, Money.fromRupees(1364));
    });

    test('a faint total is put right by cash less change', () {
      final p = ok(
        'CORNER STORE\nReceipt\nTea     4.20\nMilk     8.80\n'
        'Subtotal     13.00\nTotal     18.00\nCash     20.00\nChange     7.00',
      );
      expect(p.amount, Money.fromRupees(13));
    });

    test('a decimal comma', () {
      final p = ok(
        'CAFE LUMIERE\n08.12.2026     12:31\nEau     1,50\n'
        'TOTAL EUR     18,40\ndont TVA 10%     1,67',
      );
      expect(p.amount, Money.fromRupees(18.40));
      expect(p.merchant, 'CAFE LUMIERE');
    });
  });

  test('a failed payment is never added', () {
    expect(
      rejected(
        'Payment failed\n₹480\nTo Metro Mart\n'
        'Any amount debited will be refunded within 3 days',
      ),
      RejectReason.declined,
    );
  });

  group('rejections — never invent a transaction from noise', () {
    test('no text recognised at all', () {
      expect(rejected(''), RejectReason.notATransaction);
      expect(rejected('   \n  \n'), RejectReason.notATransaction);
    });

    test('an amount with no debit/credit/received language', () {
      expect(
        rejected('₹500\nRandom Screenshot Text\nNo Recognisable Verb Here'),
        RejectReason.noDirection,
      );
    });

    test('direction language but no amount anywhere', () {
      expect(
        rejected('Payment Successful\nThank you for using our app'),
        RejectReason.noAmount,
      );
    });
  });
}
