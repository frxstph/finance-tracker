import 'package:finance_tracker/domain/models.dart';
import 'package:finance_tracker/domain/paid_off.dart';
import 'package:finance_tracker/domain/spending.dart';
import 'package:finance_tracker/domain/summary.dart';
import 'package:flutter_test/flutter_test.dart';

// Made-up amounts.

int _nextId = 1;

Entry e(EntryType type, int amount, String date, {int? billId, int? loanId}) {
  return Entry(
    id: _nextId++,
    type: type,
    amount: amount,
    date: date,
    billId: billId,
    loanId: loanId,
    createdAt: '${date}T08:00:00.000',
  );
}

const Bill water = Bill(id: 1, name: 'Water', amount: 50000);
const Bill fund =
    Bill(id: 2, name: 'Emergency fund', amount: 100000, savings: true);
const Bill oldFund = Bill(
    id: 3, name: 'Old fund', amount: 20000, savings: true, active: false);

void main() {
  group('Bill savings flag', () {
    test('round-trips through toMap and fromMap', () {
      expect(Bill.fromMap(fund.toMap()).savings, isTrue);
      expect(Bill.fromMap(water.toMap()).savings, isFalse);
    });

    test('rows from before savings read as bills', () {
      final map = water.toMap()..remove('savings');
      expect(Bill.fromMap(map).savings, isFalse);
    });

    test('copyWith moves a bill to savings and keeps the rest', () {
      final moved = water.copyWith(savings: true);
      expect(moved.savings, isTrue);
      expect(moved.id, water.id);
      expect(moved.amount, water.amount);
      expect(moved.copyWith(name: 'X').savings, isTrue);
    });
  });

  group('Summary with savings', () {
    final entries = <Entry>[
      e(EntryType.income, 400000, '2026-12-01'),
      e(EntryType.bill, 50000, '2026-12-02', billId: water.id),
      e(EntryType.bill, 100000, '2026-12-03', billId: fund.id),
      e(EntryType.daily, 15000, '2026-12-03'),
    ];

    test('set aside leaves cash but is counted apart from bills', () {
      final s = computeSummary(
        month: '2026-12',
        entries: entries,
        bills: const <Bill>[water, fund],
        loans: const <Loan>[],
      );
      expect(s.saved, 100000);
      expect(s.billsPaid, 50000);
      expect(s.cash, 400000 - 50000 - 100000 - 15000);
      expect(s.billsLeft, isEmpty);
    });

    test('bills and savings left are split', () {
      final s = computeSummary(
        month: '2027-01',
        entries: entries,
        bills: const <Bill>[water, fund, oldFund],
        loans: const <Loan>[],
      );
      expect(s.payBillsLeft.map((st) => st.bill.id), <int>[1]);
      expect(s.savingsLeft.map((st) => st.bill.id), <int>[2]);
      expect(s.payBillsLeftAmount, 50000);
      expect(s.savingsLeftAmount, 100000);
      // Safe to spend and Left to pay still keep savings aside.
      expect(s.billsLeftAmount, 150000);
    });

    test('saved so far adds up every month, archived savings too', () {
      final all = <Entry>[
        ...entries,
        e(EntryType.bill, 100000, '2026-11-03', billId: fund.id),
        e(EntryType.bill, 20000, '2026-10-03', billId: oldFund.id),
      ];
      final totals = savedSoFar(all, const <Bill>[water, fund, oldFund]);
      expect(totals[fund.id], 200000);
      expect(totals[oldFund.id], 20000);
      expect(totals.containsKey(water.id), isFalse);
    });

    test('savings entries are not spending', () {
      final ids = savingsBillIds(const <Bill>[water, fund]);
      final spending = <Entry>[
        for (final x in entries)
          if (!isSavingsEntry(x, ids)) x,
      ];
      final t = totalsBetween(
          spending, DateTime(2026, 12, 1), DateTime(2026, 12, 31));
      expect(t.billsLoans, 50000);
      expect(t.everyday, 15000);
    });
  });

  group('Paid off loans', () {
    const a = Loan(
        id: 10,
        name: 'Phone',
        principal: 300000,
        created: '2026-01-05',
        startMonth: '2026-01');
    const b = Loan(
        id: 11,
        name: 'GLoan',
        principal: 100000,
        created: '2026-05-01',
        startMonth: '2026-05');
    const c = Loan(
        id: 12,
        name: 'Joint loan',
        principal: 500000,
        created: '2026-06-01',
        startMonth: '2026-06');

    final payments = <Entry>[
      e(EntryType.loanPayment, 150000, '2026-02-05', loanId: a.id),
      e(EntryType.loanPayment, 150000, '2026-08-05', loanId: a.id),
      e(EntryType.loanPayment, 100000, '2026-11-20', loanId: b.id),
      e(EntryType.loanPayment, 100000, '2026-11-20', loanId: c.id),
    ];

    test('loans with nothing left move to paid off, newest first', () {
      final split = splitPaidOff(const <Loan>[a, b, c], payments);
      expect(split.open.map((l) => l.id), <int>[12]);
      expect(split.paidOff.map((p) => p.loan.id), <int>[11, 10]);
      expect(split.paidOff.first.finishedMonth, '2026-11');
      expect(split.paidOff.last.finishedMonth, '2026-08');
      expect(split.paidOffTotal, 400000);
    });

    test('no payments means nothing is paid off', () {
      final split = splitPaidOff(const <Loan>[a, b], const <Entry>[]);
      expect(split.open.length, 2);
      expect(split.paidOff, isEmpty);
    });
  });
}
