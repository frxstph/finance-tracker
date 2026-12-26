import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../domain/models.dart';
import '../domain/calc.dart';
import '../domain/dates.dart';
import '../domain/summary.dart';
import '../domain/weeks.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'home_shell.dart';
import 'money_page.dart';
import 'owed_page.dart';
import 'pay_pages.dart';
import 'money_sheets.dart';
import 'budget_sheet.dart';
import 'widgets/due_day_nudge.dart';
import 'widgets/info_card.dart';
import 'widgets/spending_card.dart';
import 'widgets/stat_card.dart';
import 'widgets/parallax_header.dart';
import 'widgets/pinned_month_bar.dart';
import 'widgets/tab_scroll.dart';
import 'privacy.dart';
import 'widgets/dialogs.dart';
import 'privacy_gate.dart';
import '../state/books_controller.dart';
import '../state/money_summary.dart';
import '../domain/money.dart';
import '../data/app_prefs.dart';
import 'daily_result_page.dart';
import 'count_money_page.dart';
import 'statements_page.dart';

/// Home screen. "Today" shows the selected month as recorded; "Plan ahead"
/// shows where cash and net position land if every expected income arrives
/// and every bill and loan payment is made, month by month up to the
/// selected one.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, required this.planAhead});

  /// Today (false) or Plan ahead (true). The tab bar owns it, so pressing
  /// Dashboard can go back to Today.
  final ValueNotifier<bool> planAhead;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  bool get _forecast => widget.planAhead.value;

  void _onPlanAhead() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.planAhead.addListener(_onPlanAhead);
  }

  @override
  void dispose() {
    widget.planAhead.removeListener(_onPlanAhead);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!state.loaded) {
      return const Center(child: CircularProgressIndicator());
    }
    final theme = Theme.of(context);
    final forecast = _forecast ? state.forecast : null;

    return PinnedMonthBar(
      child: TabScroll(
        tab: 0,
        builder: (scroll) => ListView(
      controller: scroll,
      padding: const EdgeInsets.only(bottom: 96),
      children: <Widget>[
        ParallaxHeader(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: <Widget>[
                    ChoiceChip(
                      label: const Text('Today'),
                      selected: !_forecast,
                      onSelected: (_) => widget.planAhead.value = false,
                    ),
                    ChoiceChip(
                      avatar: const Icon(Icons.auto_graph, size: 18),
                      label: const Text('Plan ahead'),
                      selected: _forecast,
                      onSelected: (_) => widget.planAhead.value = true,
                    ),
                  ],
                ),
              ),
              // Today's date only on the current month: beside another
              // month it reads like a date in that month.
              if (AppScope.of(context).monthKeyValue ==
                  AppScope.of(context).currentMonthKey) ...<Widget>[
                const SizedBox(width: 8),
                const _TodayDate(),
              ],
            ],
          ),
        ),
            ],
          ),
        ),
        if (_forecast)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'If your monthly income comes in and every bill and loan is '
              'paid on time.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const DueDayNudge(),
        if (_forecast && forecast == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'This month is over, so this shows what actually happened.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (forecast != null) ...<Widget>[
          _ForecastCards(f: forecast),
          const SizedBox(height: 8),
          _ForecastSteps(
            f: forecast,
            projectedStart: forecast.month != state.currentMonthKey,
          ),
          const SizedBox(height: 8),
          _WeekBlocksCard(
            month: forecast.month,
            blocks: state.weeksFor(forecast),
          ),
        ] else ...<Widget>[
          if (state.monthKeyValue == state.currentMonthKey)
            const _OwedToSavingsCard(),
          if (state.monthKeyValue == state.currentMonthKey &&
              PrefsScope.of(context).countMode) ...<Widget>[
            _PaydayCard(s: state.safeToSpendNow),
            _CanIBuyCard(s: state.safeToSpendNow),
            const _CountAndTodayTiles(),
          ] else if (state.monthKeyValue == state.currentMonthKey) ...<Widget>[
            _SafeToSpendCard(
              s: state.safeToSpendNow,
              missingDueDays: state.missingDueDays,
            ),
            const _TodayResultCard(),
          ],
          if (state.monthKeyValue == state.currentMonthKey &&
              state.budget != null)
            const _BudgetCard(),
          const _NowCards(),
          const _StatementsCard(),
        ],
        const _CopySummaryButton(),
      ],
        ),
      ),
    );
  }
}

/// Count mode: "Will I make it to payday?" Yes or No, and what can be
/// spared each day after every bill.
class _PaydayCard extends StatelessWidget {
  const _PaydayCard({required this.s});

