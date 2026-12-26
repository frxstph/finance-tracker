import 'package:finance_tracker/domain/categories.dart';
import 'package:finance_tracker/domain/models.dart';
import 'package:finance_tracker/domain/statements.dart';
import 'package:flutter_test/flutter_test.dart';

Entry _e(EntryType type, int amount, String date,
        {String note = '',
        int? billId,
        int? loanId,
        int? incomeId,
        int? debtId,
        int? accountId,
        int? toAccountId,
        String? category}) =>
    Entry(
      type: type,
      amount: amount,
      date: date,
      note: note,
      billId: billId,
      loanId: loanId,
      incomeId: incomeId,
      debtId: debtId,
      accountId: accountId,
      toAccountId: toAccountId,
      category: category,
      createdAt: '${date}T09:00:00',
    );

// Made-up book: salary, rent and a savings fund, a phone loan, a friend
// who owes you, and a few spends.
const incomes = <IncomeSource>[
  IncomeSource(id: 1, name: 'Salary', amount: 3150000, day: 15),
];
const bills = <Bill>[
  Bill(id: 1, name: 'Rent', amount: 800000),
  Bill(id: 2, name: 'Meralco', amount: 240000),
  Bill(id: 3, name: 'Emergency fund', amount: 100000, savings: true),
];
const loans = <Loan>[
  Loan(
    id: 1,
    name: 'Phone',
    principal: 1200000,
    created: '2026-10-01',
    plan: LoanPlan.monthly,
    months: 12,
    startMonth: '2026-10',
  ),
];
const debts = <Debt>[
  Debt(id: 1, name: 'Ben', kind: DebtKind.lent, amount: 150000, created: '2026-11-20'),
];
const accounts = <PayAccount>[PayAccount(id: 7, name: 'GCash')];

final entries = <Entry>[
  // November
  _e(EntryType.income, 3150000, '2026-11-15', incomeId: 1),
  _e(EntryType.bill, 800000, '2026-11-05', billId: 1),
  _e(EntryType.daily, 500000, '2026-11-10', note: 'Puregold'),
  _e(EntryType.lent, 150000, '2026-11-20', debtId: 1),
  // December
  _e(EntryType.income, 3150000, '2026-12-15', incomeId: 1),
  _e(EntryType.income, 200000, '2026-12-18', note: 'Logo job'),
  _e(EntryType.bill, 800000, '2026-12-05', billId: 1),
  _e(EntryType.bill, 240000, '2026-12-06', billId: 2),
  _e(EntryType.bill, 100000, '2026-12-16', billId: 3),
  _e(EntryType.daily, 28900, '2026-12-20', note: 'Jollibee'),
  _e(EntryType.daily, 17600, '2026-12-21', note: 'Grab'),
  _e(EntryType.daily, 45000, '2026-12-21', note: 'Jollibee', category: 'recreation'),
  _e(EntryType.daily, 30000, '2026-12-22', note: 'Something'),
  _e(EntryType.daily, 54300, '2026-12-23', note: 'Counted spending'),
  _e(EntryType.loanPayment, 100000, '2026-12-10', loanId: 1),
  _e(EntryType.collected, 150000, '2026-12-19', debtId: 1),
  _e(EntryType.transfer, 500000, '2026-12-16', toAccountId: 7),
];

int line(List<StatementLine> ls, String label) =>
    ls.firstWhere((l) => l.label == label, orElse: () => const StatementLine('', 0)).amount;

