/// The three financial statements for a period, the accounting way:
/// Income statement (income − expenses = net income; loan payments are
/// not expenses, they lower Loans payable; an item bought with a loan is
/// one, on the day you got it), Statement of cash flows (operating,
/// investing, financing, from beginning to end cash; buying an item with a
/// loan moves no cash, so it isn't in it) and Balance sheet (assets −
/// liabilities = net worth). Pure Dart, unit tested.
library;

import 'accounts.dart';
import 'categories.dart';
import 'debts.dart';
import 'models.dart';
import 'summary.dart';

/// One labelled amount. Negative = money out / a decrease.
class StatementLine {
  const StatementLine(this.label, this.amount);

  final String label;
  final int amount;
}

/// Label for spending with no category picked or guessed.
const String notSortedLabel = 'Not sorted';

/// Label for spending saved by Count my money.
const String countedLabel = 'Counted, not sorted';

/// The note Count my money gives its spending entries.
const String countedNote = 'Counted spending';

int _sum(Iterable<StatementLine> lines) =>
    lines.fold<int>(0, (s, l) => s + l.amount);

bool _inRange(Entry e, String from, String to) =>
    e.date.compareTo(from) >= 0 && e.date.compareTo(to) <= 0;

String _incomeLabel(String name) {
  final n = name.trim();
  return n.toLowerCase().endsWith('income') ? n : '$n income';
}

// ---------------------------------------------------------------- Income

class IncomeStatement {
  const IncomeStatement({
    required this.income,
    required this.expenses,
    this.itemsOnLoan = const <StatementLine>[],
  });

  /// By source ("Salary income"), then "Other income".
  final List<StatementLine> income;

  /// By category ("Food expense"), largest first; not sorted last. All
  /// positive amounts.
  final List<StatementLine> expenses;

  /// The part of [expenses] that was items bought with a loan, one line per
  /// loan ("Sample phone"). Already inside [expenses].
  final List<StatementLine> itemsOnLoan;

  int get totalIncome => _sum(income);
  int get totalExpenses => _sum(expenses);
  int get netIncome => totalIncome - totalExpenses;

  /// Share of income kept, 0–100 (null with no income).
  double? get savingsRate =>
      totalIncome <= 0 ? null : netIncome / totalIncome * 100;
}

/// "Includes Sample phone (₱12,000), bought with a loan."
String itemsOnLoanNote(IncomeStatement s, String Function(int) money) {
  final items = s.itemsOnLoan;
  if (items.isEmpty) return '';
  if (items.length == 1) {
    return 'Includes ${items.single.label} (${money(items.single.amount)}), '
        'bought with a loan.';
  }
  final total = items.fold<int>(0, (sum, i) => sum + i.amount);
  return 'Includes ${money(total)} of items bought with a loan: '
      '${items.map((i) => i.label).join(', ')}.';
}

/// The expense line [e] falls under, or null when it isn't an expense
/// (loan payments, savings, lending, transfers…).
String? expenseLabel(
  Entry e, {
  required Map<int, Bill> bills,
  Map<String, String> memory = const <String, String>{},
}) {
  switch (e.type) {
    case EntryType.daily:
    case EntryType.oneTime:
      final picked = ExpenseCategory.fromDb(e.category) ??
          guessCategory(e.note, memory);
      if (picked != null) return picked.accountName;
      return e.note == countedNote ? countedLabel : notSortedLabel;
    case EntryType.bill:
      final bill = e.billId == null ? null : bills[e.billId];
      if (bill != null && bill.savings) return null;
      final picked = ExpenseCategory.fromDb(e.category) ??
          guessCategory(bill?.name ?? e.note, memory) ??
          ExpenseCategory.misc;
      return picked.accountName;
    default:
      return null;
  }
}