  final SafeToSpend s;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final perDay = s.perDay ~/ 100 * 100;
    final noPlan = !s.short && perDay == 0;
    final answer = s.short ? 'No' : (noPlan ? 'Just barely' : 'Yes');
    final line = s.short
        ? 'You’d run ${peso(-s.budget ~/ 100 * 100)} short before payday, even '
            'if every bill is paid on time.'
        : noPlan
            ? 'Nothing to spare until payday after your bills.'
            : '${peso(perDay)} a day to spare for ${s.days} '
                'day${s.days == 1 ? '' : 's'}, after every bill.';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Semantics(
        container: true,
        child: Container(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF2B2A26) : const Color(0xFF1F1E1B),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'WILL I MAKE IT TO PAYDAY?',
                  style: TextStyle(
                    color: Color(0xFFD8D3C8),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  answer,
                  style: TextStyle(
                    fontFamily: displayFont,
                    fontFamilyFallback: fontFallback,
                    fontSize: 44,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                    color: s.short ? const Color(0xFFFF9A8F) : Colors.white,
                  ),
                ),
                const SizedBox(height: 6),
                Text(line,
                    style: const TextStyle(
                        color: Color(0xFFE9E5DC), fontSize: 15, height: 1.35)),
              ],
            ),
          ),
      ),
    );
  }
}

/// Count mode: type a price, see if it fits before payday.
class _CanIBuyCard extends StatefulWidget {
  const _CanIBuyCard({required this.s});

  final SafeToSpend s;

  @override
  State<_CanIBuyCard> createState() => _CanIBuyCardState();
}

class _CanIBuyCardState extends State<_CanIBuyCard> {
  final TextEditingController _price = TextEditingController();

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final price = parseCentavos(_price.text);
    final after =
        price == null || price <= 0 ? null : safeAfterSpending(widget.s, price);
    final ok = after != null && after.short == 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('Can I buy it?',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              TextField(
                controller: _price,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                  fontFamily: displayFont,
                  fontFamilyFallback: fontFallback,
                  fontWeight: FontWeight.w700,
                  fontSize: 20,
                ),
                decoration: const InputDecoration(
                  hintText: 'How much is it?',
                  prefixText: '₱ ',
                ),
              ),
              if (after != null) ...<Widget>[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    color: ok
                        ? scheme.secondaryContainer
                        : scheme.errorContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        ok ? 'Yes, you can' : 'Not before payday',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: ok ? scheme.primary : scheme.onErrorContainer,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        ok
                            ? 'You’d still have ${peso(after.perDay ~/ 100 * 100)} '
                                'a day until payday.'
                            : 'You’d run ${peso(after.short)} short. Payday is in '
                                '${widget.s.days} day${widget.s.days == 1 ? '' : 's'}.',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Count mode: when money was last counted, and today's result.
class _CountAndTodayTiles extends StatelessWidget {
  const _CountAndTodayTiles();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    final last = state.lastCountDay;
    String when = 'Not yet';
    if (last != null && isValidDateKey(last)) {
      final now = DateTime.now();
      final d = DateTime(now.year, now.month, now.day)
          .difference(parseDateKey(last))
          .inDays;
      when = d <= 0 ? 'Today' : (d == 1 ? 'Yesterday' : '$d days ago');
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: _SmallTile(
                icon: Icons.savings_outlined,
                label: 'Last count',
                value: when,
                link: 'Count now ›',
                onTap: () => showCountMoneyPage(context),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: _todayTile(context, theme, state)),
          ],
        ),
      ),
    );
  }
}

Widget _todayTile(BuildContext context, ThemeData theme, AppState state) {
  final r = state.dailyResultFor(state.currentMonthKey);
  final today = r.last;
  return _SmallTile(
    icon: Icons.trending_up,
    label: 'Today',
    value: today == null ? '—' : plusMinusPeso(today.net),
    valueColor: today == null
        ? null
        : (today.net >= 0 ? incomeColor(context) : debtColor(context)),
    link: '${DateFormat('MMMM').format(DateTime.now())} ${plusMinusPeso(r.total)} ›',
    onTap: () => showDailyResultPage(context),
  );
}

/// Log mode: today's result under Safe to spend, one tap to the month.
class _TodayResultCard extends StatelessWidget {
  const _TodayResultCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    if (state.incomes.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: _todayTile(context, theme, state),
    );
  }
}

