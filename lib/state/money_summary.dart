import 'package:intl/intl.dart';

import '../domain/dates.dart';
import '../domain/money.dart';
import '../domain/statements.dart';
import 'app_state.dart';

/// A plain-text snapshot of where your money stands, written to paste into
/// an AI chat so it knows your situation: cash per account, Safe to spend,
/// what's due, income, loans, people, this month so far and the budget.
/// Always real amounts (the copy button asks for the PIN when hidden).
String moneySummaryText(AppState state, {String? bookName, DateTime? now}) {
  final today = now ?? DateTime.now();
  final day = DateFormat('EEE d MMM yyyy');
  final short = DateFormat('d MMM');
  final p = formatPeso;
  final out = StringBuffer();
  void line([String s = '']) => out.writeln(s);

  line('My finances as of ${day.format(today)}'
      '${bookName == null ? '' : ' (book: $bookName)'}.');
  line('From my Finance Tracker app. Amounts in Philippine pesos.');

  // Right now.
  final s = state.safeToSpendNow;
  line();
  line('RIGHT NOW');
  final cash = <String>[
    'Cash ${p(state.balanceOf(null))}',
    for (final a in state.accounts)
      if (a.id != null) '${a.name} ${p(state.balanceOf(a.id))}',
  ];
  line('- Money on hand: ${p(state.accountsTotal)} (${cash.join(', ')})');
  if (state.savingsTotal > 0) {
    line('- Savings set aside: ${p(state.savingsTotal)}');
  }
  final payday = s.paydayName == null
      ? 'end of month ${short.format(s.payday)}'
      : '${s.paydayName} on ${short.format(s.payday)}';
  if (s.short) {
    line('- Safe to spend: ${p(-s.budget)} SHORT before payday ($payday), '
        'even if every bill is paid on time');
  } else {
    line('- Safe to spend: ${p(s.perDay ~/ 100 * 100)} a day for '
        '${s.days} days until payday ($payday)');
  }
  line('- Due before payday: ${p(s.dueBeforePayday)}');
  final r = state.dailyResultFor(state.currentMonthKey);
  if (r.incomeMonthly > 0 && r.last != null) {
    String signed(int c) => c >= 0 ? '+${p(c)}' : p(c);
    line('- Daily result (each day earns 1/${r.daysInMonth} of monthly income '
        'minus its share of bills and loans and what was spent): today '
        '${signed(r.last!.net)}, this month so far ${signed(r.total)} '
        '(${r.plusDays} plus days, ${r.minusDays} minus days)');
  }
  line('- Net worth: ${p(state.netWorth)} (money + savings + owed to me '
      '− loans − what I owe people)');
  final monthStart = DateTime(today.year, today.month);
  final statement = state.incomeStatementFor(
      dateKey(monthStart), dateKey(today));
  final biggest = statement.expenses.take(3).map((l) =>
      '${l.label} ${p(l.amount)}');
  line('- Income statement this month: income ${p(statement.totalIncome)}, '
      'expenses ${p(statement.totalExpenses)}, net income '
      '${p(statement.netIncome)}'
      '${biggest.isEmpty ? '' : ' (biggest: ${biggest.join(', ')})'}. '
      'Loan payments are not counted as expenses.'
      '${statement.itemsOnLoan.isEmpty ? '' : ' ${itemsOnLoanNote(statement, p)}'}');

  // Coming up.
  final dues = <String>[
    for (final d in state.upcomingDues)
      if (!d.date.isBefore(DateTime(today.year, today.month, today.day)))
        '${d.label} ${p(d.amount)} on ${short.format(d.date)}',
  ];
  if (dues.isNotEmpty) {
    line();
    line('COMING UP (bills and loan payments)');
    for (final d in dues.take(12)) {
      line('- $d');
    }
  }

  // Income.
  final incomes = state.activeIncomes;
  if (incomes.isNotEmpty) {
    line();
    line('MONTHLY INCOME');
    for (final i in incomes) {
      line('- ${i.name}: ${p(i.amount)} on day ${i.day} of the month');
    }
  }

  // Monthly bills.
  final bills = state.bills;
  if (bills.isNotEmpty) {
    line();
    line('REGULAR BILLS AND SAVINGS');
    for (final b in bills.take(20)) {
      line('- ${b.name}: ${p(b.amount)} ${b.frequency.per}');
    }
  }

  // Loans.
  final loans = <String>[
    for (final l in state.loans)
      if (state.loanBalanceOf(l) > 0)
        '${l.name}: ${p(state.loanBalanceOf(l))} left'
            '${l.dueDay == null ? '' : ', due on day ${l.dueDay}'}',
  ];
  if (loans.isNotEmpty) {
    line();
    line('LOANS (total ${p(state.loansOwed)})');
    for (final l in loans) {
      line('- $l');
    }
  }

  // People.
  final iOwe = state.openDebts(toMe: false);
  final toMe = state.openDebts(toMe: true);
  if (iOwe.isNotEmpty || toMe.isNotEmpty) {
    line();
    line('PEOPLE');
    for (final d in iOwe) {
      line('- I owe ${d.name} ${p(state.debtLeftOf(d))}');
    }
    for (final d in toMe) {
      line('- ${d.name} owes me ${p(state.debtLeftOf(d))}');
    }
  }

  // This month.
  final m = state.summary;
  line();
  line('MONTH SHOWN IN THE APP (${m.month})');
  line('- Income received: ${p(m.income)}');
  line('- Everyday spending (daily and one-time): ${p(m.spent)}');
  line('- Bills paid: ${p(m.billsPaid)}; loan payments: ${p(m.loanPaid)}; '
      'saved: ${p(m.saved)}');
  line('- Still to pay this month: ${p(m.leftToPayAmount)}');
  final budget = state.budgetNow;
  if (budget != null) {
    line('- Everyday budget: ${p(budget.spent)} of ${p(budget.budget)} '
        'used, ${budget.daysLeft} days left');
  }

  line();
  line('Please use this as context for my questions about my money.');
  return out.toString().trimRight();
}
