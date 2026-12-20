import 'package:finance_tracker/domain/accounts.dart';
import 'package:finance_tracker/domain/debts.dart';
import 'package:finance_tracker/domain/models.dart';
import 'package:finance_tracker/domain/summary.dart';
import 'package:flutter_test/flutter_test.dart';

// Made-up names and amounts.

int _id = 1;

Entry e(EntryType type, int amount, String date, {int? debt, int? account}) =>
    Entry(
      id: _id++,
      type: type,
      amount: amount,
      date: date,
      debtId: debt,
      accountId: account,
      createdAt: '${date}T08:00:00.000',
    );

const Debt mark = Debt(
    id: 1,
    name: 'Mark',
    kind: DebtKind.lent,
    amount: 250000,
    created: '2026-12-10');
const Debt job = Debt(
    id: 2,
    name: 'Logo design job',
    kind: DebtKind.job,
    amount: 350000,
    created: '2026-12-05');
const Debt rico = Debt(
    id: 3,
    name: 'Rico',
    kind: DebtKind.borrowed,
    amount: 150000,
    created: '2026-12-03');
const Debt store = Debt(
    id: 4,
    name: 'Store',
    kind: DebtKind.later,
    amount: 40000,
    created: '2026-12-01');

void main() {
  final entries = <Entry>[
    e(EntryType.lent, 250000, '2026-12-10', debt: 1, account: 5),
    e(EntryType.collected, 50000, '2026-12-15', debt: 1),
    e(EntryType.income, 100000, '2026-12-18', debt: 2),
    e(EntryType.borrowed, 150000, '2026-12-03', debt: 3),
    e(EntryType.oneTime, 40000, '2026-12-19', debt: 4),
  ];
  const debts = <Debt>[mark, job, rico, store];

  test('what is left on each', () {
    final paid = debtPaidTotals(entries);
    expect(debtRemaining(mark, paid), 200000);
    expect(debtRemaining(job, paid), 250000);
    expect(debtRemaining(rico, paid), 150000);
    expect(debtRemaining(store, paid), 0);
    expect(owedToMeTotal(debts, paid), 450000);
    expect(iOweTotal(debts, paid), 150000);
  });

  test('lending and borrowing are not income or spending', () {
    final s = computeSummary(
      month: '2026-12',
      entries: entries,
      bills: const <Bill>[],
      loans: const <Loan>[],
      debts: debts,
    );
    // The job's payment is income; the pay-later purchase is spending.
    expect(s.income, 100000);
    expect(s.spent, 40000);
    expect(s.fromPeople, 150000 + 50000 - 250000);
    expect(s.cash, 100000 - 40000 + 150000 + 50000 - 250000);
    // What you owe people counts in Still owed.
    expect(s.stillOwed, 150000);
  });

  test('balances follow the accounts', () {
    final b = accountBalances(entries);
    expect(b[5], -250000);
    expect(b[cashKey], 50000 + 100000 + 150000 - 40000);
  });

  test('payment and opening types by kind', () {
    expect(paymentTypeFor(mark), EntryType.collected);
    expect(paymentTypeFor(job), EntryType.income);
    expect(paymentTypeFor(rico), EntryType.repaid);
    expect(paymentTypeFor(store), EntryType.oneTime);
    expect(openingTypeFor(mark), EntryType.lent);
    expect(openingTypeFor(rico), EntryType.borrowed);
    expect(openingTypeFor(job), isNull);
    expect(openingTypeFor(store), isNull);
    expect(DebtKind.lent.toMe, isTrue);
    expect(DebtKind.later.toMe, isFalse);
  });

  test('round-trips and old entries have no debt', () {
    expect(Debt.fromMap(mark.toMap()).kind, DebtKind.lent);
    final withDue = rico.copyWith(dueDate: '2027-01-15');
    expect(Debt.fromMap(withDue.toMap()).dueDate, '2027-01-15');
    final x = entries.first;
    expect(Entry.fromMap(x.toMap()).debtId, 1);
    final old = x.toMap()..remove('debt_id');
    expect(Entry.fromMap(old).debtId, isNull);
    expect(EntryType.lent.userSelectable, isFalse);
    expect(EntryType.collected.isMoneyIn, isTrue);
    expect(EntryType.lent.isMoneyIn, isFalse);
  });
}