class _SmallTile extends StatelessWidget {
  const _SmallTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.link,
    required this.onTap,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final String link;
  final VoidCallback onTap;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(icon, size: 18, color: scheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(label,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(value,
                  style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700, color: valueColor)),
              const SizedBox(height: 2),
              Text(link,
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.primary, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Copies a plain-text money summary to paste into an AI chat. Asks for
/// the fingerprint or PIN first while amounts are hidden.
class _CopySummaryButton extends StatelessWidget {
  const _CopySummaryButton();

  Future<void> _copy(BuildContext context) async {
    if (amountsHidden.value && !await confirmShowAmounts(context)) return;
    if (!context.mounted) return;
    final text = moneySummaryText(
      AppScope.read(context),
      bookName: BooksScope.read(context).active.name,
    );
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.lightImpact();
    if (context.mounted) {
      showMessage(context, 'Copied. Paste it into an AI chat.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        children: <Widget>[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => _copy(context),
            icon: const Icon(Icons.content_copy, size: 18),
            label: const Text('Copy my money summary'),
          ),
          const SizedBox(height: 6),
          Text(
            'Paste it into an AI chat so it knows where you stand.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Today's date, "22" over "Sun", at the end of the Today / Plan ahead row.
/// Shown only while the current month is on screen.
class _TodayDate extends StatelessWidget {
  const _TodayDate();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final day = DateFormat('EEE').format(now);
    return Semantics(
      label: 'Today is ${DateFormat('EEEE d MMMM').format(now)}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '${now.day}',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
          ),
          Text(
            day,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Safe to spend, said in one sentence: "₱650 a day until payday" or
/// "Hold off spending: you'll be ₱6,458 short around 1–7 Dec". Tap for how
/// it is worked out.
class _SafeToSpendCard extends StatelessWidget {
  const _SafeToSpendCard({required this.s, required this.missingDueDays});

  final SafeToSpend s;
  final int missingDueDays;

  String get _payday {
    final name = s.paydayName;
    return name == null
        ? 'the end of the month'
        : '$name on the ${ordinalDay(s.payday.day)}';
  }

  /// "before payday" or "around 1–7 Dec".
  String get _where {
    if (s.free <= s.lowestAhead) return 'before payday';
    final mon = shortMonthLabel(s.lowestMonth).split(' ').first;
    return 'around ${s.lowestFirstDay}–${s.lowestLastDay} $mon';
  }

  void _explain(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        Widget line(String label, String value,
            {Color? color, bool bold = false}) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: <Widget>[
                Expanded(child: Text(label)),
                Text(
                  value,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontFeatures: tabularFigures,
                    color: color,
                    fontWeight: bold ? FontWeight.w700 : null,
                  ),
                ),
              ],
            ),
          );
        }

        final laterIsLower = s.lowestAhead < s.free;
        final mon = shortMonthLabel(s.lowestMonth).split(' ').first;
        return AlertDialog(
          title: const Text('How this is worked out'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                line('Cash now', peso(s.cashNow),
                    color: balanceColor(dialogContext, s.cashNow)),
                line('Due before payday', signedPeso(-s.dueBeforePayday),
                    color: flowColor(dialogContext, -s.dueBeforePayday)),
                const Divider(),
                line('Left before payday', peso(s.free),
                    color: balanceColor(dialogContext, s.free)),
                if (laterIsLower) ...<Widget>[
                  line(
                    'Lowest later (${s.lowestFirstDay}–${s.lowestLastDay} $mon)',
                    peso(s.lowestAhead),
                    color: balanceColor(dialogContext, s.lowestAhead),
                  ),
                  Text(
                    'Even after payday, bills in that week bring your cash '
                    'down to this, so the app plans around it.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                const Divider(),
                if (s.short)
                  line('Short by', peso(-s.budget),
                      color: debtColor(dialogContext), bold: true)
                else ...<Widget>[
                  line('You can spend', peso(s.budget), bold: true),
                  line('Each day for ${s.days} '
                      '${s.days == 1 ? 'day' : 'days'}',
                      peso(s.perDay),
                      color: s.perDay > 0 ? incomeColor(dialogContext) : null,
                      bold: true),
                ],
                const SizedBox(height: 12),
                Text(
                  s.short
                      ? 'To fix it: spend only on essentials, move a payment '
                          'later, or add income you expect.'
                      : 'Spend up to this each day and every bill and loan '
                          'payment until the end of next month is still '
                          'covered.',
                  style: theme.textTheme.bodyMedium,
                ),
                if (missingDueDays > 0) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    '$missingDueDays ${missingDueDays == 1 ? 'item has' : 'items have'} '
                    'no due day and ${missingDueDays == 1 ? 'is' : 'are'} '
                    'counted on the 1st. Set due days for a truer number.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: billsColor(dialogContext)),
                  ),
                ],
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  /// "Payday in 8 days", "Payday tomorrow", "Payday today"; null when
  /// there is no monthly income to count down to.
  String? get _countdown {
    if (s.paydayName == null) return null;
    if (s.days <= 0) return 'Payday today';
    if (s.days == 1) return 'Payday tomorrow';
    return 'Payday in ${s.days} days';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final short = s.short;
    // A daily budget reads better in whole pesos; round down to stay safe.
    final perDay = s.perDay ~/ 100 * 100;
    final nothing = !short && perDay == 0;
    final color = short
        ? debtColor(context)
        : nothing
            ? billsColor(context)
            : incomeColor(context);
    final String headline;
    final String sentence;
    if (short) {
      headline = '${peso(-s.budget ~/ 100 * 100)} short';
      sentence = 'Hold off spending. You’ll run short $_where, even if '
          'every bill is paid on time.';
    } else if (nothing) {
      headline = 'Nothing spare';
      sentence = 'Everything you have is needed until $_payday.';
    } else {
      headline = '${peso(perDay)} a day';
      sentence = s.keptForLater > 0
          ? 'Until $_payday. Bills after payday are already covered.'
          : 'Until $_payday, with all bills covered.';
    }
    final countdown = _countdown;
    // v1.27: a dark hero card, the one most important number on the page.
    final dark = theme.brightness == Brightness.dark;
    const ink = Color(0xFF1F1E1B);
    const soft = Color(0xFFD8D3C8);
    const mint = Color(0xFFA8E6C1);
    final Color numberColor = short
        ? const Color(0xFFFF9A8F)
        : nothing
            ? const Color(0xFFFFC27A)
            : Colors.white;
    final String chip = short
        ? 'Hold off spending'
        : nothing
            ? 'Nothing spare'
            : 'Bills covered';
    final Color chipBg = short
        ? const Color(0xFFFFD6D1)
        : nothing
            ? const Color(0xFFFFE3BF)
            : mint;
    final Color chipFg = short
        ? const Color(0xFF7A1B12)
        : nothing
            ? const Color(0xFF5C3300)
            : const Color(0xFF0F3D26);
    final bigStyle = theme.textTheme.displaySmall?.copyWith(
      fontSize: 50,
      fontWeight: FontWeight.w800,
      height: 1.05,
      color: numberColor,
      fontFeatures: tabularFigures,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Material(
        color: dark ? const Color(0xFF2B2A26) : ink,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _explain(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'SAFE TO SPEND',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: soft,
                          letterSpacing: 1.1,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (countdown != null)
                      Text(
                        countdown,
                        style: theme.textTheme.labelMedium
                            ?.copyWith(color: soft),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                if (!short && !nothing)
                  // The number glides to its new value after a spend.
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: perDay.toDouble()),
                    duration: MediaQuery.disableAnimationsOf(context) ||
                            amountsHidden.value
                        ? Duration.zero
                        : const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, _) => Text.rich(
                      TextSpan(children: <InlineSpan>[
                        TextSpan(
                          text: peso(v.round() ~/ 100 * 100),
                          style: bigStyle,
                        ),
                        TextSpan(
                          text: ' a day',
                          style: theme.textTheme.titleMedium
                              ?.copyWith(color: soft),
                        ),
                      ]),
                    ),
                  )
                else
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(headline, style: bigStyle),
                  ),
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: chipBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    chip,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: chipFg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  sentence,
                  style: theme.textTheme.bodyMedium?.copyWith(color: soft),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    style: TextButton.styleFrom(foregroundColor: mint),
                    onPressed: () => _explain(context),
                    child: const Text('See how ›'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Two rows of two equal cards.
class _CardGrid extends StatelessWidget {
  const _CardGrid({required this.cards});

  final List<Widget> cards;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: cards[0]),
              Expanded(child: cards[1]),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: cards[2]),
              Expanded(child: cards[3]),
            ],
          ),
        ],
      ),
    );
  }
}

/// Green when above zero, red when below, plain at zero.
Color? _signColor(BuildContext context, int v) =>
    v > 0 ? incomeColor(context) : (v < 0 ? debtColor(context) : null);

class _NowCards extends StatelessWidget {
  const _NowCards();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.summary;
    final accountCount = state.accounts.length + 1;
    final bills = s.payBillsLeft.length;
    final savings = s.savingsLeft.length;
    final leftParts = <String>[
      if (bills > 0) '$bills ${bills == 1 ? 'bill' : 'bills'}',
      if (savings > 0) '$savings savings',
      if (s.loanDueCount > 0)
        '${s.loanDueCount} ${s.loanDueCount == 1 ? 'loan' : 'loans'} due',
    ];
    final leftDetail = leftParts.isEmpty ? 'All paid' : leftParts.join(', ');
    return _CardGrid(cards: <Widget>[
      StatCard(
        label: 'Cash on hand',
        icon: Icons.account_balance_wallet_outlined,
        value: peso(s.cash),
        valueColor: _signColor(context, s.cash),
        detail: accountCount > 1 ? 'In $accountCount accounts ›' : 'Tap to see and count',
        onTap: () => showMoneyPage(context),
      ),
      StatCard(
        label: 'Still owed',
        icon: Icons.account_balance_outlined,
        value: peso(s.stillOwed),
        valueColor: s.stillOwed > 0 ? debtColor(context) : null,
        detail: state.iOwePeople > 0 ? 'Loans and people ›' : 'All loans ›',
        onTap: () {
          owedShowsToMe.value = false;
          HomeShell.showTab(context, 3);
        },
      ),
      StatCard(
        label: 'Left to pay',
        icon: Icons.receipt_long_outlined,
        value: peso(s.leftToPayAmount),
        valueColor: s.leftToPayAmount > 0 ? billsColor(context) : null,
        detail: '$leftDetail ›',
        onTap: () => _showLeftToPay(context),
      ),
      Builder(builder: (context) {
        final state = AppScope.of(context);
        final worth = state.balanceSheetAt(_monthEndOrToday(state)).netWorth;
        return StatCard(
          label: 'Net position',
          icon: Icons.balance_outlined,
          value: peso(worth),
          valueColor: _signColor(context, worth),
          detail: 'Balance sheet ›',
          onTap: () => showStatementsPage(context,
              tab: 2, month: state.monthKeyValue),
        );
      }),
    ]);
  }
}

/// The last day of the month open on Dashboard, or today if sooner.
String _monthEndOrToday(AppState state) {
  final m = parseMonthKey(state.monthKeyValue);
  final last = DateTime(m.year, m.month + 1, 0);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return dateKey(last.isAfter(today) ? today : last);
}

/// Financial statements: one line each for the income statement, cash flow
/// and balance sheet of the month open, each opening its statement.
class _StatementsCard extends StatelessWidget {
  const _StatementsCard();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final m = parseMonthKey(state.monthKeyValue);
    final from = dateKey(m);
    final to = _monthEndOrToday(state);
    if (to.compareTo(from) < 0) return const SizedBox.shrink();
    final income = state.incomeStatementFor(from, to);
    final cash = state.cashFlowFor(from, to);
    final worth = state.balanceSheetAt(to).netWorth;
    Widget row(String title, String hint, int amount, int tab,
        {bool plus = true}) {
      return InkWell(
        onTap: () => showStatementsPage(context,
            tab: tab, month: state.monthKeyValue),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Row(children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title,
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(fontWeight: FontWeight.w600)),
                  Text(hint,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            // Not Flexible: that would split the row in half and leave the
            // amount floating in the middle.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  plus && amount > 0 && !amountsHidden.value
                      ? '+${peso(amount)}'
                      : peso(amount),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFamily: displayFont,
                    fontFamilyFallback: fontFallback,
                    fontWeight: FontWeight.w800,
                    color: _signColor(context, amount),
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: scheme.onSurfaceVariant),
          ]),
        ),
      );
    }

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(children: <Widget>[
              Icon(Icons.description_outlined, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Financial statements',
                    style: theme.textTheme.titleMedium?.copyWith(
                        fontFamily: displayFont,
                        fontFamilyFallback: fontFallback,
                        fontWeight: FontWeight.w700)),
              ),
              Text(DateFormat('MMMM').format(m),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant)),
            ]),
            const SizedBox(height: 8),
            row('Income statement',
                income.netIncome >= 0 ? 'Net income' : 'Net loss',
                income.netIncome, 0),
            row('Cash flow', 'Net change in cash', cash.netChange, 1),
            row('Balance sheet', 'Net worth', worth, 2, plus: false),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const MonthPage()),
                ),
                child: const Text('Money in and out this month ›'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Left to pay: everything still due this month (bills, loan payments,
/// savings), each with its Pay or Set aside button.
Future<void> _showLeftToPay(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => const _LeftToPaySheet(),
  );
}

class _LeftToPaySheet extends StatelessWidget {
  const _LeftToPaySheet();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.summary;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    Widget heading(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 2),
          child: Text(t.toUpperCase(),
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: muted, fontWeight: FontWeight.w600)),
        );
    Widget row(String name, String sub, int amount, String action,
            VoidCallback onPressed) =>
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(sub),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(peso(amount),
                  style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: tabularFigures)),
              const SizedBox(width: 8),
              FilledButton.tonal(onPressed: onPressed, child: Text(action)),
            ],
          ),
        );
    final bills = s.payBillsLeft;
    final savings = s.savingsLeft;
    final loans = <MapEntry<Loan, int>>[
      for (final e in s.loanDues.entries)
        if (state.loanById(e.key) != null)
          MapEntry<Loan, int>(state.loanById(e.key)!, e.value),
    ];
    final nothing = bills.isEmpty && savings.isEmpty && loans.isEmpty;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: Text('Left to pay this month',
                  style: theme.textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
              child: Text(
                peso(s.leftToPayAmount),
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: s.leftToPayAmount > 0 ? billsColor(context) : null,
                  fontFeatures: tabularFigures,
                ),
              ),
            ),
            if (nothing)
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: Text('Everything is paid this month.'),
              ),
            if (bills.isNotEmpty) ...<Widget>[
              heading('Bills'),
              for (final st in bills)
                row(
                  st.bill.name,
                  st.left > 1 ? '${st.left} payments left' : 'This month',
                  st.leftAmount,
                  'Pay',
                  () => showPayBill(context, st.bill),
                ),
            ],
            if (loans.isNotEmpty) ...<Widget>[
              heading('Loans'),
              for (final l in loans)
                row(l.key.name, 'Due this month', l.value, 'Pay',
                    () => showPayLoan(context, l.key)),
            ],
            if (savings.isNotEmpty) ...<Widget>[
              heading('Savings'),
              for (final st in savings)
                row(
                  st.bill.name,
                  st.bill.keptIn.trim().isEmpty
                      ? 'This month'
                      : 'In ${st.bill.keptIn.trim()}',
                  st.leftAmount,
                  'Set aside',
                  () => showPayBill(context, st.bill),
                ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    HomeShell.showTab(context, 2);
                  },
                  child: const Text('Open the Monthly tab ›'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Net position, opened: how it is worked out, the month's money in and
/// out, and the Spending chart.
class MonthPage extends StatelessWidget {
  const MonthPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.summary;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    Widget line(String label, String value, Color? color) => Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            border: Border(
                top: BorderSide(color: theme.colorScheme.outlineVariant)),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(label,
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
              ),
              Text(value,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: color,
                    fontFeatures: tabularFigures,
                  )),
            ],
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(monthLabel(state.month))),
      body: SafeArea(top: false, child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        children: <Widget>[
          ParallaxHeader(child: Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Net position',
                      style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      peso(s.netPosition),
                      maxLines: 1,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: _signColor(context, s.netPosition),
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  line('Cash on hand', peso(s.cash), null),
                  line('Bills and savings left', '−${peso(s.billsLeftAmount)}',
                      s.billsLeftAmount > 0 ? billsColor(context) : null),
                  line('Still owed (loans and people)',
                      '−${peso(s.stillOwed)}',
                      s.stillOwed > 0 ? debtColor(context) : null),
                  const SizedBox(height: 6),
                  Text('What you’d have if every bill and debt were paid '
                      'today.',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                ],
              ),
            ),
          )),
          const SizedBox(height: 8),
          const _BreakdownCard(),
          const SizedBox(height: 8),
          const SpendingCard(),
        ],
      )),
    );
  }
}

