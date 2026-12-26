import 'dart:io';

import 'package:finance_tracker/ui/dashboard_page.dart';
import 'package:finance_tracker/ui/money_sheets.dart';
import 'package:finance_tracker/ui/budget_sheet.dart';
import 'package:finance_tracker/ui/owed_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_app.dart';
import 'support/places.dart';
import 'support/sample_book.dart';

/// Opens every page and bottom sheet on a phone like the real one and checks
/// that nothing you tap is behind the phone's own bars and that the cards
/// line up. A text or row that doesn't fit fails on its own.
void main() {
  setUpAll(loadAppFonts);
  tearDown(() => owedShowsToMe.value = false);

  group('clear of the phone’s buttons, cards lined up:', () {
    for (final place in places.entries) {
      testWidgets(place.key, (tester) async {
        await place.value(tester, await loadState(sampleBook()));
        expectClearOfPhoneButtons(tester, place.key);
        expectCardsLineUp(tester, place.key);
        await scrollToEnd(tester);
        expectClearOfPhoneButtons(tester, '${place.key}, at the end');
        expectCardsLineUp(tester, '${place.key}, at the end');
      });
    }
  });

  group('above the keyboard:', () {
    final sheets = <String, Future<void> Function(BuildContext)>{
      'Everyday budget': showBudgetSheet,
      'Move money': showMoveMoneySheet,
      'Add to Owed to me': (c) => showAddOwed(c, toMe: true),
    };
    for (final sheet in sheets.entries) {
      testWidgets(sheet.key, (tester) async {
        await pumpApp(
          tester,
          state: await loadState(sampleBook()),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => sheet.value(context),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tap(tester, find.text('Open'));
        await openKeyboard(tester);
        await scrollToEnd(tester);
        expectClearOfPhoneButtons(tester, sheet.key);
      });
    }
  });

  for (final countMode in <bool>[false, true]) {
    testWidgets(
        'Dashboard cards are 12 apart${countMode ? ' in count mode' : ''}',
        (tester) async {
      await places[countMode ? 'Dashboard, count mode' : 'Dashboard']!(
          tester, await loadState(sampleBook()));
      await scrollToEnd(tester);
      final cards = <Rect>[for (final c in cardRects(tester)) c.$2]
        ..sort((a, b) => a.top.compareTo(b.top));
      expect(cards.length, greaterThan(4));
      for (final a in cards) {
        final below = cards.where((b) => b.top > a.bottom - 1);
        if (below.isEmpty) continue;
        expect(below.first.top - a.bottom, closeTo(12, 0.6));
      }
    });
  }

  test('every sheet opens through showAppSheet', () {
    final others = <String>[
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            !f.path.endsWith('app_sheet.dart') &&
            f.readAsStringSync().contains('showModalBottomSheet'))
          f.path,
    ];
    expect(others, isEmpty,
        reason: 'use showAppSheet: it stays above the phone’s buttons');
  });

  testWidgets('the Today tile stays on one line', (tester) async {
    await places['Dashboard, count mode']!(
        tester, await loadState(sampleBook()));
    expect(find.byType(DashboardPage), findsOneWidget);
    final link = find.textContaining(RegExp(r'^[A-Z][a-z]{2} [+−]₱.*›$'));
    await tester.ensureVisible(link);
    expect(tester.getSize(link).height, lessThan(20));
  });
}
