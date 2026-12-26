import 'package:finance_tracker/domain/bulk_import.dart';
import 'package:finance_tracker/domain/models.dart';
import 'package:finance_tracker/domain/receipt_match.dart';
import 'package:finance_tracker/domain/receipt_parser.dart';
import 'package:finance_tracker/domain/receipt_transfer.dart';
import 'package:flutter_test/flutter_test.dart';

// Made-up receipts laid out like real bank and e-wallet screens.
const bankTransfer = <String>[
  'Transfer successful!',
  'Wednesday, Dec 23 2026; 04:07:05 PM (GMT +8)',
  'Confirmation No. R1635716281436',
  'Sent via BPI',
  'Transfer to',
  'GoTyme ★',
  'Maria Santos',
  '013585806697',
  'Transfer amount',
  'PHP 500.00',
  'Fee',
  'PHP 0.00',
  'Transfer from',
  'SAVINGS ACCOUNT',
  'xxxxxx2588',
  'Transfer service',
  'InstaPay',
];

const walletSend = <String>[
  'GCash',
  'Express Send',
  'Sent to',
  'JU•••N S.',
  '+63 917 *** 1234',
  'Amount 250.00',
  'Total Amount Sent ₱250.00',
  'Ref No. 1234 567 891011',
  'Dec 20, 2026 9:15 PM',
];

const storeReceipt = <String>[
  'MERCURY DRUG',
  'Malolos Branch',
  'Biogesic 500mg 1 x 45.50',
  'Vitamin C 1 x 344.00',
  'TOTAL 389.50',
  'Paid: GCash',
  '12/23/2026 10:41',
];

const accounts = <PayAccount>[
  PayAccount(id: 1, name: 'GCash'),
  PayAccount(id: 2, name: 'BPI'),
  PayAccount(id: 3, name: 'GoTyme'),
  PayAccount(id: 4, name: 'Maya'),
];

void main() {
  final today = DateTime(2026, 12, 23);

  test('bank transfer: who it went to and where', () {
    final t = findTransfer(bankTransfer)!;
    expect(t.recipient, 'Maria Santos');
    expect(t.recipientBank, isNotNull);
    expect(t.recipientBank!.toLowerCase(), contains('gotyme'));
  });

  test('wallet send with a hidden name', () {
    final t = findTransfer(walletSend)!;
    expect(t.recipient, 'JU…N S.');
  });

  test('a store receipt is not a transfer', () {
    expect(findTransfer(storeReceipt), isNull);
  });

  test('the guess takes the person as its name', () {
    final g = parseReceipt(bankTransfer, today: today);
    expect(g.isPersonTransfer, isTrue);
    expect(g.store, 'Maria Santos');
    expect(g.amount, 50000);
  });

  test('From: the account on the "via / paid" line', () {
    final a = matchAccount(bankTransfer, accounts,
        transfer: findTransfer(bankTransfer));
    expect(a?.id, 2);
    expect(a?.hint, 'Sent via BPI');
    expect(matchAccount(storeReceipt, accounts)?.id, 1);
    expect(matchAccount(storeReceipt, accounts)?.hint, 'Paid: GCash');
  });

  test('From: the receiving bank is never the source', () {
    final lines = <String>['Transfer to', 'GoTyme', 'Maria Santos', 'PHP 100'];
    expect(
        matchAccount(lines, accounts, transfer: findTransfer(lines)), isNull);
  });

  test('From: one account named once anywhere', () {
    expect(matchAccount(<String>['Maya', 'Payment successful', '₱99'],
            accounts)?.id,
        4);
  });

  test('To: the receiving bank when it is one of yours', () {
    expect(matchToAccount(findTransfer(bankTransfer), accounts), 3);
  });

  test('a bank name on the receipt no longer matches a bill with that name',
      () {
    final g = parseReceipt(bankTransfer, today: today);
    final m = matchPayment(g, const <PaymentCandidate>[
      PaymentCandidate.bill(id: 9, name: 'BPI', expected: 0),
    ]);
    expect(m, isNull);
  });

  test('a real bill payment still matches', () {
    final g = parseReceipt(<String>[
      'Pay Bills',
      'Biller: Meralco',
      'Amount 2,450.00',
      'Paid with GCash',
      'Dec 21, 2026',
    ], today: today);
    final m = matchPayment(g, const <PaymentCandidate>[
      PaymentCandidate.bill(id: 5, name: 'Meralco', expected: 245000),
      PaymentCandidate.bill(id: 6, name: 'GCash', expected: 0),
    ]);
    expect(m?.billId, 5);
  });

  test('a transfer to a person waits until you say what it was', () {
    final g = parseReceipt(bankTransfer, today: today);
    final d = ImportDraft(photoPath: 'x.jpg', guess: g);
    expect(d.typeLabel, 'Transfer · say what it was');
    expect(reviewDrafts(<ImportDraft>[d], const <Entry>[], today).single.status,
        ImportStatus.needsFix);
    d.kind = TransferKind.lent;
    expect(d.typeLabel, 'Lent to Maria');
    expect(reviewDrafts(<ImportDraft>[d], const <Entry>[], today).single.status,
        isNot(ImportStatus.needsFix));
    d.kind = TransferKind.paidBack;
    expect(reviewDrafts(<ImportDraft>[d], const <Entry>[], today).single.reason,
        'Pick who you paid back');
    d.debtId = 3;
    expect(d.typeLabel, 'Paid Maria back');
    expect(d.isPlainEntry, isFalse);
    expect(reviewDrafts(<ImportDraft>[d], const <Entry>[], today).single.status,
        isNot(ImportStatus.needsFix));
  });

  test('paying a loan back is saved as a payment on that loan', () {
    final g = parseReceipt(bankTransfer, today: today);
    final d = ImportDraft(photoPath: 'x.jpg', guess: g)
      ..kind = TransferKind.paidBack
      ..paidLoanId = 8;
    expect(reviewDrafts(<ImportDraft>[d], const <Entry>[], today).single.status,
        isNot(ImportStatus.needsFix));
    expect(d.isPlainEntry, isTrue);
    expect(d.entryType, EntryType.loanPayment);
    expect(d.loanId, 8);
    expect(d.billId, isNull);
    // Changed to a spend: no longer tied to the loan.
    d.kind = TransferKind.spend;
    expect(d.entryType, EntryType.oneTime);
    expect(d.loanId, isNull);
  });

  test('whose loan it is, by first name', () {
    expect(samePerson('Maria', 'Maria Santos'), isTrue);
    expect(samePerson('Loan from Maria', 'MARIA S.'), isTrue);
    expect(samePerson('Maria’s loan', 'Maria Santos'), isTrue);
    expect(samePerson('Mariano', 'Maria Santos'), isFalse);
    expect(samePerson('Sample bank loan', 'Maria Santos'), isFalse);
    expect(samePerson('Juan', 'JU…N S.'), isFalse);
    expect(samePerson('Maria', ''), isFalse);
  });
}