class _ForecastCards extends StatelessWidget {
  const _ForecastCards({required this.f});

  final ForecastMonth f;

  @override
  Widget build(BuildContext context) {
    return _CardGrid(cards: <Widget>[
      StatCard(
        label: 'Month-end cash',
        icon: Icons.account_balance_wallet_outlined,
        value: peso(f.endCash),
        valueColor: _signColor(context, f.endCash),
        detail: 'After all bills',
      ),
      StatCard(
        label: 'Loans left',
        icon: Icons.account_balance_outlined,
        value: peso(f.owedAfter),
        valueColor: f.owedAfter > 0 ? debtColor(context) : null,
        detail: 'After this month',
      ),
      StatCard(
        label: 'Pay to come',
        icon: Icons.arrow_downward,
        value: peso(f.incomeToCome),
        valueColor: f.incomeToCome > 0 ? incomeColor(context) : null,
        detail: 'This month',
      ),
      StatCard(
        label: 'Net position',
        icon: Icons.balance_outlined,
        value: peso(f.netPosition),
        valueColor: _signColor(context, f.netPosition),
        detail: 'Cash minus loans',
      ),
    ]);
  }
}

/// The forecast as a sum: start, plus and minus each part, equals the end.
class _ForecastSteps extends StatelessWidget {
  const _ForecastSteps({required this.f, required this.projectedStart});

