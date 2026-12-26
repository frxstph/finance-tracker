import 'package:finance_tracker/ui/statements_page.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_app.dart';
import 'support/sample_book.dart';

/// The statements you copy or save: the text for an AI chat and the PDF.
void main() {
  testWidgets('copied text: dates and a loss are written plainly',
      (tester) async {
    final state = await loadState(sampleBook());
    final now = DateTime.now();
    final period = StatementPeriod.month(state.currentMonthKey, now);
    final text = statementsText(state, period, bookName: 'Personal');

    expect(
        text, startsWith('My financial statements (Personal), ${period.name}'));
    expect(text, contains(period.range.replaceFirst('For ', '')));
    final net = state.incomeStatementFor(period.from, period.to).netIncome;
    expect(net, lessThan(0), reason: 'the sample book spends more than it earns');
    expect(text, contains('Net loss: (₱'));
    expect(text, isNot(contains('savings rate -')));
  });

  testWidgets('the PDF is made', (tester) async {
    final state = await loadState(sampleBook());
    final period =
        StatementPeriod.month(state.currentMonthKey, DateTime.now());
    final bytes = await tester.runAsync(
        () => statementsPdf(state, period, bookName: 'Personal'));
    expect(String.fromCharCodes(bytes!.take(5)), '%PDF-');
  });
}
