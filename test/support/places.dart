import 'package:finance_tracker/domain/receipt_parser.dart';
import 'package:finance_tracker/domain/receipt_transfer.dart';
import 'package:finance_tracker/state/app_state.dart';
import 'package:finance_tracker/ui/account_form_page.dart';
import 'package:finance_tracker/ui/accounts_page.dart';
import 'package:finance_tracker/ui/bill_form_page.dart';
import 'package:finance_tracker/ui/books_pages.dart';
import 'package:finance_tracker/ui/budget_sheet.dart';
import 'package:finance_tracker/ui/calculator_page.dart';
import 'package:finance_tracker/ui/count_money_page.dart';
import 'package:finance_tracker/ui/daily_result_page.dart';
import 'package:finance_tracker/ui/dashboard_page.dart';
import 'package:finance_tracker/ui/due_days_page.dart';
import 'package:finance_tracker/ui/entry_detail_page.dart';
import 'package:finance_tracker/ui/home_shell.dart';
import 'package:finance_tracker/ui/import_page.dart';
import 'package:finance_tracker/ui/loan_form_page.dart';
import 'package:finance_tracker/ui/lock_screen.dart';
import 'package:finance_tracker/ui/money_page.dart';
import 'package:finance_tracker/ui/money_sheets.dart';
import 'package:finance_tracker/ui/owed_page.dart';
import 'package:finance_tracker/ui/pay_pages.dart';
import 'package:finance_tracker/ui/pin_pages.dart';
import 'package:finance_tracker/ui/quick_add_page.dart';
import 'package:finance_tracker/ui/settings_page.dart';
import 'package:finance_tracker/ui/setup_page.dart';
import 'package:finance_tracker/ui/statements_page.dart';
import 'package:finance_tracker/ui/track_mode_page.dart';
import 'package:finance_tracker/ui/widgets/entry_tile.dart';
import 'package:finance_tracker/ui/widgets/month_switcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_app.dart';

typedef Open = Future<void> Function(WidgetTester tester, AppState state);

Future<void> tap(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  await settle(tester);
}

Finder tab(String label) => find
    .descendant(of: find.byType(NavigationBar), matching: find.text(label))
    .first;

/// The app itself, on [name]'s tab.
Open _home({String? name, bool countMode = false, bool toMe = false}) =>
    (tester, state) async {
      owedShowsToMe.value = toMe;
      await pumpApp(tester,
          state: state, home: const HomeShell(), countMode: countMode);
      if (name != null) await tap(tester, tab(name));
    };

/// A page or sheet opened by one of the app's own functions.
Open _by(Object? Function(BuildContext context, AppState state) open) =>
    (tester, state) async {
      await pumpApp(
        tester,
        state: state,
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => open(context, state),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tap(tester, find.text('Open'));
    };

Open _page(Widget page) => _by((context, _) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => page)));

/// [first], then a tap on [what], scrolling down to it when needed.
Open _then(Open first, Finder Function() what) => (tester, state) async {
      await first(tester, state);
      var found = what().evaluate().isNotEmpty;
      if (!found) {
        await walkDown(tester, () {}, until: () {
          return found = what().evaluate().isNotEmpty;
        });
      }
      final f = what();
      await tester.ensureVisible(f);
      await settle(tester);
      await tap(tester, f);
    };

ReceiptGuess _transfer({int? amount = 50000}) => ReceiptGuess(
      amount: amount,
      date: DateTime.now(),
      store: 'Maria Santos',
      lines: const <String>['Transfer to', 'Maria Santos', 'PHP 500.00'],
      transfer: const TransferInfo(recipient: 'Maria Santos'),
    );

const String _photo = 'assets/mascot/coin_pal_happy.png';