  final ForecastMonth f;
  final bool projectedStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style =
        theme.textTheme.bodyLarge?.copyWith(fontFeatures: tabularFigures);
    final bold = style?.copyWith(fontWeight: FontWeight.w600);

    // A flow line (+ green / − red) or, with balance, a dark total.
    Widget row(String label, int amount,
        {bool strong = false, bool balance = false}) {
      return ListTile(
        dense: true,
        title: Text(label, style: strong ? bold : null),
        trailing: Text(
          balance ? peso(amount) : signedPeso(amount),
          style: (strong ? bold : style)?.copyWith(
            color: balance
                ? balanceColor(context, amount)
                : flowColor(context, amount),
          ),
        ),
      );
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('How it adds up', style: theme.textTheme.titleSmall),
            ),
            row(projectedStart ? 'Cash at start (forecast)' : 'Cash at start',
                f.startCash,
                balance: true),
            if (f.recorded != 0)
              row('Already recorded this month', f.recorded),
            row('Income still to come', f.incomeToCome),
            row('Bills to pay', -f.billsToPay),
            row('Loan payments', -f.loanPayments),
            const Divider(indent: 16, endIndent: 16),
            row('Cash at month end', f.endCash, strong: true, balance: true),
          ],
        ),
      ),
    );
  }
}

