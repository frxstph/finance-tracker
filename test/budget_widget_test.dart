import 'package:finance_tracker/domain/dates.dart';
import 'package:finance_tracker/domain/models.dart';
import 'package:finance_tracker/state/device_sync.dart';
import 'package:finance_tracker/ui/home_shell.dart';
import 'package:finance_tracker/ui/privacy.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'support/fake_app.dart';

// Made-up names and amounts.

const MethodChannel _window = MethodChannel('finance_tracker/window');

/// The budget widget: what the app sends it, and what tapping it opens.
void main() {
  setUpAll(loadAppFonts);
  tearDown(() => amountsHidden.value = false);

  final today = DateFormat('yyyy-MM-dd').format(DateTime.now());

  Future<Map<String, Object?>> sent(FakeRepository repo) async {
    final state = await loadState(repo);
    final sync = DeviceSync(state: state, lock: FakeLock(), prefs: FakePrefs());
    final data = sync.widgetData();
    sync.dispose();
    return data;
  }

  testWidgets('gets the budget and what is spent this month', (tester) async {
    final data = await sent(FakeRepository(
      settings: <String, String>{'everyday_budget': '1200000'},
      entries: <Entry>[
        Entry(id: 1, date: today, type: EntryType.daily, amount: 77500, note: 'Lunch', createdAt: ''),
        const Entry(
            id: 2, date: '2020-01-05', type: EntryType.daily, amount: 5000, note: 'Old', createdAt: ''),
      ],
    ));
    expect(data['budget'], '1200000');
    expect(data['budgetSpent'], '77500');
    expect(data['budgetMonth'], monthKey(DateTime.now()));
    expect(data['budgetHidden'], '0');
  });

  testWidgets('is told when there is no budget and when amounts are hidden',
      (tester) async {
    amountsHidden.value = true;
    final data = await sent(FakeRepository());
    expect(data['budget'], '0');
    expect(data['budgetHidden'], '1');
  });

  testWidgets('tapping it opens the budget over the Dashboard, once',
      (tester) async {
    String? action = 'budget';
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_window, (call) async {
      if (call.method != 'takeLaunch') return null;
      final a = action;
      action = null;
      return a;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_window, null));

    final state = await loadState(FakeRepository(
        settings: <String, String>{'everyday_budget': '1200000'}));
    await pumpApp(tester, state: state, home: const HomeShell());
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);

    action = 'budget';
    await messenger.handlePlatformMessage(
        _window.name,
        const StandardMethodCodec().encodeMethodCall(const MethodCall('launch')),
        (_) {});
    await settle(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
  });
}