void main() {
  group('categories', () {
    test('picked from the store or bill name, as whole words', () {
      expect(guessCategory('Jollibee Malolos'), ExpenseCategory.food);
      expect(guessCategory('GRAB*Ride'), ExpenseCategory.transportation);
      expect(guessCategory('Meralco'), ExpenseCategory.utilities);
      expect(guessCategory('Mercury Drug'), ExpenseCategory.medical);
      expect(guessCategory('Globe postpaid'), ExpenseCategory.communication);
      expect(guessCategory('Rent'), ExpenseCategory.rent);
      expect(guessCategory('Parent gift'), isNull); // "rent" inside a word
      expect(guessCategory(''), isNull);
    });
    test('what you picked before wins', () {
      expect(guessCategory('Jollibee', <String, String>{'jollibee': 'recreation'}),
          ExpenseCategory.recreation);
    });
  });

  group('income statement', () {
    final s = incomeStatement(
      entries: entries,
      bills: bills,
      incomes: incomes,
      from: '2026-12-01',
      to: '2026-12-31',
    );
    test('income by source, other income last', () {
      expect(s.income.map((l) => l.label), <String>['Salary income', 'Other income']);
      expect(s.totalIncome, 3350000);
    });
    test('expenses by category; savings and loan payments are not expenses', () {
      expect(line(s.expenses, 'Rent expense'), 800000);
      expect(line(s.expenses, 'Utilities expense'), 240000);
      expect(line(s.expenses, 'Food expense'), 28900);
      expect(line(s.expenses, 'Recreation expense'), 45000);
      expect(line(s.expenses, 'Transportation expense'), 17600);
      expect(s.expenses.map((l) => l.label), isNot(contains('Emergency fund')));
      expect(s.expenses.last.label, countedLabel);
      expect(s.expenses[s.expenses.length - 2].label, notSortedLabel);
      expect(s.totalExpenses, 800000 + 240000 + 28900 + 17600 + 45000 + 30000 + 54300);
      expect(s.netIncome, s.totalIncome - s.totalExpenses);
    });
  });

  group('an item bought with a loan', () {
    const phone = Loan(
      id: 2,
      name: 'Sample phone',
      principal: 900000,
      created: '2026-12-12',
      plan: LoanPlan.monthly,
      months: 6,
      startMonth: '2027-01',
      gotItem: true,
      category: 'household',
    );
    const all = <Loan>[...loans, phone];
    IncomeStatement month(String from, String to, {List<Loan> loans = all}) =>
        incomeStatement(
          entries: entries,
          bills: bills,
          incomes: incomes,
          loans: loans,
          from: from,
          to: to,
        );

    test('is an expense in the month you got it, in its category', () {
      final dec = month('2026-12-01', '2026-12-31');
      expect(line(dec.expenses, 'Household and personal expense'), 900000);
      expect(dec.itemsOnLoan.single.label, 'Sample phone');
      expect(itemsOnLoanNote(dec, (c) => '₱${c ~/ 100}'),
          'Includes Sample phone (₱9000), bought with a loan.');
      expect(month('2026-11-01', '2026-11-30').itemsOnLoan, isEmpty);
      expect(month('2027-01-01', '2027-01-31').itemsOnLoan, isEmpty);
    });
    test('other loans are not', () {
      final dec = month('2026-10-01', '2026-12-31', loans: loans);
      expect(dec.itemsOnLoan, isEmpty);
    });
    test('without a category it is guessed from the name, or not sorted', () {
      IncomeStatement one(Loan l) =>
          month('2026-12-01', '2026-12-31', loans: <Loan>[l]);
      expect(
          line(one(phone.copyWith(name: 'Sample clinic', clearCategory: true))
              .expenses, 'Medical expense'),
          900000);
      expect(
          line(one(phone.copyWith(clearCategory: true)).expenses,
              notSortedLabel),
          900000 + 30000);
    });
    test('net worth still moves by exactly the month’s net income', () {
      int worth(String d) => balanceSheet(
            entries: entries,
            bills: bills,
            loans: all,
            debts: debts,
            accounts: accounts,
            asOf: d,
          ).netWorth;
      expect(worth('2026-12-31') - worth('2026-11-30'),
          month('2026-12-01', '2026-12-31').netIncome);
    });
    test('survives saving and backups', () {
      final back = Loan.fromMap(phone.toMap());
      expect(back.gotItem, isTrue);
      expect(back.category, 'household');
      // A loan saved before this existed.
      final old = Map<String, Object?>.of(phone.toMap())
        ..remove('got_item')
        ..remove('category');
      expect(Loan.fromMap(old).gotItem, isFalse);
    });
  });

  group('cash flow', () {
    final c = cashFlowStatement(
      entries: entries,
      bills: bills,
      incomes: incomes,
      from: '2026-12-01',
      to: '2026-12-31',
    );
    test('starts where November ended and adds up to the end', () {
      expect(c.beginning, 3150000 - 800000 - 500000 - 150000);
      expect(c.beginning + c.netChange, c.end);
    });
    test('sections', () {
      expect(line(c.operating, 'Salary and regular income received'), 3150000);
      expect(line(c.investing, 'Set aside to savings'), -100000);
      expect(line(c.investing, 'Collected from others'), 150000);
      expect(line(c.financing, 'Loan payments'), -100000);
      expect(c.netInvesting, 50000);
    });
  });

  group('balance sheet', () {
    BalanceSheet at(String d) => balanceSheet(
          entries: entries,
          bills: bills,
          loans: loans,
          debts: debts,
          accounts: accounts,
          asOf: d,
        );
    test('assets and liabilities as of a date', () {
      final nov = at('2026-11-30');
      expect(line(nov.assets, 'Receivables (owed to me)'), 150000);
      expect(line(nov.liabilities, 'Loans payable: Phone'), 1200000);
      final dec = at('2026-12-31');
      expect(line(dec.assets, 'GCash'), 500000);
      expect(line(dec.assets, 'Savings'), 100000);
      expect(line(dec.assets, 'Receivables (owed to me)'), 0);
      expect(line(dec.liabilities, 'Loans payable: Phone'), 1100000);
    });
    test('net worth moves by exactly the month’s net income', () {
      final s = incomeStatement(
        entries: entries,
        bills: bills,
        incomes: incomes,
        from: '2026-12-01',
        to: '2026-12-31',
      );
      expect(at('2026-12-31').netWorth - at('2026-11-30').netWorth, s.netIncome);
    });
    test('cash on the balance sheet matches the cash flow’s end', () {
      final dec = at('2026-12-31');
      final c = cashFlowStatement(
        entries: entries,
        bills: bills,
        incomes: incomes,
        from: '2026-12-01',
        to: '2026-12-31',
      );
      expect(line(dec.assets, 'Cash on hand') + line(dec.assets, 'GCash'), c.end);
    });
  });
}
