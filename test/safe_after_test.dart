import 'package:finance_tracker/domain/calc.dart';
import 'package:flutter_test/flutter_test.dart';

SafeToSpend _s({required int cash, int due = 0, int days = 10}) => SafeToSpend(
      cashNow: cash,
      dueBeforePayday: due,
      days: days,
      payday: DateTime(2026, 12, 31),
      paydayName: 'Salary',
      lowestAhead: 1 << 40,
      lowestMonth: '2026-12',
      lowestFirstDay: 1,
      lowestLastDay: 7,
    );

void main() {
  test('spending lowers the amount a day', () {
    final s = _s(cash: 1240000, days: 10); // ₱12,400 over 10 days
    final r = safeAfterSpending(s, 289500); // ₱2,895
    expect(r.short, 0);
    expect(r.perDay, 95050); // ₱950.50
  });

  test('spending more than the budget says how far short', () {
    final s = _s(cash: 100000, due: 50000, days: 5); // ₱500 free
    final r = safeAfterSpending(s, 80000);
    expect(r.perDay, 0);
    expect(r.short, 30000);
  });

  test('nothing typed keeps today\'s amount', () {
    final s = _s(cash: 300000, days: 3);
    expect(safeAfterSpending(s, 0).perDay, s.perDay);
  });
}