/// "Plan ahead", block by block: 1–7, 8–14, 15–21, 22–end. Warns about the
/// first block that ends with cash below zero.
class _WeekBlocksCard extends StatelessWidget {
  const _WeekBlocksCard({required this.month, required this.blocks});

  final String month;
  final List<WeekBlock> blocks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final monthShort = shortMonthLabel(month).split(' ').first;
    final small = theme.textTheme.bodyMedium
        ?.copyWith(fontFeatures: tabularFigures);

    WeekBlock? short;
    for (final b in blocks) {
      if (!b.past && b.endCash < 0) {
        short = b;
        break;
      }
    }


    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Text('Week by week', style: theme.textTheme.titleSmall),
      ),
    ];

    final s = short;
    if (s != null) {
      final red = debtColor(context);
      children.add(Container(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: red.withAlpha(30),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.warning_amber_rounded, color: red, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Short by ${peso(-s.endCash)} on days '
                '${s.firstDay}–${s.lastDay}. Move a payment later or keep '
                'cash aside.',
                style: theme.textTheme.bodyMedium?.copyWith(color: red),
              ),
            ),
          ],
        ),
      ));
    }

    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      if (i > 0) {
        children.add(const Divider(indent: 16, endIndent: 16, height: 16));
      }
      final headerStyle = theme.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
        color: b.past ? muted : null,
      );
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Text(
          '${b.firstDay}–${b.lastDay} $monthShort${b.past ? ' · done' : ''}',
          style: headerStyle,
        ),
      ));
      final rows = <Widget>[
        if (b.recorded != 0)
          _weekRow(context, 'Already recorded', signedPeso(b.recorded), small,
              flowColor(context, b.recorded)),
        for (final item in b.items)
          _weekRow(
            context,
            item.dayKnown
                ? '${ordinalDay(item.day)} · ${item.label}'
                : '${item.label} · no due day',
            signedPeso(item.amount),
            small,
            flowColor(context, item.amount),
          ),
      ];
      if (rows.isEmpty) {
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
          child: Text('Nothing due', style: small?.copyWith(color: muted)),
        ));
      }
      children.addAll(rows);
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'Cash after',
                style: small?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              peso(b.endCash),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: tabularFigures,
                color: balanceColor(context, b.endCash),
              ),
            ),
          ],
        ),
      ));
    }
    children.add(const SizedBox(height: 8));

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }

  Widget _weekRow(BuildContext context, String label, String amount,
      TextStyle? style, Color? color) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 1, 16, 1),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: style?.copyWith(color: muted),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(amount, style: style?.copyWith(color: color)),
        ],
      ),
    );
  }
}

