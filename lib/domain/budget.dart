/// The everyday budget: one monthly amount for daily and one-time
/// spending. Bills, loans and savings have their own plan, so they are not
/// in it.
library;

import 'dates.dart';
import 'models.dart';
import 'spending.dart';

/// Daily and one-time spending dated in [month] ("yyyy-MM").
int everydaySpentIn(Iterable<Entry> entries, String month) {
  var total = 0;
  for (final e in entries) {
    if (!isEveryday(e.type)) continue;
    if (e.date.length < 7 || e.date.substring(0, 7) != month) continue;
    total += e.amount;
  }
  return total;
}

/// How the budget stands in one month.
class BudgetStatus {
  const BudgetStatus({
    required this.budget,
    required this.spent,
    required this.daysLeft,
  });

  /// The monthly amount, in centavos.
  final int budget;

  /// Daily and one-time spending so far this month.
  final int spent;

  /// Days left in the month, today included (0 for a past month).
  final int daysLeft;

  int get left => budget - spent;
  bool get over => spent > budget;
  int get overBy => over ? spent - budget : 0;

  /// 80% or more used, not over yet.
  bool get nearly => !over && budget > 0 && spent * 5 >= budget * 4;

  /// Spent ÷ budget, 0 to 1 (capped).
  double get used {
    if (budget <= 0) return 0;
    final u = spent / budget;
    return u > 1 ? 1 : u;
  }

  /// What can go each remaining day to stay inside it, whole pesos down.
  int get perDay {
    if (left <= 0 || daysLeft <= 0) return 0;
    return (left ~/ daysLeft) ~/ 100 * 100;
  }
}

BudgetStatus budgetStatus({
  required Iterable<Entry> entries,
  required String month,
  required int budget,
  required DateTime today,
}) {
  final todayMonth = monthKey(today);
  final int daysLeft;
  if (month == todayMonth) {
    final last = DateTime(today.year, today.month + 1, 0).day;
    daysLeft = last - today.day + 1;
  } else if (month.compareTo(todayMonth) > 0) {
    final y = int.parse(month.substring(0, 4));
    final m = int.parse(month.substring(5, 7));
    daysLeft = DateTime(y, m + 1, 0).day;
  } else {
    daysLeft = 0;
  }
  return BudgetStatus(
    budget: budget,
    spent: everydaySpentIn(entries, month),
    daysLeft: daysLeft,
  );
}

/// To help pick a budget: last month's daily and one-time spending, and the
/// average of the three months before this one (months with no spending
/// left out, so a new user's empty months don't pull it down).
({int lastMonth, int average}) budgetHints(
    Iterable<Entry> entries, DateTime today) {
  final months = <String>[
    for (var i = 1; i <= 3; i++) monthKey(DateTime(today.year, today.month - i)),
  ];
  final totals = <int>[for (final m in months) everydaySpentIn(entries, m)];
  final used = totals.where((t) => t > 0).toList();
  final average =
      used.isEmpty ? 0 : used.fold<int>(0, (s, t) => s + t) ~/ used.length;
  return (lastMonth: totals.first, average: average);
}
