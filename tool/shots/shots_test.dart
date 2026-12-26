// Temporary: pictures of the screens with made-up names and amounts.
import 'package:finance_tracker/domain/dates.dart';
import 'package:finance_tracker/domain/models.dart';
import 'package:finance_tracker/domain/receipt_parser.dart';
import 'package:finance_tracker/domain/receipt_transfer.dart';
import 'package:finance_tracker/state/app_state.dart';
import 'package:finance_tracker/ui/home_shell.dart';
import 'package:finance_tracker/ui/import_page.dart';
import 'package:finance_tracker/ui/loan_form_page.dart';
import 'package:finance_tracker/ui/owed_page.dart';
import 'package:finance_tracker/ui/quick_add_page.dart';
import 'package:finance_tracker/ui/statements_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test/support/fake_app.dart';

int _id = 1;

FakeRepository sample() {
  final now = DateTime.now();
  String d(int day) =>
      dateKey(DateTime(now.year, now.month, day <= now.day ? day : now.day));
  String prev(int day) => dateKey(DateTime(now.year, now.month - 1, day));
  Entry e(EntryType t, int pesos, String date,
          {String note = '', String? cat, int? acc, int? loan, int? bill, int? inc}) =>
      Entry(
        id: _id++,
        type: t,
        amount: pesos * 100,
        note: note,
        date: date,
        category: cat,
        accountId: acc,
        loanId: loan,
        billId: bill,
        incomeId: inc,
        createdAt: '${date}T08:00:00.000',
      );
  return FakeRepository(
    accounts: const <PayAccount>[
      PayAccount(id: 1, name: 'GCash'),
      PayAccount(id: 2, name: 'BPI'),
      PayAccount(id: 3, name: 'Maya'),
    ],
    incomes: const <IncomeSource>[
      IncomeSource(id: 1, name: 'Salary', amount: 2400000, day: 5),
    ],
    bills: <Bill>[
      Bill(id: 1, name: 'Meralco', amount: 235000, startDate: prev(18)),
      Bill(id: 2, name: 'Internet', amount: 150000, startDate: prev(28)),
    ],
    loans: <Loan>[
      Loan(
        id: 1,
        name: 'Sample phone',
        principal: 1200000,
        created: prev(2),
        plan: LoanPlan.monthly,
        months: 6,
        startMonth: monthKey(now),
        dueDay: 15,
      ),
      Loan(
        id: 2,
        name: 'Maria',
        principal: 150000,
        created: d(3),
        startMonth: monthKey(addMonths(now, 1)),
        dueDay: 15,
      ),
    ],
    entries: <Entry>[
      e(EntryType.income, 24000, prev(5), inc: 1, acc: 2),
      e(EntryType.daily, 5200, prev(9), note: 'Grocery'),
      e(EntryType.daily, 900, prev(12), note: 'Grab'),
      e(EntryType.bill, 2350, prev(18), bill: 1, acc: 1),
      e(EntryType.income, 24000, d(5), inc: 1, acc: 2),
      e(EntryType.loanReceived, 1500, d(3), loan: 2, acc: 1),
      e(EntryType.daily, 6150, d(6), note: 'Grocery', acc: 1),
      e(EntryType.daily, 389, d(8), note: 'Jollibee', acc: 1),
      e(EntryType.oneTime, 1450, d(9), cat: 'household'),
      e(EntryType.daily, 640, d(12), note: 'Grab', acc: 1),
      e(EntryType.loanPayment, 2000, d(15), loan: 1, acc: 2),
      e(EntryType.bill, 2350, d(18), bill: 1, acc: 1),
      e(EntryType.daily, 220, d(20)),
    ],
  );
}

Future<void> shot(WidgetTester tester, String name) async {
  await expectLater(
      find.byType(MaterialApp).first, matchesGoldenFile('out/$name.png'));
}

Future<void> tap(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  await settle(tester);
}

Finder tab(String label) => find
    .descendant(of: find.byType(NavigationBar), matching: find.text(label))
    .first;

Widget opener(void Function(BuildContext) open) => Scaffold(
      body: Builder(
        builder: (context) =>
            TextButton(onPressed: () => open(context), child: const Text('Open')),
      ),
    );

