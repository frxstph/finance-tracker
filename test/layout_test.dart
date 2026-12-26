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
        final cards = <(String, Rect)>[];
        await walkDown(tester, () {
          expectClearOfPhoneButtons(tester, place.key);
          cards.addAll(cardRects(tester));
        });
        expectCardsLineUp(cards, place.key);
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
      var checked = 0;
      await walkDown(tester, () {
        final cards = cardRects(tester)
          ..sort((a, b) => a.$2.top.compareTo(b.$2.top));
        for (final (name, a) in cards) {
          final below = cards.where((b) => b.$2.top > a.bottom - 1);
          // The dark card isn't a Card: skip over the gap it fills.
          if (below.isEmpty || below.first.$2.top - a.bottom > 100) continue;
          expect(below.first.$2.top - a.bottom, closeTo(12, 0.6),
              reason: 'between "$name" and "${below.first.$1}"');
          checked++;
        }
      });
      expect(checked, greaterThan(5));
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
