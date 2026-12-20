import 'package:finance_tracker/domain/accounts.dart';
import 'package:finance_tracker/domain/models.dart';
import 'package:finance_tracker/domain/summary.dart';
import 'package:flutter_test/flutter_test.dart';

// Made-up amounts.

int _id = 1;

Entry e(
  EntryType type,
  int amount,
  String date, {
  int? account,
  int? to,
  int? billId,
  bool owed = false,
}) =>
    Entry(
      id: _id++,
      type: type,
      amount: amount,
      date: date,
      accountId: account,
      toAccountId: to,
      billId: billId,
      owed: owed,
      createdAt: '${date}T08:00:00.000',
    );

const int gcash = 5;
const int wise = 6;
const Bill fund =
    Bill(id: 2, name: 'Emergency fund', amount: 100000, savings: true);
const Bill water = Bill(id: 1, name: 'Water', amount: 50000);

void main() {
  group('Account balances', () {
    final entries = <Entry>[
      e(EntryType.income, 3200000, '2026-12-01', account: wise),
      e(EntryType.income, 400000, '2026-12-01'),
      e(EntryType.daily, 15000, '2026-12-02'),
      e(EntryType.transfer, 100000, '2026-12-03', account: null, to: gcash),
      e(EntryType.daily, 20000, '2026-12-04', account: gcash),
      e(EntryType.transfer, 640000, '2026-12-05', account: wise, to: null),
    ];

    test('entries with no account are Cash; transfers move money', () {
      final b = accountBalances(entries);
      expect(b[cashKey], 400000 - 15000 - 100000 + 640000);
      expect(b[gcash], 100000 - 20000);
      expect(b[wise], 3200000 - 640000);
    });

    test('balances add up to the app cash; transfers change no total', () {
      final b = accountBalances(entries);
      final total = b.values.fold<int>(0, (s, v) => s + v);
      final cash = entries.fold<int>(0, (s, x) => s + signedAmount(x));
      expect(total, cash);
      expect(signedAmount(entries[3]), 0);
    });

    test('future entries wait until their day', () {
      final b = accountBalances(<Entry>[
        ...entries,
        e(EntryType.daily, 50000, '2026-12-25', account: gcash),
      ], upToDate: '2026-12-20');
      expect(b[gcash], 80000);
    });
  });

  group('Savings funds', () {
    final entries = <Entry>[
      e(EntryType.bill, 100000, '2026-10-30', billId: fund.id),
      e(EntryType.bill, 100000, '2026-11-30', billId: fund.id),
      e(EntryType.bill, 50000, '2026-12-02', billId: water.id),
      e(EntryType.savingsTake, 80000, '2026-12-12',
          billId: fund.id, owed: true),
      e(EntryType.savingsBack, 30000, '2026-12-18', billId: fund.id),
    ];

    test('take lowers the fund, put back raises it, owed tracks', () {
      final f = fundBalances(entries, const <Bill>[water, fund])[fund.id]!;
      expect(f.setAside, 200000);
      expect(f.balance, 200000 - 80000 + 30000);
      expect(f.owed, 50000);
    });

    test('taken without putting back is not owed', () {
      final f = fundBalances(<Entry>[
        e(EntryType.bill, 100000, '2026-11-30', billId: fund.id),
        e(EntryType.savingsTake, 40000, '2026-12-12', billId: fund.id),
      ], const <Bill>[fund])[fund.id]!;
      expect(f.balance, 60000);
      expect(f.owed, 0);
    });

    test('taking from savings raises cash; putting back lowers it', () {
      final s = computeSummary(
        month: '2026-12',
        entries: entries,
        bills: const <Bill>[water, fund],
        loans: const <Loan>[],
      );
      expect(s.fromSavings, 80000 - 30000);
      expect(s.monthChange, -50000 + 50000);
      // Not spending and not set aside this month.
      expect(s.saved, 0);
      expect(s.spent, 50000);
    });

    test('a savings move is not a bill payment', () {
      final s = computeSummary(
        month: '2026-12',
        entries: entries,
        bills: const <Bill>[water, fund],
        loans: const <Loan>[],
      );
      expect(s.savingsLeft.map((st) => st.bill.id), <int>[2]);
    });
  });

  group('Dollars', () {
    test('convert both ways at the rate', () {
      expect(toPesoCentavos(50000, 6400), 3200000);
      expect(toUsdCents(480000, 6400), 7500);
      expect(toUsdCents(100, 0), 0);
    });

    test('formatUsd', () {
      expect(formatUsd(7500), r'$75.00');
      expect(formatUsd(123456789), r'$1,234,567.89');
      expect(formatUsd(-350), r'−$3.50');
    });
  });

  group('Stored fields', () {
    test('entry round-trips its account, dollars and owed', () {
      final x = e(EntryType.savingsTake, 100, '2026-12-01',
              account: gcash, billId: 2, owed: true)
          .copyWith(usdAmount: 7);
      final back = Entry.fromMap(x.toMap());
      expect(back.accountId, gcash);
      expect(back.usdAmount, 7);
      expect(back.owed, isTrue);
      expect(back.type, EntryType.savingsTake);
    });

    test('old rows read as Cash, pesos, not owed', () {
      final map = e(EntryType.daily, 100, '2026-12-01').toMap()
        ..remove('account_id')
        ..remove('to_account_id')
        ..remove('usd_amount')
        ..remove('owed');
      final back = Entry.fromMap(map);
      expect(back.accountId, isNull);
      expect(back.usdAmount, isNull);
      expect(back.owed, isFalse);
    });

    test('account usd flag round-trips; old rows are pesos', () {
      const a = PayAccount(id: 6, name: 'Wise', usd: true);
      expect(PayAccount.fromMap(a.toMap()).usd, isTrue);
      final old = a.toMap()..remove('usd');
      expect(PayAccount.fromMap(old).usd, isFalse);
    });

    test('new types are not picked in the type chips', () {
      expect(EntryType.transfer.userSelectable, isFalse);
      expect(EntryType.savingsTake.userSelectable, isFalse);
      expect(EntryType.savingsBack.userSelectable, isFalse);
      expect(EntryType.savingsTake.isMoneyIn, isTrue);
    });
  });
}
