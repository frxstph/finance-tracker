import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/bulk_import.dart';
import '../domain/dates.dart';
import '../domain/money.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets/coin_pal.dart';
import 'widgets/dialogs.dart';
import 'widgets/save_pulse.dart';

/// Count my money: type what's in each account now. What went down is
/// saved as spending, spread over the days since the last count, so you
/// don't have to list each spend.
Future<void> showCountMoneyPage(BuildContext context) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => const _CountMoneyPage(),
  ));
}

class _CountMoneyPage extends StatefulWidget {
  const _CountMoneyPage();

  @override
  State<_CountMoneyPage> createState() => _CountMoneyPageState();
}

class _CountMoneyPageState extends State<_CountMoneyPage> {
  /// Cash (null) and each peso account, with what's typed for it.
  final Map<int?, TextEditingController> _fields =
      <int?, TextEditingController>{};
  bool _saving = false;

  List<(int?, String)> _accounts(AppState state) => <(int?, String)>[
        (null, 'Cash'),
        for (final a in state.accounts)
          if (a.id != null && !a.usd) (a.id, a.name),
      ];

  TextEditingController _field(int? id) =>
      _fields.putIfAbsent(id, TextEditingController.new);

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// What was typed, by account (blank ones left out: unchanged).
  Map<int?, int> _counted() => <int?, int>{
        for (final e in _fields.entries)
          if (parseCentavos(e.value.text) != null)
            e.key: parseCentavos(e.value.text)!,
      };

  Future<void> _save() async {
    final counted = _counted();
    if (counted.isEmpty) {
      showMessage(context, 'Type what’s in at least one.');
      return;
    }
    setState(() => _saving = true);
    final state = AppScope.read(context);
    try {
      final spent = await state.saveCount(counted);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      showSavePulse(context);
      Navigator.of(context).pop();
      showMessage(
          context,
          spent > 0
              ? 'Saved. ${formatPeso(spent)} counted as spending.'
              : 'Saved. Nothing spent since last time.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = AppScope.of(context);
    final rows = _accounts(state);
    final counted = _counted();
    var spent = 0;
    var more = 0;
    for (final e in counted.entries) {
      final d = state.balanceOf(e.key) - e.value;
      if (d > 0) spent += d;
      if (d < 0) more -= d;
    }
    final last = state.lastCountDay;
    final lastDay =
        last != null && isValidDateKey(last) ? parseDateKey(last) : null;
    final today = DateTime.now();
    final days = lastDay == null
        ? 1
        : (DateTime(today.year, today.month, today.day)
                    .difference(lastDay)
                    .inDays)
                .clamp(1, 14);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: scheme.onSurfaceVariant);

    return Scaffold(
      appBar: AppBar(title: const Text('Count my money')),
      body: SafeArea(
        top: false,
        child: Column(
          children: <Widget>[
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 10),
                    child: Text('Type what’s in each one right now. Leave '
                        'one blank if it didn’t change.',
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                  ),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Column(
                      children: <Widget>[
                        for (var i = 0; i < rows.length; i++) ...<Widget>[
                          if (i > 0) const Divider(height: 1, indent: 16),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(rows[i].$2,
                                          style: theme.textTheme.titleMedium),
                                      Text(
                                          'Was ${formatPeso(state.balanceOf(rows[i].$1))}',
                                          style: muted),
                                    ],
                                  ),
                                ),
                                SizedBox(
                                  width: 130,
                                  child: TextField(
                                    controller: _field(rows[i].$1),
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    textAlign: TextAlign.end,
                                    style: const TextStyle(
                                      fontFamily: displayFont,
                                      fontFamilyFallback: fontFallback,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 18,
                                    ),
                                    onChanged: (_) => setState(() {}),
                                    decoration: const InputDecoration(
                                      hintText: '₱',
                                      isDense: true,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (counted.isNotEmpty)
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              lastDay == null
                                  ? 'Your first count'
                                  : 'Since you last counted '
                                      '(${shortDayLabel(lastDay)})',
                              style: muted,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              spent > 0
                                  ? '${formatPeso(spent)} spent'
                                  : 'Nothing spent',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: spent > 0 ? debtColor(context) : null,
                              ),
                            ),
                            const SizedBox(height: 6),
                            if (spent > 0)
                              Text(
                                days > 1
                                    ? 'About ${formatPeso(spent ~/ days ~/ 100 * 100)} '
                                        'a day. Saved as spending over those '
                                        '$days days, so you don’t have to list '
                                        'each one.'
                                    : 'Saved as today’s spending, so you don’t '
                                        'have to list each one.',
                                style: theme.textTheme.bodyMedium,
                              ),
                            if (more > 0) ...<Widget>[
                              const SizedBox(height: 6),
                              Text(
                                '${formatPeso(more)} more than before. Saved as '
                                'a correction, not as income.',
                                style: theme.textTheme.bodyMedium,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
                      child: Row(
                        children: <Widget>[
                          const CoinPal(size: 48, mood: CoinPalMood.wink),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Money that came in or bills you paid? Add '
                              'those first so they’re not counted as '
                              'spending.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 54,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: const Text(
                    'Save',
                    style: TextStyle(
                      fontFamily: displayFont,
                      fontFamilyFallback: fontFallback,
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
