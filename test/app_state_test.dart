import 'package:finance_tracker/domain/dates.dart';
import 'package:finance_tracker/domain/models.dart';
import 'package:finance_tracker/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_app.dart';

// Made-up names and amounts.

Entry _spend({int? id, String note = '', String? category}) => Entry(
      id: id,
      type: EntryType.daily,
      amount: 18900,
      note: note,
      date: todayKey(),
      category: category,
      createdAt: '${todayKey()}T08:00:00.000',
    );

Loan _loan({LoanPlan plan = LoanPlan.full, int months = 1}) => Loan(
      name: 'Maria',
      principal: 150000,
      created: todayKey(),
      plan: plan,
      months: months,
      startMonth: monthKey(addMonths(DateTime.now(), 1)),
    );

void main() {
  test('the category picked for a spend is saved with it', () async {
    final repo = FakeRepository();
    final state = await loadState(repo);
    await state.saveEntry(_spend(category: 'food'));
    expect(repo.entryRows.single.category, 'food');
    // No note to guess from, so only the saved pick can sort it.
    final s = state.incomeStatementFor(todayKey(), todayKey());
    expect(s.expenses.single.label, 'Food expense');
  });

  test('changing the category of a saved spend sticks', () async {
    final repo = FakeRepository(
        entries: <Entry>[_spend(id: 5, note: 'Jollibee', category: 'food')]);
    final state = await loadState(repo);
    await state.saveEntry(state.entryById(5)!.copyWith(category: 'recreation'));
    expect(repo.entryRows.single.category, 'recreation');
  });

  test('scanned spends keep their category', () async {
    final repo = FakeRepository();
    final state = await loadState(repo);
    await state.addEntries(
      <Entry>[_spend(note: 'Store', category: 'household')],
      <String?>[null],
    );
    expect(repo.entryRows.single.category, 'household');
  });

  test('a new loan’s money goes into the account picked', () async {
    final repo = FakeRepository(
        accounts: const <PayAccount>[PayAccount(id: 1, name: 'GCash')]);
    final state = await loadState(repo);
    await state.saveLoan(_loan(), addToCash: true, accountId: 1);
    expect(repo.entryRows.single.type, EntryType.loanReceived);
    expect(state.balanceOf(1), 150000);
    expect(state.balanceOf(null), 0);
    expect(state.loansOwed, 150000);
  });

  test('a loan for an item adds no money', () async {
    final repo = FakeRepository();
    final state = await loadState(repo);
    await state.saveLoan(_loan(plan: LoanPlan.monthly, months: 6));
    expect(repo.entryRows, isEmpty);
    expect(state.loansOwed, 150000);
  });
}
