import 'package:finance_tracker/domain/dates.dart';
import 'package:finance_tracker/domain/models.dart';

import 'fake_app.dart';

/// A full book with a bit of everything: accounts, a budget, savings, loans
/// of every kind, people both ways and three months of entries. Made-up
/// names and amounts, with centavos, since those make the longest texts.
FakeRepository sampleBook() {
  final now = DateTime.now();
  final today = dateKey(now);
  var id = 1;

  /// Day [day] of this month, or today when it isn't here yet.
  String d(int day) =>
      day <= now.day ? dateKey(DateTime(now.year, now.month, day)) : today;
  String ago(int months, int day) =>
      dateKey(dayInMonth(DateTime(now.year, now.month - months), day));
  String month(int from) => monthKey(DateTime(now.year, now.month + from));

  Entry e(
    EntryType type,
    int centavos,
    String date, {
    String note = '',
    String? category,
    int? account,
    int? to,
    int? loan,
    int? bill,
    int? income,
    int? debt,
    bool owed = false,
  }) =>
      Entry(
        id: id++,
        type: type,
        amount: centavos,
        note: note,
        date: date,
        category: category,
        accountId: account,
        toAccountId: to,
        loanId: loan,
        billId: bill,
        incomeId: income,
        debtId: debt,
        owed: owed,
        createdAt: '${date}T08:00:00.000',
      );

  return FakeRepository(
    settings: <String, String>{
      'everyday_budget': '1200000',
      'budget_warn': '1',
      // Last month's "under budget" cheer was already shown.
      'budget_cheered_month': month(-1),
      'last_count': today,
    },
    accounts: const <PayAccount>[
      PayAccount(id: 1, name: 'GCash'),
      PayAccount(id: 2, name: 'BPI'),
      PayAccount(id: 3, name: 'Maya'),
      PayAccount(id: 4, name: 'GoTyme'),
      PayAccount(id: 5, name: 'Wise', usd: true),
    ],
    incomes: const <IncomeSource>[
      IncomeSource(id: 1, name: 'Salary', amount: 2850050, day: 5),
      IncomeSource(id: 2, name: 'Side job', amount: 1234567, day: 20),
    ],
    bills: <Bill>[
      Bill(id: 1, name: 'Electricity', amount: 235075, startDate: ago(2, 18)),
      Bill(
          id: 2,
          name: 'Internet and cable plan',
          amount: 189900,
          startDate: ago(2, 28)),
      Bill(id: 3, name: 'Rent', amount: 850000, startDate: ago(2, 1)),
      Bill(
        id: 4,
        name: 'Emergency fund',
        amount: 100000,
        savings: true,
        keptIn: 'GoTyme',
        startDate: ago(2, 28),
      ),
    ],
    loans: <Loan>[
      Loan(
        id: 1,
        name: 'Sample phone',
        principal: 1200000,
        created: d(2),
        plan: LoanPlan.monthly,
        months: 6,
        startMonth: month(0),
        dueDay: 28,
        gotItem: true,
        category: 'household',
      ),
      Loan(
        id: 2,
        name: 'Maria',
        principal: 150000,
        created: d(3),
        startMonth: month(1),
        dueDay: 15,
      ),
      Loan(
        id: 3,
        name: 'Sample bank loan',
        principal: 3500043,
        created: ago(2, 3),
        plan: LoanPlan.monthly,
        months: 24,
        startMonth: month(-1),
      ),
      Loan(
        id: 4,
        name: 'Old loan',
        principal: 300000,
        created: ago(2, 1),
        startMonth: month(-1),
        dueDay: 5,
      ),
    ],
    debts: <Debt>[
      Debt(
          id: 1,
          name: 'Mark',
          kind: DebtKind.lent,
          amount: 250000,
          created: d(4),
          dueDate: dateKey(now.add(const Duration(days: 9)))),
      Debt(
          id: 2,
          name: 'Logo design job',
          kind: DebtKind.job,
          amount: 350000,
          created: d(6)),
      Debt(
          id: 3,
          name: 'Rico',
          kind: DebtKind.borrowed,
          amount: 150000,
          created: ago(1, 9)),
      Debt(
          id: 4,
          name: 'Sample store',
          kind: DebtKind.later,
          amount: 40000,
          created: ago(1, 12)),
    ],
    entries: <Entry>[
      e(EntryType.income, 2850050, ago(2, 5), income: 1, account: 2),
      e(EntryType.daily, 612345, ago(2, 9), note: 'Grocery'),
      e(EntryType.income, 2850050, ago(1, 5), income: 1, account: 2),
      e(EntryType.income, 1234567, ago(1, 20), income: 2, account: 2),
      e(EntryType.borrowed, 150000, ago(1, 9), debt: 3),
      e(EntryType.daily, 720055, ago(1, 9), note: 'Grocery', account: 1),
      e(EntryType.daily, 90000, ago(1, 12), note: 'Grab', account: 1),
      e(EntryType.bill, 235075, ago(1, 18), bill: 1, account: 1),
      e(EntryType.bill, 100000, ago(1, 28), bill: 4, account: 4),
      e(EntryType.loanPayment, 300000, ago(1, 5), loan: 4, account: 2),
      e(EntryType.loanPayment, 145836, ago(1, 28), loan: 3, account: 2),
      e(EntryType.transfer, 1500000, ago(1, 21), account: 2, to: 1),
      e(EntryType.bill, 850000, d(1), bill: 3, account: 2),
      e(EntryType.savingsTake, 50000, d(2), bill: 4, account: 1, owed: true),
      e(EntryType.loanReceived, 150000, d(3), loan: 2, account: 1),
      e(EntryType.lent, 250000, d(4), debt: 1, account: 1),
      e(EntryType.income, 2850050, d(5), income: 1, account: 2),
      e(EntryType.transfer, 800000, d(6), account: 2, to: 1),
      e(EntryType.daily, 615049, d(6), note: 'Grocery', account: 1),
      e(EntryType.daily, 38900, d(8), note: 'Jollibee', account: 1),
      e(EntryType.oneTime, 145000, d(9), category: 'household'),
      e(EntryType.daily, 64075, d(12), note: 'Grab', account: 1),
      e(EntryType.daily, 214512, today, note: 'Sample supermarket weekend run'),
    ],
  );
}