void main() {
  setUpAll(loadAppFonts);
  setUp(() => owedShowsToMe.value = false);

  Future<AppState> state() => loadState(sample());

  testWidgets('loan one-time', (tester) async {
    await pumpApp(tester, state: await state(), home: opener(showNewLoanForm));
    await tap(tester, find.text('Open'));
    await shot(tester, '01_loan_empty');
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Maria');
    await tester.enterText(
        find.widgetWithText(TextField, 'Total owed'), '1500');
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(tester);
    await shot(tester, '02_loan_one_time');
    await tap(tester, find.text('Pay by'));
    await shot(tester, '02b_pick_day');
    await tap(
        tester,
        find.descendant(
            of: find.byType(DatePickerDialog), matching: find.text('15')));
    await tap(tester, find.text('OK'));
    await shot(tester, '02c_loan_dated');
  });

  testWidgets('loan installment', (tester) async {
    await pumpApp(tester, state: await state(), home: opener(showNewLoanForm));
    await tap(tester, find.text('Open'));
    await tap(tester, find.text('Installment'));
    await tester.enterText(
        find.widgetWithText(TextField, 'Name'), 'Sample phone');
    await tester.enterText(
        find.widgetWithText(TextField, 'Total owed'), '12000');
    await tester.enterText(
        find.widgetWithText(TextField, 'Number of months'), '6');
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(tester);
    await shot(tester, '03_loan_installment');
    await tester.drag(find.byType(ListView).last, const Offset(0, -600));
    await settle(tester);
    await shot(tester, '04_loan_installment_bottom');
  });

  testWidgets('loan dark', (tester) async {
    await pumpApp(tester,
        state: await state(),
        home: opener(showNewLoanForm),
        brightness: Brightness.dark);
    await tap(tester, find.text('Open'));
    await shot(tester, '05_loan_dark');
  });

  testWidgets('owed', (tester) async {
    await pumpApp(tester, state: await state(), home: const HomeShell());
    await tap(tester, tab('Owed'));
    await shot(tester, '06_owed');
    await tester.drag(find.byType(ListView).last, const Offset(0, -400));
    await settle(tester);
    await shot(tester, '06b_owed_bottom');
    await tester.drag(find.byType(ListView).last, const Offset(0, 600));
    await settle(tester);
    await tap(tester, find.text('Owed to me'));
    await tap(tester, find.byTooltip('Add'));
    await shot(tester, '07_owed_to_me_add');
  });

  testWidgets('owed empty', (tester) async {
    await pumpApp(tester,
        state: await loadState(FakeRepository()), home: const HomeShell());
    await tap(tester, tab('Owed'));
    await shot(tester, '08_owed_empty');
  });

  testWidgets('dashboard', (tester) async {
    await pumpApp(tester, state: await state(), home: const HomeShell());
    await shot(tester, '09_dashboard');
    await tester.drag(find.byType(ListView).first, const Offset(0, -1500));
    await settle(tester);
    await shot(tester, '10_dashboard_bottom');
  });

  testWidgets('plan ahead and back', (tester) async {
    await pumpApp(tester, state: await state(), home: const HomeShell());
    await tap(tester, find.widgetWithText(ChoiceChip, 'Plan ahead'));
    await tap(tester, find.byTooltip('Next month'));
    await shot(tester, '11_plan_ahead');
    await tap(tester, tab('Entries'));
    await tap(tester, tab('Dashboard'));
    await shot(tester, '12_back_on_today');
  });

  testWidgets('statements', (tester) async {
    await pumpApp(tester, state: await state(), home: const StatementsPage());
    await shot(tester, '13_income');
    await tap(tester, find.text('Cash flow'));
    await shot(tester, '14_cash_flow');
    await tap(tester, find.text('Balance'));
    await shot(tester, '15_balance');
    await tap(tester, find.text('Income'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Year'));
    await shot(tester, '16_year');
  });

  testWidgets('add entry', (tester) async {
    await pumpApp(tester, state: await state(), home: const QuickAddPage());
    await tester.drag(find.byType(ListView).first, const Offset(0, -700));
    await settle(tester);
    await tester.enterText(
        find.widgetWithText(TextField, 'Note (optional)'), 'Jollibee');
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -700));
    await settle(tester);
    await shot(tester, '17_add_entry');
  });

  testWidgets('scan: paid back', (tester) async {
    await pumpApp(
      tester,
      state: await state(),
      home: ImportPage(
        photoPaths: const <String>['assets/mascot/coin_pal_happy.png'],
        guesses: <ReceiptGuess>[
          ReceiptGuess(
            amount: 50000,
            date: DateTime.now(),
            store: 'Maria Santos',
            lines: const <String>['Transfer to', 'Maria Santos', 'PHP 500.00'],
            transfer: const TransferInfo(recipient: 'Maria Santos'),
          ),
        ],
      ),
    );
    await settle(tester);
    await tap(tester, find.text('Paid Maria back'));
    await tester.drag(find.text('What was this?'), const Offset(0, -500));
    await settle(tester);
    await shot(tester, '18_paid_back');
  });
}