IncomeStatement incomeStatement({
  required Iterable<Entry> entries,
  required List<Bill> bills,
  required List<IncomeSource> incomes,
  required String from,
  required String to,
  List<Loan> loans = const <Loan>[],
  Map<String, String> memory = const <String, String>{},
}) {
  final billById = <int, Bill>{
    for (final b in bills)
      if (b.id != null) b.id!: b,
  };
  final sourceName = <int, String>{
    for (final i in incomes)
      if (i.id != null) i.id!: i.name,
  };
  final income = <String, int>{};
  final expenses = <String, int>{};
  for (final e in entries) {
    if (!_inRange(e, from, to)) continue;
    if (e.type == EntryType.income) {
      final name = e.incomeId == null ? null : sourceName[e.incomeId];
      final label = name == null ? 'Other income' : _incomeLabel(name);
      income[label] = (income[label] ?? 0) + e.amount;
      continue;
    }
    final label = expenseLabel(e, bills: billById, memory: memory);
    if (label != null) expenses[label] = (expenses[label] ?? 0) + e.amount;
  }
  final items = <StatementLine>[];
  for (final l in loans) {
    if (!l.gotItem ||
        l.created.compareTo(from) < 0 ||
        l.created.compareTo(to) > 0) {
      continue;
    }
    final picked =
        ExpenseCategory.fromDb(l.category) ?? guessCategory(l.name, memory);
    final label = picked?.accountName ?? notSortedLabel;
    expenses[label] = (expenses[label] ?? 0) + l.principal;
    items.add(StatementLine(l.name, l.principal));
  }
  final incomeLines = income.entries
      .map((x) => StatementLine(x.key, x.value))
      .toList()
    ..sort((a, b) {
      if (a.label == 'Other income') return 1;
      if (b.label == 'Other income') return -1;
      return b.amount.compareTo(a.amount);
    });
  int rank(String l) => l == countedLabel ? 2 : (l == notSortedLabel ? 1 : 0);
  final expenseLines = expenses.entries
      .map((x) => StatementLine(x.key, x.value))
      .toList()
    ..sort((a, b) {
      final r = rank(a.label).compareTo(rank(b.label));
      return r != 0 ? r : b.amount.compareTo(a.amount);
    });
  return IncomeStatement(
      income: incomeLines, expenses: expenseLines, itemsOnLoan: items);
}

// -------------------------------------------------------------- Cash flow

class CashFlowStatement {
  const CashFlowStatement({
    required this.beginning,
    required this.operating,
    required this.investing,
    required this.financing,
    required this.end,
  });

  /// Cash and accounts at the start (savings funds not included).
  final int beginning;
  final List<StatementLine> operating;
  final List<StatementLine> investing;
  final List<StatementLine> financing;
  final int end;

  int get netOperating => _sum(operating);
  int get netInvesting => _sum(investing);
  int get netFinancing => _sum(financing);
  int get netChange => netOperating + netInvesting + netFinancing;
}

int _cashUpTo(Iterable<Entry> entries, String? upTo) =>
    accountBalances(entries, upToDate: upTo)
        .values
        .fold<int>(0, (s, v) => s + v);