/// Every page and bottom sheet in the app, and how to get there. Add new
/// ones here: the layout tests open them all.
final Map<String, Open> places = <String, Open>{
  // Tabs
  'Dashboard': _home(),
  'Dashboard, count mode': _home(countMode: true),
  'Plan ahead': _then(
      _home(), () => find.widgetWithText(ChoiceChip, 'Plan ahead')),
  'Entries': _home(name: 'Entries'),
  'Monthly': _home(name: 'Monthly'),
  'I owe': _home(name: 'Owed'),
  'Owed to me': _home(name: 'Owed', toMe: true),

  // Sheets
  'Everyday budget sheet': _by((c, _) => showBudgetSheet(c)),
  'Move money sheet': _by((c, _) => showMoveMoneySheet(c)),
  'Take from savings sheet':
      _by((c, _) => showMoveMoneySheet(c, fromSavings: true)),
  'Add to Owed to me sheet': _by((c, _) => showAddOwed(c, toMe: true)),
  'Month picker': _by((c, _) => showMonthPicker(c)),
  'Switch books sheet': _by((c, _) => showBooksSheet(c)),
  'Left to pay sheet': _then(_home(), () => find.text('Left to pay')),
  'Monthly Add sheet':
      _then(_home(name: 'Monthly'), () => find.byTooltip('Add')),
  'Scan sheet':
      _then(_home(), () => find.byIcon(Icons.document_scanner_outlined).first),
  'Entry actions sheet': (tester, state) async {
    await _home(name: 'Entries')(tester, state);
    await tester.longPress(find.byType(EntryTile).first);
    await settle(tester);
  },
  'Account sheet': _then(_by((c, _) => showMoneyPage(c)), () => find.text('GCash')),
  'Savings sheet': _then(
      _by((c, _) => showMoneyPage(c)), () => find.text('Emergency fund')),
  'Setup day sheet': _then(
      _then(_by((c, _) => showSetupPage(c)), () => find.text('Next')),
      () => find.textContaining(RegExp(r'^\d+(st|nd|rd|th)')).first),
  'Add photo sheet': _then(_by((c, _) => showNewLoanForm(c)),
      () => find.text('Add photo of agreement')),
  'Scan check sheet': _then(
      _page(ImportPage(
          photoPaths: const <String>[_photo],
          guesses: <ReceiptGuess>[_transfer()])),
      () => find.text('Paid Maria back')),

  // Pages
  'New loan': _by((c, _) => showNewLoanForm(c)),
  'New loan, installment':
      _then(_by((c, _) => showNewLoanForm(c)), () => find.text('Installment')),
  'New loan, an item':
      _then(_by((c, _) => showNewLoanForm(c)), () => find.text('An item')),
  'New loan, older':
      _then(_by((c, _) => showNewLoanForm(c)), () => find.text('Older loan')),
  'Edit loan for an item':
      _by((c, s) => showEditLoanForm(c, s.loanById(1)!)),
  'New bill': _by((c, _) => showNewBillForm(c)),
  'New savings': _by((c, _) => showNewBillForm(c, savings: true)),
  'New account': _by((c, _) => showAccountForm(c)),
  'Add entry': _page(const QuickAddPage()),
  'Entry': _by((c, s) => Navigator.of(c).push(MaterialPageRoute<void>(
      builder: (_) => EntryDetailPage(entryId: s.allEntries.first.id!)))),
  'Pay bill': _by((c, s) => showPayBill(c, s.bills.first)),
  'Pay loan': _by((c, s) => showPayLoan(c, s.loanById(1)!)),
  'Receive income': _by((c, s) => showReceiveIncome(c, s.incomes.last)),
  'Income statement': _by((c, _) => showStatementsPage(c)),
  'Income statement, year': _then(_by((c, _) => showStatementsPage(c)),
      () => find.widgetWithText(ChoiceChip, 'Year')),
  'Cash flow': _by((c, _) => showStatementsPage(c, tab: 1)),
  'Balance sheet': _by((c, _) => showStatementsPage(c, tab: 2)),
  'Money in and out this month': _page(const MonthPage()),
  'Your money': _by((c, _) => showMoneyPage(c)),
  'My accounts': _page(const AccountsPage()),
  'Calculator': _by((c, _) => showCalculator(c)),
  'Calculator, loan':
      _then(_by((c, _) => showCalculator(c)), () => find.text('Loan')),
  'Calculator, split':
      _then(_by((c, _) => showCalculator(c)), () => find.text('Split')),
  'Calculator, can I buy it':
      _then(_by((c, _) => showCalculator(c)), () => find.text('Can I buy it?')),
  'Set due days': _by((c, _) => showDueDaysPage(c)),
  'Daily result': _by((c, _) => showDailyResultPage(c)),
  'Count my money': _by((c, _) => showCountMoneyPage(c)),
  'How you keep track': _by((c, _) => showTrackModePage(c)),
  'Setup, money': _by((c, _) => showSetupPage(c)),
  'Setup, income':
      _then(_by((c, _) => showSetupPage(c)), () => find.text('Next')),
  'New books': _by((c, _) => showNewBookPage(c)),
  'Manage books': _by((c, _) => showBooksPage(c)),
  'Settings': _page(const SettingsPage()),
  'A person in Owed': _page(const DebtPage(debtId: 1)),
  'Check before adding': _page(ImportPage(
    photoPaths: const <String>[_photo, _photo, _photo],
    guesses: <ReceiptGuess>[
      _transfer(),
      ReceiptGuess(
          amount: 38950, date: DateTime.now(), store: 'Sample pharmacy'),
      _transfer(amount: null),
    ],
  )),
  'New PIN': _by((c, _) => askNewPin(c)),
  'Current PIN': _by((c, _) => askCurrentPin(c, title: 'Enter your PIN')),
  'Lock screen': _page(const LockScreen()),
};