/// Everyday budget: what's left of this month's daily and one-time
/// budget, a bar, and a per-day pace; red and "over budget" past it.
class _BudgetCard extends StatelessWidget {
  const _BudgetCard();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final b = state.budget;
    if (b == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final color = b.over
        ? debtColor(context)
        : b.nearly
            ? billsColor(context)
            : incomeColor(context);
    final String line;
    if (b.over) {
      line = 'Daily and one-time spending is past this month’s budget.';
    } else if (b.daysLeft > 0) {
      line = '${peso(b.spent)} spent · ${b.daysLeft} '
          '${b.daysLeft == 1 ? 'day' : 'days'} left · about '
          '${peso(b.perDay)} a day';
    } else {
      line = '${peso(b.spent)} spent';
    }
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => showBudgetSheet(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.account_balance_wallet_outlined,
                      size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Everyday budget',
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                  Text('${peso(b.budget)} a month',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                ],
              ),
              const SizedBox(height: 8),
              Text.rich(
                TextSpan(
                  text: peso(b.over ? b.overBy : b.left),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: color,
                    fontFeatures: tabularFigures,
                  ),
                  children: <InlineSpan>[
                    TextSpan(
                      text: b.over ? '  over budget' : '  left',
                      style: theme.textTheme.titleSmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: b.used,
                  minHeight: 8,
                  color: color,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: 8),
              Text(line, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
            ],
          ),
        ),
      ),
    );
  }
}

