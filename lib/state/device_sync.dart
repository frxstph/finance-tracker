import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../data/app_prefs.dart';
import '../data/device_bridge.dart';
import '../domain/money.dart';
import '../domain/reminders.dart';
import 'app_state.dart';
import 'lock_controller.dart';
import '../ui/privacy.dart';

/// Keeps the phone's side up to date: the home screen widget and the
/// scheduled reminders (due dates, payday nudge, night check-in). Runs a second after anything changes, and
/// whenever the app comes back to the front (the date may have changed).
class DeviceSync {
  DeviceSync({required this.state, required this.lock, required this.prefs}) {
    state.addListener(_soon);
    lock.addListener(_soon);
    prefs.addListener(_soon);
    _lifecycle = AppLifecycleListener(onResume: _soon);
    _soon();
  }

  final AppState state;
  final LockController lock;
  final AppPrefs prefs;
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  String? _lastWidget;
  String? _lastReminders;

  void _soon() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 1), _push);
  }

  Future<void> _push() async {
    if (!state.loaded) return;
    final widget = widgetData();
    final w = jsonEncode(widget);
    if (w != _lastWidget) {
      _lastWidget = w;
      await DeviceBridge.updateWidget(widget);
    }
    final now = DateTime.now();
    final reminders = <Reminder>[
      if (prefs.reminders) ...<Reminder>[
        ...buildReminders(state.upcomingDues, now),
        ...await _budgetReminder(),
      ],
      if (prefs.paydayNudge)
        ...paydayReminders(state.incomes, state.allEntries, now),
      if (prefs.checkIn)
        ...checkInReminders(state.allEntries, now,
            minutes: prefs.checkInMinutes),
    ];
    final list = <Map<String, Object?>>[
      for (final r in reminders)
        <String, Object?>{
          'id': r.id,
          'at': r.at.millisecondsSinceEpoch,
          'title': r.title,
          'body': r.body,
          if (r.action != null) 'action': r.action,
          if (r.button != null) 'button': r.button,
          if (r.buttonAction != null) 'buttonAction': r.buttonAction,
          if (r.dismiss != null) 'dismiss': r.dismiss,
        },
    ];
    final rj = jsonEncode(list);
    if (rj != _lastReminders) {
      _lastReminders = rj;
      await DeviceBridge.setReminders(list);
    }
  }

  /// One reminder a month when daily and one-time spending reaches 80% of
  /// the everyday budget (if the budget asks for it). Kept in the list for
  /// the rest of the month so later pushes don't cancel it before it shows.
  Future<List<Reminder>> _budgetReminder() async {
    if (!state.budgetWarn) return const <Reminder>[];
    final b = state.budgetNow;
    if (b == null) return const <Reminder>[];
    final now = DateTime.now();
    final month = DateFormat('yyyy-MM').format(now);
    var at = state.budgetWarnedMonth == month ? state.budgetWarnAt : null;
    if (at == null) {
      if (!b.nearly && !b.over) return const <Reminder>[];
      at = now.add(const Duration(seconds: 20)).millisecondsSinceEpoch;
      await state.markBudgetWarned(month, at);
    }
    return <Reminder>[
      Reminder(
        id: (now.year * 100 + now.month) * 10 + 9,
        at: DateTime.fromMillisecondsSinceEpoch(at),
        title: 'Everyday budget nearly used',
        body: b.over
            ? '${formatPeso(b.overBy)} over this month’s budget.'
            : '${formatPeso(b.left)} left of ${formatPeso(b.budget)} this '
                'month.',
      ),
    ];
  }

  /// What the widgets show: the Safe to spend amount ("₱650" + "a day"),
  /// the date it's from, the next payday (the widget counts the days
  /// itself) and the next bill or loan payment due. Amounts show as ₱••••
  /// while they're hidden in the app (the eye).
  Map<String, Object?> widgetData() {
    final s = state.safeToSpendNow;
    final perDay = s.perDay ~/ 100 * 100;
    final String big;
    final String suffix;
    final String tone;
    var title = 'Safe to spend';
    final b = state.budgetNow;
    if (s.short) {
      // The number first: how much you'll be short.
      big = formatPeso(-s.budget ~/ 100 * 100);
      suffix = 'short';
      tone = 'red';
    } else if (b != null && b.over) {
      title = 'Everyday budget';
      big = formatPeso(b.overBy);
      suffix = 'over budget';
      tone = 'orange';
    } else if (perDay == 0) {
      big = 'Nothing';
      suffix = 'spare';
      tone = 'orange';
    } else {
      big = formatPeso(perDay);
      suffix = 'a day';
      tone = 'green';
    }
    final now = DateTime.now();
    final hide = amountsHidden.value && big.startsWith(RegExp(r'[-−]?₱'));
    return <String, Object?>{
      'title': title,
      'big': hide ? hiddenPeso : big,
      'suffix': suffix,
      'tone': tone,
      'payday': s.paydayName == null
          ? null
          : DateFormat('yyyy-MM-dd').format(s.payday),
      'date': DateFormat('EEE d MMM').format(now),
      'nextDue': nextDueText(state.upcomingDues, now),
      // The Everyday budget widget, in centavos; "0" when none is set. It
      // works out the days and the amount a day itself.
      'budget': '${b?.budget ?? 0}',
      'budgetSpent': '${b?.spent ?? 0}',
      'budgetMonth': DateFormat('yyyy-MM').format(now),
      'budgetHidden': amountsHidden.value ? '1' : '0',
    };
  }

  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    state.removeListener(_soon);
    lock.removeListener(_soon);
    prefs.removeListener(_soon);
  }
}

/// "Next: Water · Tue" for the soonest item due today or later; null when
/// nothing is due.
String? nextDueText(List<DueItem> dues, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  DueItem? next;
  for (final d in dues) {
    final day = DateTime(d.date.year, d.date.month, d.date.day);
    if (day.isBefore(today)) continue;
    if (next == null || day.isBefore(next.date)) next = d;
  }
  if (next == null) return null;
  final day = DateTime(next.date.year, next.date.month, next.date.day);
  final diff = day.difference(today).inDays;
  final when = diff == 0
      ? 'Today'
      : diff == 1
          ? 'Tomorrow'
          : diff < 7
              ? DateFormat('EEE').format(day)
              : DateFormat('d MMM').format(day);
  return 'Next: ${next.label} · $when';
}
