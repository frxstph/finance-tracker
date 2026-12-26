import 'package:finance_tracker/domain/dates.dart';
import 'package:finance_tracker/domain/models.dart';
import 'package:finance_tracker/ui/loan_form_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_app.dart';

// Made-up names and amounts.

Finder _field(String label) => find.widgetWithText(TextField, label);

Finder _day(int day) => find.descendant(
    of: find.byType(DatePickerDialog), matching: find.text('$day'));

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  await settle(tester);
}

/// For things further down the form.
Future<void> _scrollAndTap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pump();
  await _tap(tester, what);
}

/// Opens the form on top of another page, like in the app.
Future<void> _open(WidgetTester tester, FakeRepository repo,
    {Loan? existing}) async {
  await pumpApp(
    tester,
    state: await loadState(repo),
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => existing == null
              ? showNewLoanForm(context)
              : showEditLoanForm(context, existing),
          child: const Text('Open'),
        ),
      ),
    ),
  );
  await _tap(tester, find.text('Open'));
  expect(find.byType(LoanFormPage), findsOneWidget);
}

void main() {
  setUpAll(loadAppFonts);

  final nextMonth = addMonths(DateTime.now(), 1);

  FakeRepository repo() => FakeRepository(accounts: const <PayAccount>[
        PayAccount(id: 1, name: 'GCash'),
        PayAccount(id: 2, name: 'BPI'),
      ]);

  testWidgets('one-time: name, amount, save', (tester) async {
    final r = repo();
    await _open(tester, r);
    expect(find.text('Any day in ${monthLabel(nextMonth)}'), findsOneWidget);
    expect(_field('Number of months'), findsNothing);
    await tester.enterText(_field('Name'), 'Maria');
    await tester.enterText(_field('Total owed'), '1500');
    await _tap(tester, find.text('Save'));
    final loan = r.loanRows.single;
    expect(loan.name, 'Maria');
    expect(loan.plan, LoanPlan.full);
    expect(loan.principal, 150000);
    expect(loan.startMonth, monthKey(nextMonth));
    expect(loan.dueDay, isNull);
    // Cash unless another account is picked.
    expect(r.entryRows.single.type, EntryType.loanReceived);
    expect(r.entryRows.single.accountId, isNull);
    expect(find.byType(LoanFormPage), findsNothing);
  });

  testWidgets('one-time: pick the day to pay by, or clear it', (tester) async {
    final r = repo();
    await _open(tester, r);
    await _tap(tester, find.text('Pay by'));
    await _tap(tester, _day(15));
    await _tap(tester, find.text('OK'));
    final by = DateTime(nextMonth.year, nextMonth.month, 15);
    expect(find.text(dayLabel(by)), findsOneWidget);
    await _tap(tester, find.byTooltip('Any day that month'));
    expect(find.text('Any day in ${monthLabel(nextMonth)}'), findsOneWidget);
    await _tap(tester, find.text('Pay by'));
    await _tap(tester, _day(20));
    await _tap(tester, find.text('OK'));
    await tester.enterText(_field('Name'), 'Maria');
    await tester.enterText(_field('Total owed'), '1500');
    await _tap(tester, find.text('Save'));
    expect(r.loanRows.single.startMonth, monthKey(nextMonth));
    expect(r.loanRows.single.dueDay, 20);
  });

  testWidgets('installment: months needed, and the monthly amount shows',
      (tester) async {
    final r = repo();
    await _open(tester, r);
    await _tap(tester, find.text('Installment'));
    expect(find.text('Pay by'), findsNothing);
    await tester.enterText(_field('Name'), 'Sample phone');
    await tester.enterText(_field('Total owed'), '12000');
    await _tap(tester, find.text('Save'));
    expect(find.text('Enter how many months'), findsOneWidget);
    expect(r.loanRows, isEmpty);
    await tester.enterText(_field('Number of months'), '6');
    await settle(tester);
    expect(find.textContaining('₱2,000 a month'), findsOneWidget);
    await _tap(tester, find.text('Save'));
    expect(r.loanRows.single.plan, LoanPlan.monthly);
    expect(r.loanRows.single.months, 6);
  });

  testWidgets('an item: its category and day are saved, and no money moves',
      (tester) async {
    final r = repo();
    await _open(tester, r);
    await tester.enterText(_field('Name'), 'Sample phone');
    await tester.enterText(_field('Total owed'), '12000');
    await _scrollAndTap(tester, find.text('An item'));
    expect(find.text('Into'), findsNothing);
    await _scrollAndTap(tester, find.text('Day you got it'));
    await _tap(tester, _day(1));
    await _tap(tester, find.text('OK'));
    await _scrollAndTap(tester,
        find.widgetWithText(ChoiceChip, 'Household and personal'));
    await _tap(tester, find.text('Save'));
    final loan = r.loanRows.single;
    expect(loan.gotItem, isTrue);
    expect(loan.category, 'household');
    final now = DateTime.now();
    expect(loan.created, dateKey(DateTime(now.year, now.month)));
    expect(r.entryRows, isEmpty);
  });

  testWidgets('an item’s category is picked from its name', (tester) async {
    final r = repo();
    await _open(tester, r);
    await tester.enterText(_field('Name'), 'Sample clinic');
    await tester.enterText(_field('Total owed'), '900');
    await _scrollAndTap(tester, find.text('An item'));
    expect(find.text('Picked from Sample clinic'), findsOneWidget);
    await _tap(tester, find.text('Save'));
    expect(r.loanRows.single.category, 'medical');
  });

  testWidgets('an older loan adds only what you owe', (tester) async {
    final r = repo();
    await _open(tester, r);
    await tester.enterText(_field('Name'), 'Sample loan');
    await tester.enterText(_field('Total owed'), '5000');
    await _scrollAndTap(tester, find.text('Older loan'));
    await _tap(tester, find.text('Save'));
    expect(r.loanRows.single.gotItem, isFalse);
    expect(r.entryRows, isEmpty);
  });

  testWidgets('the money can go into another account', (tester) async {
    final r = repo();
    await _open(tester, r);
    await tester.enterText(_field('Name'), 'Maria');
    await tester.enterText(_field('Total owed'), '1500');
    await _scrollAndTap(tester, find.widgetWithText(ChoiceChip, 'GCash'));
    await _tap(tester, find.text('Save'));
    expect(r.entryRows.single.accountId, 1);
  });

  testWidgets('a wrong due day left over from Installment does not block '
      'a one-time loan', (tester) async {
    final r = repo();
    await _open(tester, r);
    await _tap(tester, find.text('Installment'));
    await tester.enterText(_field('Due day of the month (optional)'), '45');
    await _tap(tester, find.text('One-time'));
    await tester.enterText(_field('Name'), 'Maria');
    await tester.enterText(_field('Total owed'), '1500');
    await _tap(tester, find.text('Save'));
    expect(r.loanRows.single.dueDay, isNull);
  });

  testWidgets('editing an installment loan keeps its plan', (tester) async {
    final r = FakeRepository(loans: const <Loan>[
      Loan(
        id: 7,
        name: 'Sample loan',
        principal: 1200000,
        created: '2026-11-01',
        plan: LoanPlan.monthly,
        months: 6,
        startMonth: '2026-12',
        dueDay: 5,
      ),
    ]);
    await _open(tester, r, existing: r.loanRows.single);
    expect(find.text('Edit loan'), findsOneWidget);
    // No money came in for it, so it can still be turned into an item.
    expect(find.widgetWithText(ChoiceChip, 'Money'), findsNothing);
    expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Older loan'))
            .selected,
        isTrue);
    await _tap(tester, find.text('Save'));
    final loan = r.loanRows.single;
    expect(loan.plan, LoanPlan.monthly);
    expect(loan.months, 6);
    expect(loan.startMonth, '2026-12');
    expect(loan.dueDay, 5);
    expect(loan.created, '2026-11-01');
    expect(loan.gotItem, isFalse);
  });

  testWidgets('a loan added earlier can be turned into an item',
      (tester) async {
    final r = FakeRepository(loans: const <Loan>[
      Loan(
        id: 7,
        name: 'Sample phone',
        principal: 1200000,
        created: '2026-11-01',
        startMonth: '2026-12',
      ),
    ]);
    await _open(tester, r, existing: r.loanRows.single);
    await _scrollAndTap(tester, find.text('An item'));
    await _tap(tester, find.text('Save'));
    expect(r.loanRows.single.gotItem, isTrue);
    expect(r.loanRows.single.created, '2026-11-01');
  });

  testWidgets('a loan whose money came in keeps it', (tester) async {
    final r = FakeRepository(
      loans: const <Loan>[
        Loan(
          id: 7,
          name: 'Maria',
          principal: 150000,
          created: '2026-11-01',
          startMonth: '2026-12',
        ),
      ],
      entries: const <Entry>[
        Entry(
          id: 1,
          type: EntryType.loanReceived,
          amount: 150000,
          date: '2026-11-01',
          loanId: 7,
          createdAt: '2026-11-01T08:00:00.000',
        ),
      ],
    );
    await _open(tester, r, existing: r.loanRows.single);
    expect(find.text('What did you get?'), findsNothing);
    await _tap(tester, find.text('Save'));
    expect(r.loanRows.single.gotItem, isFalse);
    expect(r.entryRows.length, 1);
  });
}
