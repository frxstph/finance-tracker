/// The daily result: was today a plus day or a minus day? Like a small
/// business, each day earns its share of your monthly income and carries
/// its share of the month's bills and loan payments; what you spent that
/// day comes off, and extra money (a sideline) counts on the day it came.
/// Pure Dart, unit tested.
library;

import 'bill_schedule.dart';
import 'dates.dart';
import 'models.dart';
import 'summary.dart';

/// One day's result.
class DayResult {
  const DayResult({
    required this.day,
    required this.earned,
    required this.extra,
    required this.fixed,
    required this.spent,
  });

  final DateTime day;

  /// This day's share of the monthly income.
  final int earned;

  /// Money that came in this day outside the monthly income.
  final int extra;

  /// This day's share of the month's bills and loan payments.
  final int fixed;

  /// Everyday spending (daily and one-time) on this day.
  final int spent;

  int get net => earned + extra - fixed - spent;
}

/// A month of daily results, up to today.
class MonthResult {
  const MonthResult({
    required this.month,
    required this.days,
    required this.incomeMonthly,
    required this.fixedMonthly,
    required this.daysInMonth,
  });

  /// "yyyy-MM".
  final String month;

  /// Day 1 up to today (the whole month once it's over; none before it).
  final List<DayResult> days;

  /// Monthly income spread over the days, and the bills and loans.
  final int incomeMonthly;
  final int fixedMonthly;
  final int daysInMonth;

  int get total => days.fold<int>(0, (s, d) => s + d.net);
  int get plusDays => days.where((d) => d.net >= 0).length;
  int get minusDays => days.length - plusDays;

  /// Today's result (the last day shown), or null.
  DayResult? get last => days.isEmpty ? null : days.last;
}

/// Day i of n's share of [total], so the shares add up to it exactly.
int _share(int total, int i, int n) =>
    (total * (i + 1)) ~/ n - (total * i) ~/ n;

/// Bills (not savings) due in [month] plus the monthly installment of each
/// loan still being paid.
int fixedCostsIn(
  String month,
  List<Bill> bills,
  List<Loan> loans,
  Iterable<Entry> entries,
) {
  var total = 0;
  for (final b in bills) {
    if (!b.active || b.savings) continue;
    total += b.amount * billDueCount(b, month);
  }
  final paid = loanPaymentTotals(entries);
  for (final l in loans) {
    if (l.id == null) continue;
    final elapsed = monthsBetween(l.startMonth, month);
    if (elapsed < 0 || elapsed >= l.paymentCount) continue;
    if (loanBalance(l, paid) <= 0) continue;
    total += l.installment;
  }
  return total;
}

/// The daily results for [month] ("yyyy-MM") up to [today].
MonthResult dailyResults({
  required String month,
  required DateTime today,
  required Iterable<Entry> entries,
  required List<IncomeSource> incomes,
  required List<Bill> bills,
  required List<Loan> loans,
}) {
  final start = parseMonthKey(month);
  final n = daysInMonth(start.year, start.month);
  final income = incomes
      .where((i) => i.active)
      .fold<int>(0, (s, i) => s + i.amount);
  final fixed = fixedCostsIn(month, bills, loans, entries);

  final todayMonth = monthKey(today);
  final shown = todayMonth.compareTo(month) > 0
      ? n
      : todayMonth == month
          ? today.day
          : 0;

  final spent = <int, int>{};
  final extra = <int, int>{};
  for (final e in entries) {
    if (!e.date.startsWith(month)) continue;
    final d = int.tryParse(e.date.substring(8, 10));
    if (d == null) continue;
    if (e.type == EntryType.daily || e.type == EntryType.oneTime) {
      spent[d] = (spent[d] ?? 0) + e.amount;
    } else if (e.type == EntryType.income && e.incomeId == null) {
      extra[d] = (extra[d] ?? 0) + e.amount;
    }
  }
  return MonthResult(
    month: month,
    incomeMonthly: income,
    fixedMonthly: fixed,
    daysInMonth: n,
    days: <DayResult>[
      for (var i = 0; i < shown; i++)
        DayResult(
          day: DateTime(start.year, start.month, i + 1),
          earned: _share(income, i, n),
          extra: extra[i + 1] ?? 0,
          fixed: _share(fixed, i, n),
          spent: spent[i + 1] ?? 0,
        ),
    ],
  );
}

/// Counting money instead of logging: what each account went down by is
/// spread evenly over the days since the last count ([from] to [to],
/// both included, at most 14 days). Returns (date, amount) pairs that add
/// up to [amount] exactly.
List<(DateTime, int)> spreadOverDays(int amount, DateTime from, DateTime to) {
  final a = DateTime(from.year, from.month, from.day);
  final b = DateTime(to.year, to.month, to.day);
  var n = b.difference(a).inDays + 1;
  if (n < 1) n = 1;
  if (n > 14) n = 14;
  final first = b.subtract(Duration(days: n - 1));
  return <(DateTime, int)>[
    for (var i = 0; i < n; i++)
      (DateTime(first.year, first.month, first.day + i), _share(amount, i, n)),
  ];
}
