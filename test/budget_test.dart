import 'package:finance_tracker/domain/budget.dart';
import 'package:finance_tracker/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

// Made-up amounts.

int _id = 1;

Entry e(EntryType type, int amount, String date) => Entry(
      id: _id++,
      type: type,
      amount: amount,
      date: date,
      createdAt: '${date}T08:00:00.000',
    );

void main() {
  final entries = <Entry>[
    e(EntryType.daily, 150000, '2026-12-02'),
    e(EntryType.oneTime, 170000, '2026-12-10'),
    e(EntryType.bill, 50000, '2026-12-05'),
    e(EntryType.loanPayment, 300000, '2026-12-05'),
    e(EntryType.transfer, 100000, '2026-12-06'),
    e(EntryType.daily, 742000, '2026-11-15'),
    e(EntryType.daily, 838000, '2026-10-15'),
  ];

  test('only daily and one-time count', () {
    expect(everydaySpentIn(entries, '2026-12'), 320000);
  });

  test('left, per day and days left this month', () {
    final b = budgetStatus(
      entries: entries,
      month: '2026-12',
      budget: 800000,
      today: DateTime(2026, 12, 20),
    );
    expect(b.left, 480000);
    expect(b.daysLeft, 12);
    expect(b.perDay, 40000);
    expect(b.over, isFalse);
    expect(b.nearly, isFalse);
    expect(b.used, closeTo(0.4, 0.001));
  });

  test('nearly at 80%, over past it', () {
    final near = BudgetStatus(budget: 100000, spent: 80000, daysLeft: 5);
    expect(near.nearly, isTrue);
    final over = BudgetStatus(budget: 100000, spent: 106500, daysLeft: 5);
    expect(over.over, isTrue);
    expect(over.nearly, isFalse);
    expect(over.overBy, 6500);
    expect(over.perDay, 0);
    expect(over.used, 1);
  });

  test('a past month has no days left', () {
    final b = budgetStatus(
      entries: entries,
      month: '2026-11',
      budget: 800000,
      today: DateTime(2026, 12, 20),
    );
    expect(b.daysLeft, 0);
    expect(b.spent, 742000);
  });

  test('hints: last month and the average of months with spending', () {
    final h = budgetHints(entries, DateTime(2026, 12, 20));
    expect(h.lastMonth, 742000);
    expect(h.average, (742000 + 838000) ~/ 2);
  });

  test('kept in round-trips; old rows are empty', () {
    const fund = Bill(
        id: 2,
        name: 'Emergency fund',
        amount: 100000,
        savings: true,
        keptIn: 'GoTyme');
    expect(Bill.fromMap(fund.toMap()).keptIn, 'GoTyme');
    final old = fund.toMap()..remove('kept_in');
    expect(Bill.fromMap(old).keptIn, '');
    expect(fund.copyWith(name: 'X').keptIn, 'GoTyme');
  });
}