/// "You owe Savings ₱2,000" after taking money out with "I'll put it
/// back". Later hides it until the app is opened again.
class _OwedToSavingsCard extends StatefulWidget {
  const _OwedToSavingsCard();

  @override
  State<_OwedToSavingsCard> createState() => _OwedToSavingsCardState();
}

class _OwedToSavingsCardState extends State<_OwedToSavingsCard> {
  static bool _hidden = false;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final funds = state.fundsOwed;
    if (_hidden || funds.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final fund = funds.first;
    final total = state.savingsOwedTotal;
    return InfoCard(
      icon: Icons.savings_outlined,
      iconColor: theme.colorScheme.primary,
      title: 'You owe Savings ${peso(total)}',
      body: funds.length == 1
          ? 'Taken from ${fund.name}. Put it back when you can.'
          : 'Taken from ${funds.length} savings. Put it back when you can.',
      actions: <InfoCardAction>[
        InfoCardAction('Put back', () => showPutBackDialog(context, fund)),
        InfoCardAction('Later', () => setState(() => _hidden = true),
            muted: true),
      ],
    );
  }
}

class _BreakdownCard extends StatelessWidget {
  const _BreakdownCard();

  static const List<EntryType> _order = <EntryType>[
    EntryType.income,
    EntryType.loanReceived,
    EntryType.bill,
    EntryType.oneTime,
    EntryType.daily,
    EntryType.loanPayment,
  ];

  String _label(EntryType t) {
    switch (t) {
      case EntryType.income:
        return 'Income';
      case EntryType.bill:
        return 'Bills';
      case EntryType.oneTime:
        return 'One-time';
      case EntryType.daily:
        return 'Daily';
      case EntryType.loanPayment:
        return 'Loan payments';
      case EntryType.loanReceived:
        return 'Loans received';
      case EntryType.adjustIn:
      case EntryType.adjustOut:
        return 'Adjustments';
      case EntryType.transfer:
        return 'Transfers';
      case EntryType.savingsTake:
      case EntryType.savingsBack:
        return 'From savings';
      case EntryType.lent:
      case EntryType.collected:
      case EntryType.borrowed:
      case EntryType.repaid:
        return 'Lent and borrowed';
    }
  }

  Widget _flowTile(
      BuildContext context, IconData icon, String label, int signed) {
    final theme = Theme.of(context);
    return ListTile(
      dense: true,
      leading: Icon(icon),
      title: Text(label),
      trailing: Text(
        signedPeso(signed),
        style: theme.textTheme.bodyLarge?.copyWith(
          fontFeatures: tabularFigures,
          color: flowColor(context, signed),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).summary;
    final theme = Theme.of(context);
    final amountStyle =
        theme.textTheme.bodyLarge?.copyWith(fontFeatures: tabularFigures);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('This month', style: theme.textTheme.titleSmall),
            ),
            for (final t in _order) ...<Widget>[
              _flowTile(
                context,
                iconForType(t),
                _label(t),
                t == EntryType.bill
                    ? -s.billsPaid
                    : t.isMoneyIn
                        ? (s.breakdown[t] ?? 0)
                        : -(s.breakdown[t] ?? 0),
              ),
              if (t == EntryType.bill && s.saved != 0)
                _flowTile(
                    context, Icons.savings_outlined, 'Savings', -s.saved),
              if (t == EntryType.bill && s.fromSavings != 0)
                _flowTile(context, Icons.savings_outlined, 'From savings',
                    s.fromSavings),
              if (t == EntryType.loanPayment && s.fromPeople != 0)
                _flowTile(context, Icons.handshake_outlined,
                    'Lent and borrowed', s.fromPeople),
            ],
            if (s.adjustments != 0)
              _flowTile(context, iconForType(EntryType.adjustIn),
                  _label(EntryType.adjustIn), s.adjustments),
            const Divider(indent: 16, endIndent: 16),
            ListTile(
              dense: true,
              title: Text('Net this month',
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(fontWeight: FontWeight.w600)),
              trailing: Text(
                signedPeso(s.monthChange),
                style: amountStyle?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: flowColor(context, s.monthChange),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
