import 'package:finance_tracker/domain/daily_result.dart';
import 'package:finance_tracker/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

Entry _e(EntryType type, int amount, String date, {int? incomeId}) => Entry(
      type: type,
      amount: amount,
      date: date,
      incomeId: incomeId,
      createdAt: '${date}T10:00:00',
    );

void main() {
  const salary = IncomeSource(id: 1, name: 'Salary', amount: 3100000, day: 15);
  const rent = Bill(id: 1, name: 'Rent', amount: 800000);
  const fund = Bill(id: 2, name: 'Emergency fund', amount: 200000, savings: true);
  const loan = Loan(
    id: 1,
    name: 'Phone',
    principal: 1200000,
    created: '2026-10-01',
    plan: LoanPlan.monthly,
    months: 12,
    startMonth: '2026-10',
  );

  MonthResult run(List<Entry> entries, DateTime today) => dailyResults(
        month: '2026-12',
        today: today,
        entries: entries,
        incomes: const <IncomeSource>[salary],
        bills: const <Bill>[rent, fund],
        loans: const <Loan>[loan],
      );

  test('each day earns its share; bills and loans spread too', () {
    final r = run(const <Entry>[], DateTime(2026, 12, 23));
    expect(r.days.length, 23);
    expect(r.incomeMonthly, 3100000);
    // Rent ₱8,000 + phone ₱1,000; savings not counted.
    expect(r.fixedMonthly, 900000);
    expect(r.days.first.earned, 100000);
    expect(r.days.first.fixed, 29032);
    expect(r.days.first.net, 100000 - 29032);
  });

  test('spending comes off on its day; the salary itself is not extra', () {
    final r = run(<Entry>[
      _e(EntryType.daily, 28900, '2026-12-23'),
      _e(EntryType.oneTime, 150000, '2026-12-20'),
      _e(EntryType.income, 1550000, '2026-12-15', incomeId: 1),
      _e(EntryType.income, 50000, '2026-12-10'),
      _e(EntryType.bill, 800000, '2026-12-05'),
    ], DateTime(2026, 12, 23));
    expect(r.last!.spent, 28900);
    expect(r.days[19].spent, 150000);
    expect(r.days[14].extra, 0);
    expect(r.days[9].extra, 50000);
    // A bill payment is already in the daily share, not spending.
    expect(r.days[4].spent, 0);
    expect(r.days[19].net, lessThan(0));
    expect(r.plusDays + r.minusDays, 23);
  });

  test('shares add up to the month exactly', () {
    final r = run(const <Entry>[], DateTime(2027, 1, 5));
    expect(r.days.length, 31);
    expect(r.days.fold<int>(0, (s, d) => s + d.earned), 3100000);
    expect(r.days.fold<int>(0, (s, d) => s + d.fixed), 900000);
  });

  test('a month not started yet has no days', () {
    expect(run(const <Entry>[], DateTime(2026, 11, 30)).days, isEmpty);
  });

  test('a paid-off loan is not a fixed cost', () {
    final r = run(<Entry>[
      Entry(
        type: EntryType.loanPayment,
        amount: 1200000,
        date: '2026-11-01',
        loanId: 1,
        createdAt: '2026-11-01T09:00:00',
      ),
    ], DateTime(2026, 12, 23));
    expect(r.fixedMonthly, 800000);
  });

  group('spreadOverDays', () {
    test('even split since the last count, adding up exactly', () {
      final s = spreadOverDays(
          163000, DateTime(2026, 12, 21), DateTime(2026, 12, 23));
      expect(s.map((x) => x.$1.day), <int>[21, 22, 23]);
      expect(s.fold<int>(0, (t, x) => t + x.$2), 163000);
    });
    test('same day: one entry; at most 14 days', () {
      expect(spreadOverDays(500, DateTime(2026, 12, 23), DateTime(2026, 12, 23))
          .length, 1);
      final long = spreadOverDays(
          140000, DateTime(2026, 10, 1), DateTime(2026, 12, 23));
      expect(long.length, 14);
      expect(long.last.$1, DateTime(2026, 12, 23));
    });
  });
}
