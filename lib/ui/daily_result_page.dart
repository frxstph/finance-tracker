import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../domain/daily_result.dart';
import '../state/app_state.dart';
import 'privacy.dart';
import 'theme.dart';

/// "+₱224" / "−₱410".
String plusMinusPeso(int c) => c >= 0 ? '+${peso(c)}' : peso(c);

/// Daily result: each day earns its share of your monthly income, minus its
/// share of bills and loans and what you spent. Green bars are plus days,
/// red are minus days; tap one to see it.
Future<void> showDailyResultPage(BuildContext context) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => const _DailyResultPage(),
  ));
}

class _DailyResultPage extends StatefulWidget {
  const _DailyResultPage();

  @override
  State<_DailyResultPage> createState() => _DailyResultPageState();
}

class _DailyResultPageState extends State<_DailyResultPage> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = AppScope.of(context);
    final r = state.dailyResultFor();
    final monthName = DateFormat('MMMM').format(
        DateTime(int.parse(r.month.substring(0, 4)), int.parse(r.month.substring(5, 7))));
    final isNow = r.days.isNotEmpty && r.days.length < r.daysInMonth;
    final pick = r.days.isEmpty
        ? null
        : r.days[(_picked ?? r.days.length - 1).clamp(0, r.days.length - 1)];
    final good = incomeColor(context);
    final bad = debtColor(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: scheme.onSurfaceVariant);

    Widget row(String label, String amount, Color color, [String? sub]) =>
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
                  Text(amount,
                      style: theme.textTheme.bodyLarge?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w700,
                          fontFeatures: tabularFigures)),
                ],
              ),
              if (sub != null) Text(sub, style: muted),
            ],
          ),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Daily result')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: <Widget>[
            if (r.incomeMonthly == 0)
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Add your monthly income in Monthly to see what each day '
                    'earns.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(isNow ? '$monthName so far' : monthName, style: muted),
                    const SizedBox(height: 2),
                    Text(
                      plusMinusPeso(r.total),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: r.total >= 0 ? good : bad,
                      ),
                    ),
                    Text(
                        '${r.plusDays} plus day${r.plusDays == 1 ? '' : 's'} · '
                        '${r.minusDays} minus day${r.minusDays == 1 ? '' : 's'}',
                        style: muted),
                    const SizedBox(height: 12),
                    if (r.days.isEmpty)
                      Text('Nothing yet this month.', style: muted)
                    else
                      _Bars(
                        days: r.days,
                        picked: r.days.indexOf(pick!),
                        good: good,
                        bad: bad,
                        line: scheme.outlineVariant,
                        ring: scheme.onSurface,
                        onPick: (i) {
                          HapticFeedback.selectionClick();
                          setState(() => _picked = i);
                        },
                      ),
                    if (r.days.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                                child: Text(
                                    DateFormat('d MMM').format(r.days.first.day),
                                    style: muted)),
                            Text(isNow ? 'Today' : DateFormat('d MMM').format(r.days.last.day),
                                style: muted),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (pick != null) ...<Widget>[
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '${DateFormat('EEE d MMM').format(pick.day)}'
                              '${isNow && pick == r.days.last ? ' (today)' : ''}',
                              style: theme.textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          Text(
                            plusMinusPeso(pick.net),
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: pick.net >= 0 ? good : bad,
                            ),
                          ),
                        ],
                      ),
                      row('Earned', plusMinusPeso(pick.earned), good,
                          'Your ${peso(r.incomeMonthly)} income ÷ ${r.daysInMonth} days'),
                      if (pick.extra > 0)
                        row('Extra money', plusMinusPeso(pick.extra), good,
                            'Came in this day'),
                      row('Bills and loans', plusMinusPeso(-pick.fixed), bad,
                          '${peso(r.fixedMonthly)} a month ÷ ${r.daysInMonth} days'),
                      row('Spent', plusMinusPeso(-pick.spent), bad),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'Each day you earn a share of your monthly income. What’s left '
                'after bills and spending is the day’s result. Tap a day.',
                style: muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Up bars for plus days, down bars for minus days, around a middle line.
class _Bars extends StatelessWidget {
  const _Bars({
    required this.days,
    required this.picked,
    required this.good,
    required this.bad,
    required this.line,
    required this.ring,
    required this.onPick,
  });

  final List<DayResult> days;
  final int picked;
  final Color good;
  final Color bad;
  final Color line;
  final Color ring;
  final ValueChanged<int> onPick;

  static const double _half = 70;

  @override
  Widget build(BuildContext context) {
    final mx = days.fold<int>(1, (m, d) => d.net.abs() > m ? d.net.abs() : m);
    return SizedBox(
      height: _half * 2,
      child: Stack(
        children: <Widget>[
          Positioned(
            left: 0,
            right: 0,
            top: _half,
            child: Container(height: 1, color: line),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < days.length; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == picked,
                    label: '${DateFormat('d MMM').format(days[i].day)}: '
                        '${plusMinusPeso(days[i].net)}',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onPick(i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: Column(
                          children: <Widget>[
                            SizedBox(
                              height: _half,
                              width: double.infinity,
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: days[i].net >= 0
                                    ? _bar(days[i].net, mx, good, i == picked,
                                        top: true)
                                    : null,
                              ),
                            ),
                            SizedBox(
                              height: _half,
                              width: double.infinity,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: days[i].net < 0
                                    ? _bar(days[i].net, mx, bad, i == picked,
                                        top: false)
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bar(int net, int mx, Color color, bool on, {required bool top}) {
    final h = (net.abs() / mx * (_half - 4)).clamp(3.0, _half - 2);
    const r = Radius.circular(3);
    return Container(
      height: h,
      width: double.infinity,
      decoration: BoxDecoration(
        color: color,
        borderRadius: top
            ? const BorderRadius.vertical(top: r)
            : const BorderRadius.vertical(bottom: r),
        border: on ? Border.all(color: ring, width: 2) : null,
      ),
    );
  }
}
