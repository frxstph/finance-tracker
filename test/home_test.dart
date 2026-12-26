import 'package:finance_tracker/domain/dates.dart';
import 'package:finance_tracker/domain/models.dart';
import 'package:finance_tracker/state/app_state.dart';
import 'package:finance_tracker/ui/home_shell.dart';
import 'package:finance_tracker/ui/loan_form_page.dart';
import 'package:finance_tracker/ui/owed_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_app.dart';

// Made-up names and amounts.

Finder _tab(String label) => find
    .descendant(of: find.byType(NavigationBar), matching: find.text(label))
    .first;

bool _on(WidgetTester tester, String chip) => tester
    .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, chip))
    .selected;

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  await settle(tester);
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() => owedShowsToMe.value = false);

  final thisMonth = monthLabel(DateTime.now());

  group('Dashboard goes back to Today', () {
    late AppState state;

    Future<void> openPlanAhead(WidgetTester tester) async {
      state = await loadState(FakeRepository(
        incomes: const <IncomeSource>[
          IncomeSource(id: 1, name: 'Salary', amount: 2400000, day: 5),
        ],
      ));
      await pumpApp(tester, state: state, home: const HomeShell());
      expect(_on(tester, 'Today'), isTrue);
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Plan ahead'));
      expect(_on(tester, 'Plan ahead'), isTrue);
    }

    testWidgets('after another tab', (tester) async {
      await openPlanAhead(tester);
      await _tap(tester, _tab('Entries'));
      await _tap(tester, _tab('Dashboard'));
      expect(_on(tester, 'Today'), isTrue);
      expect(_on(tester, 'Plan ahead'), isFalse);
    });

    testWidgets('on this month, after planning a later one', (tester) async {
      await openPlanAhead(tester);
      await _tap(tester, find.byTooltip('Next month'));
      expect(find.text(thisMonth), findsNothing);
      await _tap(tester, _tab('Monthly'));
      // The other tabs still follow the month you were planning.
      expect(state.monthKeyValue, isNot(state.currentMonthKey));
      await _tap(tester, _tab('Dashboard'));
      expect(_on(tester, 'Today'), isTrue);
      expect(find.text(thisMonth), findsOneWidget);
    });

    testWidgets('when pressed again while already there', (tester) async {
      await openPlanAhead(tester);
      await _tap(tester, _tab('Dashboard'));
      expect(_on(tester, 'Today'), isTrue);
    });

    testWidgets('but an older month you were looking at stays', (tester) async {
      await openPlanAhead(tester);
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Today'));
      await _tap(tester, find.byTooltip('Previous month'));
      final older = state.monthKeyValue;
      await _tap(tester, _tab('Entries'));
      await _tap(tester, _tab('Dashboard'));
      expect(state.monthKeyValue, older);
    });
  });

  group('Add on I owe', () {
    testWidgets('opens a new loan: One-time or Installment', (tester) async {
      final state = await loadState(FakeRepository());
      await pumpApp(tester, state: state, home: const HomeShell());
      await _tap(tester, _tab('Owed'));
      await _tap(tester, find.byTooltip('Add'));
      expect(find.byType(LoanFormPage), findsOneWidget);
      expect(_on(tester, 'One-time'), isTrue);
      expect(_on(tester, 'Installment'), isFalse);
      expect(find.text('Borrowed'), findsNothing);
      expect(find.text('Pay later'), findsNothing);
    });

    testWidgets('a one-time loan says when to pay it by', (tester) async {
      final next = addMonths(DateTime.now(), 1);
      final state = await loadState(FakeRepository(loans: <Loan>[
        Loan(
          id: 1,
          name: 'Maria',
          principal: 150000,
          created: todayKey(),
          startMonth: monthKey(next),
          dueDay: 15,
        ),
      ]));
      await pumpApp(tester, state: state, home: const HomeShell());
      await _tap(tester, _tab('Owed'));
      expect(find.text('Not due yet'), findsOneWidget);
      expect(find.text('by 15 ${shortMonthLabel(monthKey(next))}'),
          findsOneWidget);
    });

    testWidgets('on Owed to me still asks lent or a job', (tester) async {
      final state = await loadState(FakeRepository());
      await pumpApp(tester, state: state, home: const HomeShell());
      await _tap(tester, _tab('Owed'));
      await _tap(tester, find.text('Owed to me'));
      await _tap(tester, find.byTooltip('Add'));
      expect(find.byType(LoanFormPage), findsNothing);
      expect(_on(tester, 'Lent money'), isTrue);
      expect(_on(tester, 'Waiting for payment'), isFalse);
    });

    testWidgets('money borrowed before this update can still be paid back',
        (tester) async {
      final state = await loadState(FakeRepository(debts: <Debt>[
        Debt(
          id: 3,
          name: 'Rico',
          kind: DebtKind.borrowed,
          amount: 150000,
          created: todayKey(),
        ),
        Debt(
          id: 4,
          name: 'Sample store',
          kind: DebtKind.later,
          amount: 40000,
          created: todayKey(),
        ),
      ]));
      await pumpApp(tester, state: state, home: const HomeShell());
      await _tap(tester, _tab('Owed'));
      expect(find.text('Rico'), findsOneWidget);
      expect(find.text('Pay back'), findsOneWidget);
      expect(find.text('Sample store'), findsOneWidget);
      expect(find.text('Pay'), findsOneWidget);
    });
  });
}