String _dayBefore(String date) {
  final d = DateTime.parse(date).subtract(const Duration(days: 1));
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

CashFlowStatement cashFlowStatement({
  required Iterable<Entry> entries,
  required List<Bill> bills,
  required List<IncomeSource> incomes,
  required String from,
  required String to,
}) {
  final savings = savingsBillIds(bills);
  final sources = <int>{
    for (final i in incomes)
      if (i.id != null) i.id!,
  };
  // Every kind of entry lands on one line, so the lines always add up to
  // end − beginning (transfers between your own accounts net to zero).
  final buckets = <String, int>{};
  void add(String key, int v) => buckets[key] = (buckets[key] ?? 0) + v;
  for (final e in entries) {
    if (!_inRange(e, from, to)) continue;
    final v = signedAmount(e);
    switch (e.type) {
      case EntryType.income:
        add(e.incomeId != null && sources.contains(e.incomeId)
            ? 'op:Salary and regular income received'
            : 'op:Other income received', v);
      case EntryType.daily:
      case EntryType.oneTime:
        add('op:Expenses paid', v);
      case EntryType.bill:
        add(isSavingsEntry(e, savings)
            ? 'inv:Set aside to savings'
            : 'op:Expenses paid', v);
      case EntryType.adjustIn:
      case EntryType.adjustOut:
        add('op:Corrections (counted)', v);
      case EntryType.savingsTake:
        add('inv:Taken from savings', v);
      case EntryType.savingsBack:
        add('inv:Put back to savings', v);
      case EntryType.lent:
        add('inv:Lent to others', v);
      case EntryType.collected:
        add('inv:Collected from others', v);
      case EntryType.loanPayment:
        add('fin:Loan payments', v);
      case EntryType.loanReceived:
        add('fin:Loans received', v);
      case EntryType.borrowed:
        add('fin:Borrowed from people', v);
      case EntryType.repaid:
        add('fin:Paid back to people', v);
      case EntryType.transfer:
        break;
    }
  }
  List<StatementLine> part(String prefix, List<String> order) => <StatementLine>[
        for (final name in order)
          if ((buckets['$prefix:$name'] ?? 0) != 0)
            StatementLine(name, buckets['$prefix:$name']!),
      ];
  return CashFlowStatement(
    beginning: _cashUpTo(entries, _dayBefore(from)),
    operating: part('op', <String>[
      'Salary and regular income received',
      'Other income received',
      'Expenses paid',
      'Corrections (counted)',
    ]),
    investing: part('inv', <String>[
      'Set aside to savings',
      'Taken from savings',
      'Put back to savings',
      'Lent to others',
      'Collected from others',
    ]),
    financing: part('fin', <String>[
      'Loans received',
      'Loan payments',
      'Borrowed from people',
      'Paid back to people',
    ]),
    end: _cashUpTo(entries, to),
  );
}

// ---------------------------------------------------------- Balance sheet

class BalanceSheet {
  const BalanceSheet({required this.assets, required this.liabilities});

  final List<StatementLine> assets;
  final List<StatementLine> liabilities;

  int get totalAssets => _sum(assets);
  int get totalLiabilities => _sum(liabilities);
  int get netWorth => totalAssets - totalLiabilities;
}

/// Everything as of the end of [asOf] ("yyyy-MM-dd").
BalanceSheet balanceSheet({
  required Iterable<Entry> entries,
  required List<Bill> bills,
  required List<Loan> loans,
  required List<Debt> debts,
  required List<PayAccount> accounts,
  required String asOf,
}) {
  final upTo = <Entry>[
    for (final e in entries)
      if (e.date.compareTo(asOf) <= 0) e,
  ];
  final balances = accountBalances(upTo);
  final assets = <StatementLine>[
    StatementLine('Cash on hand', balances[cashKey] ?? 0),
    for (final a in accounts)
      if (a.id != null && (balances[a.id] ?? 0) != 0)
        StatementLine(a.name, balances[a.id]!),
  ];
  // Money in accounts that are gone (or never named) still counts.
  final named = <int>{
    cashKey,
    for (final a in accounts)
      if (a.id != null) a.id!,
  };
  final other = balances.entries
      .where((b) => !named.contains(b.key))
      .fold<int>(0, (s, b) => s + b.value);
  if (other != 0) assets.add(StatementLine('Other accounts', other));
  final saved = fundBalances(upTo, bills)
      .values
      .fold<int>(0, (s, f) => s + f.balance);
  if (saved != 0) assets.add(StatementLine('Savings', saved));
  final paid = debtPaidTotals(upTo);
  final open = <Debt>[
    for (final d in debts)
      if (d.created.compareTo(asOf) <= 0) d,
  ];
  final receivable = owedToMeTotal(open, paid);
  if (receivable != 0) {
    assets.add(StatementLine('Receivables (owed to me)', receivable));
  }

  final loanPaid = loanPaymentTotals(upTo);
  final liabilities = <StatementLine>[
    for (final l in loans)
      if (l.created.compareTo(asOf) <= 0 && loanBalance(l, loanPaid) > 0)
        StatementLine('Loans payable: ${l.name}', loanBalance(l, loanPaid)),
  ];
  final payable = iOweTotal(open, paid);
  if (payable != 0) {
    liabilities.add(StatementLine('Payable to people', payable));
  }
  return BalanceSheet(assets: assets, liabilities: liabilities);
}
