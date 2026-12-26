// Temporary: pictures of every screen, with made-up names and amounts.
import 'dart:io';

import 'package:finance_tracker/ui/owed_page.dart';
import 'package:finance_tracker/ui/statements_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test/support/fake_app.dart';
import '../../test/support/places.dart';
import '../../test/support/sample_book.dart';

Widget phone(Widget app) => Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: <Widget>[
          Positioned.fill(child: app),
          const Positioned(
            left: 18,
            top: 10,
            child: IgnorePointer(
              child: Text('2:49',
                  style: TextStyle(
                      fontFamily: 'Inter',
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: Color(0xFF55524C))),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: phoneButtons,
            child: IgnorePointer(
              child: ColoredBox(
                color: const Color(0xCCF1F1F1),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: const <Widget>[
                    Icon(Icons.menu, size: 20, color: Color(0xFF777777)),
                    Icon(Icons.crop_square, size: 20, color: Color(0xFF777777)),
                    Icon(Icons.chevron_left, size: 24, color: Color(0xFF777777)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );

void main() {
  setUpAll(() async {
    await loadAppFonts();
    phoneFrame = phone;
  });
  tearDown(() => owedShowsToMe.value = false);

  testWidgets('pdf', (tester) async {
    await tester.runAsync(() async {
      final state = await loadState(sampleBook());
      final now = DateTime.now();
      final bytes = await statementsPdf(
          state, StatementPeriod.month(state.currentMonthKey, now),
          bookName: 'Personal');
      File('tool/shots/out/statements.pdf').writeAsBytesSync(bytes);
      File('tool/shots/out/statements.txt').writeAsStringSync(statementsText(
          state, StatementPeriod.month(state.currentMonthKey, now),
          bookName: 'Personal'));
    });
  });

  var n = 0;
  for (final place in places.entries) {
    final name = '${(++n).toString().padLeft(2, '0')}_'
        '${place.key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';
    testWidgets(place.key, (tester) async {
      await place.value(tester, await loadState(sampleBook()));
      await expectLater(find.byType(MaterialApp).first,
          matchesGoldenFile('out/$name.png'));
      await scrollToEnd(tester);
      await expectLater(find.byType(MaterialApp).first,
          matchesGoldenFile('out/${name}_end.png'));
    });
    if (!place.key.contains('sheet') && !place.key.contains('PIN')) {
      testWidgets('${place.key}, whole page', (tester) async {
        await place.value(tester, await loadState(sampleBook()));
        tester.view.physicalSize = const Size(1080, 5400);
        await settle(tester);
        await settle(tester);
        await expectLater(find.byType(MaterialApp).first,
            matchesGoldenFile('out/${name}_tall.png'));
      });
    }
  }
}
