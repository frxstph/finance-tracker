import 'dates.dart';
import 'models.dart';
import 'money.dart';

/// A bill or loan payment expected on [date].
class DueItem {
  const DueItem({required this.date, required this.label, required this.amount});

  final DateTime date;
  final String label;

  /// Positive centavos.
  final int amount;
}

/// One phone notification to show at [at].
class Reminder {
  const Reminder({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    this.action,
    this.button,
    this.buttonAction,
    this.dismiss,
  });

  /// Stable per day and kind: yyyymmdd × 10 + 1 (the evening before),
  /// + 2 (the morning of), + 3 (payday nudge) or + 4 (night check-in).
  final int id;
  final DateTime at;
  final String title;
  final String body;

  /// What tapping it opens: "add", "monthly"… (null = the app as it was).
  final String? action;

  /// An optional button on the notification and what it opens.
  final String? button;
  final String? buttonAction;

  /// A second button that only closes the notification ("Nothing today").
  final String? dismiss;
}

int _dayId(DateTime d, int kind) =>
    (d.year * 10000 + d.month * 100 + d.day) * 10 + kind;

/// Payday nudges: at [hour] on the day each monthly income is due, for this
/// month and the next, unless it was already marked received that month.
/// Incomes due the same day share one notification. Tapping opens Monthly,
/// where "Received" is.
List<Reminder> paydayReminders(
  List<IncomeSource> incomes,
  List<Entry> entries,
  DateTime now, {
  int hour = 8,
}) {
  final received = <String>{
    for (final e in entries)
      if (e.type == EntryType.income && e.incomeId != null && e.date.length >= 7)
        '${e.incomeId}:${e.date.substring(0, 7)}',
  };
  final byDay = <DateTime, List<IncomeSource>>{};
  for (var m = 0; m < 2; m++) {
    final first = DateTime(now.year, now.month + m);
    final last = DateTime(first.year, first.month + 1, 0).day;
    final month = monthKey(first);
    for (final i in incomes) {
      if (!i.active || i.id == null || i.amount <= 0) continue;
      if (received.contains('${i.id}:$month')) continue;
      final day = DateTime(first.year, first.month, i.day.clamp(1, last));
      if (!DateTime(day.year, day.month, day.day, hour).isAfter(now)) continue;
      byDay.putIfAbsent(day, () => <IncomeSource>[]).add(i);
    }
  }
  final keys = byDay.keys.toList()..sort();
  return <Reminder>[
    for (final day in keys)
      () {
        final list = byDay[day]!;
        final total = list.fold<int>(0, (s, i) => s + i.amount);
        final names = list.length == 1
            ? list.single.name
            : '${list.sublist(0, list.length - 1).map((i) => i.name).join(', ')} '
                'and ${list.last.name}';
        return Reminder(
          id: _dayId(day, 3),
          at: DateTime(day.year, day.month, day.day, hour),
          title: '$names came in?',
          body: '${formatPeso(total)} is due today. Tap to mark it received.',
          action: 'monthly',
        );
      }(),
  ];
}

/// Night check-ins: at [minutes] after midnight on each of the next [days]
/// days, skipping a day that already has a daily or one-time spend.
List<Reminder> checkInReminders(
  List<Entry> entries,
  DateTime now, {
  int minutes = 21 * 60,
  int days = 7,
}) {
  final spentOn = <String>{
    for (final e in entries)
      if (e.type == EntryType.daily || e.type == EntryType.oneTime) e.date,
  };
  final out = <Reminder>[];
  for (var d = 0; d < days; d++) {
    final day = DateTime(now.year, now.month, now.day + d);
    final at = DateTime(day.year, day.month, day.day, minutes ~/ 60, minutes % 60);
    if (!at.isAfter(now) || spentOn.contains(dateKey(day))) continue;
    out.add(Reminder(
      id: _dayId(day, 4),
      at: at,
      title: 'Did you spend anything today?',
      body: 'A quick add keeps Safe to spend right.',
      action: 'add',
      button: 'Add a spend',
      buttonAction: 'add',
      dismiss: 'Nothing today',
    ));
  }
  return out;
}

/// "Meralco ₱2,350, Joint loan ₱4,462 and 2 more (₱9,100 in all)".
String describeDues(List<DueItem> items) {
  final shown = items.take(3).map((i) => '${i.label} ${formatPeso(i.amount)}');
  var text = shown.join(', ');
  if (items.length > 3) text += ' and ${items.length - 3} more';
  if (items.length > 1) {
    final total = items.fold<int>(0, (sum, i) => sum + i.amount);
    text += ' (${formatPeso(total)} in all)';
  }
  return text;
}

/// Reminders for [dues]: one the evening before ([eveningHour]) and one
/// the morning of ([morningHour]) each day something is due, items on the
/// same day grouped into one notification. Only times after [now] and
/// within [days] days are kept.
List<Reminder> buildReminders(
  List<DueItem> dues,
  DateTime now, {
  int eveningHour = 18,
  int morningHour = 8,
  int days = 35,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final last = today.add(Duration(days: days));
  final byDay = <DateTime, List<DueItem>>{};
  for (final d in dues) {
    final day = DateTime(d.date.year, d.date.month, d.date.day);
    if (day.isBefore(today) || day.isAfter(last) || d.amount <= 0) continue;
    byDay.putIfAbsent(day, () => <DueItem>[]).add(d);
  }
  final out = <Reminder>[];
  final keys = byDay.keys.toList()..sort();
  for (final day in keys) {
    final items = byDay[day]!..sort((a, b) => b.amount.compareTo(a.amount));
    final base = (day.year * 10000 + day.month * 100 + day.day) * 10;
    final body = describeDues(items);
    final evening = DateTime(day.year, day.month, day.day - 1, eveningHour);
    if (evening.isAfter(now)) {
      out.add(Reminder(
        id: base + 1,
        at: evening,
        title: 'Due tomorrow',
        body: body,
      ));
    }
    final morning = DateTime(day.year, day.month, day.day, morningHour);
    if (morning.isAfter(now)) {
      out.add(Reminder(
        id: base + 2,
        at: morning,
        title: 'Due today',
        body: body,
      ));
    }
  }
  return out;
}

/// Last month's everyday spending stayed inside the budget: worth a cheer
/// once, the first time the app opens in the new month. Null when there's
/// no budget, nothing was spent, it went over, or it was cheered already
/// ([cheeredMonth]).
({String month, int spent})? budgetWin({
  required Iterable<Entry> entries,
  required int? budget,
  required DateTime now,
  String? cheeredMonth,
}) {
  if (budget == null || budget <= 0) return null;
  final month = monthKey(DateTime(now.year, now.month - 1));
  if (cheeredMonth == month) return null;
  var spent = 0;
  for (final e in entries) {
    if ((e.type == EntryType.daily || e.type == EntryType.oneTime) &&
        e.date.startsWith(month)) {
      spent += e.amount;
    }
  }
  if (spent <= 0 || spent > budget) return null;
  return (month: month, spent: spent);
}
