import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus, XFile;

import '../domain/dates.dart';
import '../domain/money.dart';
import '../domain/statements.dart';
import '../state/app_state.dart';
import '../state/books_controller.dart';
import 'privacy.dart';
import 'privacy_gate.dart';
import 'theme.dart';
import 'widgets/dialogs.dart';

/// Opens the financial statements on [tab]: 0 Income statement, 1 Cash
/// flow, 2 Balance sheet.
Future<void> showStatementsPage(BuildContext context,
    {int tab = 0, String? month}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => StatementsPage(initialTab: tab, month: month),
  ));
}

String _key(DateTime d) => dateKey(d);

/// A month ("yyyy-MM") or a year, cut off at today.
class StatementPeriod {
  StatementPeriod._(this.from, this.to, this.prevFrom, this.prevTo, this.name,
      this.range, this.prevName);

  factory StatementPeriod.month(String month, DateTime today) {
    final first = parseMonthKey(month);
    final last = DateTime(first.year, first.month + 1, 0);
    final t = DateTime(today.year, today.month, today.day);
    final end = last.isAfter(t) ? t : last;
    final prevFirst = DateTime(first.year, first.month - 1);
    final prevLast = DateTime(first.year, first.month, 0);
    final name = DateFormat('MMMM yyyy').format(first);
    final partial = end.isBefore(last);
    return StatementPeriod._(
      _key(first),
      _key(end),
      _key(prevFirst),
      _key(prevLast),
      name,
      partial
          ? 'For $name (${first.day}–${end.day} ${DateFormat('MMM').format(end)})'
          : 'For $name',
      DateFormat('MMM').format(prevFirst),
    );
  }

  factory StatementPeriod.year(int year, DateTime today) {
    final first = DateTime(year);
    final last = DateTime(year, 12, 31);
    final t = DateTime(today.year, today.month, today.day);
    final end = last.isAfter(t) ? t : last;
    return StatementPeriod._(
      _key(first),
      _key(end),
      _key(DateTime(year - 1)),
      _key(DateTime(year - 1, 12, 31)),
      '$year',
      end.isBefore(last) ? 'For $year so far' : 'For the year $year',
      '${year - 1}',
    );
  }

  final String from;
  final String to;
  final String prevFrom;
  final String prevTo;
  final String name;

  /// "For December 2026 (1–24 Dec)".
  final String range;

  /// "Nov" or "2025", for the compare column.
  final String prevName;

  /// The day before [from]: the previous balance sheet's date.
  String get dayBefore =>
      _key(DateTime.parse(from).subtract(const Duration(days: 1)));
}

/// "1,250" or "(1,250)" (no peso sign), or •••• while amounts are hidden.
String acct(int c) {
  if (amountsHidden.value) return '••••';
  final s = formatPeso(c.abs()).replaceFirst('₱', '');
  return c < 0 ? '($s)' : s;
}

/// "₱1,250" or "(₱1,250)", for totals.
String acctPeso(int c) {
  if (amountsHidden.value) return hiddenPeso;
  final s = formatPeso(c.abs());
  return c < 0 ? '($s)' : s;
}

class StatementsPage extends StatefulWidget {
  const StatementsPage({super.key, this.initialTab = 0, this.month});

  final int initialTab;

  /// "yyyy-MM"; the month open on Dashboard when left out.
  final String? month;

  @override
  State<StatementsPage> createState() => _StatementsPageState();
}

class _StatementsPageState extends State<StatementsPage> {
  late int _tab = widget.initialTab;
  bool _year = false;
  late String? _month = widget.month;
  int? _yearNum;
  bool _busy = false;

  StatementPeriod _period(AppState state) {
    final now = DateTime.now();
    if (_year && _tab == 0) {
      return StatementPeriod.year(_yearNum ?? now.year, now);
    }
    return StatementPeriod.month(_month ?? state.monthKeyValue, now);
  }

  void _step(int by, AppState state) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_year && _tab == 0) {
        _yearNum = (_yearNum ?? DateTime.now().year) + by;
      } else {
        final m = parseMonthKey(_month ?? state.monthKeyValue);
        _month = monthKey(DateTime(m.year, m.month + by));
      }
    });
  }

  bool _canGoNext(AppState state) {
    final now = DateTime.now();
    if (_year && _tab == 0) return (_yearNum ?? now.year) < now.year;
    return (_month ?? state.monthKeyValue).compareTo(monthKey(now)) < 0;
  }

  Future<void> _copy() async {
    if (amountsHidden.value && !await confirmShowAmounts(context)) return;
    if (!mounted) return;
    final state = AppScope.read(context);
    final text = statementsText(
      state,
      _period(state),
      bookName: BooksScope.read(context).active.name,
    );
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.lightImpact();
    if (mounted) showMessage(context, 'Copied. Paste it into an AI chat.');
  }

  Future<void> _pdf() async {
    if (amountsHidden.value && !await confirmShowAmounts(context)) return;
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final state = AppScope.read(context);
      final period = _period(state);
      final bytes = await statementsPdf(
        state,
        period,
        bookName: BooksScope.read(context).active.name,
      );
      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path,
          'Financial statements ${period.name}.pdf'));
      await file.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(ShareParams(
        files: <XFile>[XFile(file.path, mimeType: 'application/pdf')],
        title: 'Financial statements ${period.name}',
      ));
    } catch (e) {
      if (mounted) showMessage(context, 'Could not make the PDF: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = AppScope.of(context);
    final period = _period(state);

    Widget tabButton(int i, String label) {
      final on = _tab == i;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _tab = i);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? scheme.surfaceContainerLowest : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
                boxShadow: on
                    ? const <BoxShadow>[
                        BoxShadow(color: Color(0x14000000), blurRadius: 2,
                            offset: Offset(0, 1)),
                      ]
                    : null,
              ),
              child: Text(label,
                  style: TextStyle(
                    fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                    color: on ? scheme.onSurface : scheme.onSurfaceVariant,
                  )),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Statements'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Copy for AI',
            icon: const Icon(Icons.copy_all_outlined),
            onPressed: _copy,
          ),
          IconButton(
            tooltip: 'Save as PDF',
            icon: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.picture_as_pdf_outlined),
            onPressed: _busy ? null : _pdf,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(children: <Widget>[
                tabButton(0, 'Income'),
                tabButton(1, 'Cash flow'),
                tabButton(2, 'Balance'),
              ]),
            ),
            if (_tab == 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 8, children: <Widget>[
                  ChoiceChip(
                    label: const Text('Month'),
                    selected: !_year,
                    onSelected: (_) => setState(() => _year = false),
                  ),
                  ChoiceChip(
                    label: const Text('Year'),
                    selected: _year,
                    onSelected: (_) => setState(() => _year = true),
                  ),
                ]),
              ),
            Row(
              children: <Widget>[
                IconButton(
                  tooltip: 'Earlier',
                  onPressed: () => _step(-1, state),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(period.name,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600)),
                ),
                IconButton(
                  tooltip: 'Later',
                  onPressed: _canGoNext(state) ? () => _step(1, state) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            switch (_tab) {
              0 => _year
                  ? _YearCard(state: state, period: period)
                  : _IncomeCard(state: state, period: period),
              1 => _CashFlowCard(state: state, period: period),
              _ => _BalanceCard(state: state, period: period),
            },
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ the cards

class _StatementCard extends StatelessWidget {
  const _StatementCard({
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                    fontFamily: displayFont,
                    fontFamilyFallback: fontFallback,
                    fontWeight: FontWeight.w700)),
            Text(subtitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}

Widget _columns(BuildContext context, String now, String? before) {
  final style = Theme.of(context)
      .textTheme
      .labelSmall
      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
  return Row(children: <Widget>[
    const Spacer(),
    _number(Text(now, style: style)),
    if (before != null)
      _number(Text('vs $before', style: style), width: _changeWidth),
  ]);
}

Widget _section(BuildContext context, String title, String hint) {
  final theme = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 2),
    child: Text.rich(TextSpan(children: <InlineSpan>[
      TextSpan(
          text: title.toUpperCase(),
          style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: theme.colorScheme.primary)),
      TextSpan(
          text: '  $hint',
          style: TextStyle(
              fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
    ])),
  );
}

/// Room for an amount, and for the change beside it.
const double _amountWidth = 92;
const double _changeWidth = 68;

/// A number at the right end of its column. Too long for it, it shrinks; it
/// never breaks onto a second line.
Widget _number(Widget text, {double width = _amountWidth}) => SizedBox(
      width: width,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: text,
      ),
    );

/// "▲ 1,100" in green when the change is good, red when it isn't. In whole
/// pesos: this column is for a quick look, the exact amount is beside it.
Widget _delta(BuildContext context, int? change, {bool goodIfUp = true}) {
  if (change == null) return const SizedBox(width: _changeWidth);
  final theme = Theme.of(context);
  final pesos = (change.abs() + 50) ~/ 100 * 100;
  if (pesos == 0 || amountsHidden.value) {
    return _number(
      Text(pesos == 0 ? 'same' : '',
          style: theme.textTheme.labelSmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      width: _changeWidth,
    );
  }
  final up = change > 0;
  final good = up == goodIfUp;
  return _number(
    Text(
      '${up ? '▲' : '▼'} ${acct(pesos)}',
      style: theme.textTheme.labelSmall?.copyWith(
        fontWeight: FontWeight.w700,
        color: good ? incomeColor(context) : debtColor(context),
      ),
    ),
    width: _changeWidth,
  );
}

Widget _row(
  BuildContext context,
  String label,
  int amount, {
  int? change,
  bool compare = false,
  bool goodIfUp = true,
  bool total = false,
  bool indent = true,
}) {
  final theme = Theme.of(context);
  final style = theme.textTheme.bodyMedium?.copyWith(
    fontWeight: total ? FontWeight.w700 : FontWeight.w400,
    fontFeatures: tabularFigures,
  );
  return Container(
    margin: EdgeInsets.only(top: total ? 4 : 0),
    padding: EdgeInsets.only(top: total ? 6 : 3, bottom: 3),
    decoration: total
        ? BoxDecoration(
            border: Border(
                top: BorderSide(color: theme.colorScheme.onSurface, width: 1)))
        : null,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(left: indent && !total ? 12 : 0),
            child: Text(label, style: style),
          ),
        ),
        _number(Text(acct(amount), style: style)),
        if (compare) _delta(context, change, goodIfUp: goodIfUp),
      ],
    ),
  );
}

/// The double-ruled bottom line ("Net income ₱2,271").
Widget _bottomLine(BuildContext context, String label, int amount,
    {int? change, bool compare = false, String? note}) {
  final theme = Theme.of(context);
  return Container(
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.only(top: 8),
    decoration: BoxDecoration(
      border: Border(
          top: BorderSide(
              color: theme.colorScheme.onSurface,
              width: 3,
              style: BorderStyle.solid)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(children: <Widget>[
          Expanded(
            child: Text(label,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800)),
          ),
          _number(
            Text(
              acctPeso(amount),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: amount >= 0 ? incomeColor(context) : debtColor(context),
                fontFeatures: tabularFigures,
              ),
            ),
            width: 116,
          ),
          if (compare) _delta(context, change),
        ]),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(note,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
      ],
    ),
  );
}

Map<String, int> _byLabel(List<StatementLine> ls) =>
    <String, int>{for (final l in ls) l.label: l.amount};

class _IncomeCard extends StatelessWidget {
  const _IncomeCard({required this.state, required this.period});

  final AppState state;
  final StatementPeriod period;

  @override
  Widget build(BuildContext context) {
    final s = state.incomeStatementFor(period.from, period.to);
    final prev = state.incomeStatementFor(period.prevFrom, period.prevTo);
    final pi = _byLabel(prev.income);
    final pe = _byLabel(prev.expenses);
    final rate = s.savingsRate;
    return _StatementCard(
      title: 'Income statement',
      subtitle: period.range,
      children: <Widget>[
        _columns(context, period.name.split(' ').first.substring(0, 3),
            period.prevName),
        _section(context, 'Income', 'what came in'),
        if (s.income.isEmpty) _row(context, 'No income recorded', 0),
        for (final l in s.income)
          _row(context, l.label, l.amount,
              compare: true, change: l.amount - (pi[l.label] ?? 0)),
        _row(context, 'Total income', s.totalIncome,
            total: true,
            compare: true,
            change: s.totalIncome - prev.totalIncome),
        _section(context, 'Expenses', 'what was used up'),
        if (s.expenses.isEmpty) _row(context, 'No expenses recorded', 0),
        for (final l in s.expenses)
          _row(context, l.label, l.amount,
              compare: true,
              goodIfUp: false,
              change: l.amount - (pe[l.label] ?? 0)),
        _row(context, 'Total expenses', s.totalExpenses,
            total: true,
            compare: true,
            goodIfUp: false,
            change: s.totalExpenses - prev.totalExpenses),
        _bottomLine(
          context,
          s.netIncome >= 0 ? 'Net income' : 'Net loss',
          s.netIncome,
          compare: true,
          change: s.netIncome - prev.netIncome,
          note: '${rate == null ? '' : rate < 0 ? 'Spent ${(-rate).toStringAsFixed(1)}% more than came in. ' : 'Savings rate ${rate.toStringAsFixed(1)}% of income kept. '}'
              '${s.itemsOnLoan.isEmpty ? '' : '${itemsOnLoanNote(s, acctPeso)} '}'
              'Loan payments aren’t expenses: they lower '
              'Loans payable.',
        ),
      ],
    );
  }
}

class _CashFlowCard extends StatelessWidget {
  const _CashFlowCard({required this.state, required this.period});

  final AppState state;
  final StatementPeriod period;

  @override
  Widget build(BuildContext context) {
    final c = state.cashFlowFor(period.from, period.to);
    final endDay = DateTime.parse(period.to);
    final startDay = DateTime.parse(period.from);
    List<Widget> part(String title, String hint, List<StatementLine> lines,
            String net, int total) =>
        <Widget>[
          _section(context, title, hint),
          if (lines.isEmpty) _row(context, 'Nothing', 0),
          for (final l in lines) _row(context, l.label, l.amount),
          _row(context, net, total, total: true),
        ];
    return _StatementCard(
      title: 'Statement of cash flows',
      subtitle: period.range,
      children: <Widget>[
        ...part('Operating activities', 'day-to-day', c.operating,
            'Net cash from operating', c.netOperating),
        ...part('Investing activities', 'savings and lending', c.investing,
            'Net cash from investing', c.netInvesting),
        ...part('Financing activities', 'loans and borrowing', c.financing,
            'Net cash from financing', c.netFinancing),
        const SizedBox(height: 8),
        _row(context,
            c.netChange >= 0 ? 'Net increase in cash' : 'Net decrease in cash',
            c.netChange,
            total: true),
        _row(context,
            'Cash, beginning (${DateFormat('d MMM').format(startDay)})',
            c.beginning,
            indent: false),
        _bottomLine(context,
            'Cash, end (${DateFormat('d MMM').format(endDay)})', c.end,
            note: 'Cash means your cash and accounts. Savings funds are in '
                'Investing.'),
      ],
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.state, required this.period});

  final AppState state;
  final StatementPeriod period;

  @override
  Widget build(BuildContext context) {
    final b = state.balanceSheetAt(period.to);
    final prevDay = period.dayBefore;
    final prev = state.balanceSheetAt(prevDay);
    final pa = _byLabel(prev.assets);
    final pl = _byLabel(prev.liabilities);
    final change = b.netWorth - prev.netWorth;
    final asOf = DateFormat('d MMM').format(DateTime.parse(period.to));
    final before = DateFormat('d MMM').format(DateTime.parse(prevDay));
    return _StatementCard(
      title: 'Balance sheet',
      subtitle: 'As of ${DateFormat('d MMMM yyyy').format(DateTime.parse(period.to))}',
      children: <Widget>[
        _columns(context, asOf, before),
        _section(context, 'Assets', 'what you have'),
        for (final l in b.assets)
          _row(context, l.label, l.amount,
              compare: true, change: l.amount - (pa[l.label] ?? 0)),
        _row(context, 'Total assets', b.totalAssets,
            total: true,
            compare: true,
            change: b.totalAssets - prev.totalAssets),
        _section(context, 'Liabilities', 'what you owe'),
        if (b.liabilities.isEmpty) _row(context, 'Nothing owed', 0),
        for (final l in b.liabilities)
          _row(context, l.label, l.amount,
              compare: true,
              goodIfUp: false,
              change: l.amount - (pl[l.label] ?? 0)),
        _row(context, 'Total liabilities', b.totalLiabilities,
            total: true,
            compare: true,
            goodIfUp: false,
            change: b.totalLiabilities - prev.totalLiabilities),
        _bottomLine(context, 'Net worth', b.netWorth,
            compare: true,
            change: change,
            note: 'Net worth = assets − liabilities (owner’s equity). '
                '${change >= 0 ? 'Up' : 'Down'} ${acctPeso(change.abs())} '
                'since $before.'),
      ],
    );
  }
}

class _YearCard extends StatelessWidget {
  const _YearCard({required this.state, required this.period});

  final AppState state;
  final StatementPeriod period;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final year = int.parse(period.from.substring(0, 4));
    final lastMonth = DateTime.parse(period.to).month;
    final nets = <int>[
      for (var m = 1; m <= lastMonth; m++)
        () {
          final pm = StatementPeriod.month(
              monthKey(DateTime(year, m)), DateTime.parse(period.to));
          return state.incomeStatementFor(pm.from, pm.to).netIncome;
        }(),
    ];
    final s = state.incomeStatementFor(period.from, period.to);
    final mx = nets.fold<int>(1, (a, n) => n.abs() > a ? n.abs() : a);
    final plus = nets.where((n) => n > 0).length;
    final minus = nets.where((n) => n < 0).length;
    const half = 54.0;
    return _StatementCard(
      title: 'Income statement',
      subtitle: period.range,
      children: <Widget>[
        SizedBox(
          height: half * 2 + 16,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (var i = 0; i < 12; i++)
                Expanded(
                  child: Column(
                    children: <Widget>[
                      SizedBox(
                        height: half,
                        width: double.infinity,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: i < nets.length && nets[i] > 0
                              ? Container(
                                  margin: const EdgeInsets.symmetric(horizontal: 2),
                                  height: (nets[i] / mx * (half - 2)).clamp(3.0, half),
                                  decoration: BoxDecoration(
                                    color: incomeColor(context),
                                    borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(3)),
                                  ),
                                )
                              : null,
                        ),
                      ),
                      Container(height: 1, color: theme.colorScheme.outlineVariant),
                      SizedBox(
                        height: half - 1,
                        width: double.infinity,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: i < nets.length && nets[i] < 0
                              ? Container(
                                  margin: const EdgeInsets.symmetric(horizontal: 2),
                                  height: (-nets[i] / mx * (half - 2)).clamp(3.0, half),
                                  decoration: BoxDecoration(
                                    color: debtColor(context),
                                    borderRadius: const BorderRadius.vertical(
                                        bottom: Radius.circular(3)),
                                  ),
                                )
                              : null,
                        ),
                      ),
                      Text('JFMAMJJASOND'[i],
                          style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        _section(context, '$year so far', ''),
        _row(context, 'Total income', s.totalIncome, indent: false),
        _row(context, 'Total expenses', -s.totalExpenses, indent: false),
        for (final l in s.expenses.take(5))
          _row(context, l.label, l.amount),
        _bottomLine(
          context,
          s.netIncome >= 0 ? 'Net income' : 'Net loss',
          s.netIncome,
          note: '$plus month${plus == 1 ? '' : 's'} made money, '
              '$minus lost.',
        ),
      ],
    );
  }
}

// ----------------------------------------------------- copy text and PDF

String _plain(int c) {
  final s = formatPeso(c.abs());
  return c < 0 ? '($s)' : s;
}

/// All three statements for [period] as plain text, for an AI chat.
String statementsText(AppState state, StatementPeriod period,
    {String? bookName}) {
  final i = state.incomeStatementFor(period.from, period.to);
  final c = state.cashFlowFor(period.from, period.to);
  final b = state.balanceSheetAt(period.to);
  final out = StringBuffer()
    ..writeln('My financial statements${bookName == null ? '' : ' ($bookName)'}, '
        '${period.range.replaceFirst('For ', '')}.')
    ..writeln('Amounts in Philippine pesos; (brackets) mean money out or '
        'negative. From my Finance Tracker app.')
    ..writeln()
    ..writeln('INCOME STATEMENT');
  for (final l in i.income) {
    out.writeln('- ${l.label}: ${_plain(l.amount)}');
  }
  out.writeln('Total income: ${_plain(i.totalIncome)}');
  for (final l in i.expenses) {
    out.writeln('- ${l.label}: ${_plain(l.amount)}');
  }
  out
    ..writeln('Total expenses: ${_plain(i.totalExpenses)}')
    ..writeln('${i.netIncome >= 0 ? 'Net income' : 'Net loss'}: '
        '${_plain(i.netIncome)}'
        '${i.savingsRate == null || i.savingsRate! < 0 ? '' : ' (savings rate ${i.savingsRate!.toStringAsFixed(1)}%)'}')
    ..writeln('(Loan payments are not expenses here; they lower Loans payable.'
        '${i.itemsOnLoan.isEmpty ? '' : ' ${itemsOnLoanNote(i, _plain)}'})')
    ..writeln()
    ..writeln('STATEMENT OF CASH FLOWS')
    ..writeln('Cash, beginning: ${_plain(c.beginning)}');
  for (final (name, lines, total) in <(String, List<StatementLine>, int)>[
    ('Operating', c.operating, c.netOperating),
    ('Investing (savings, lending)', c.investing, c.netInvesting),
    ('Financing (loans, borrowing)', c.financing, c.netFinancing),
  ]) {
    for (final l in lines) {
      out.writeln('- $name: ${l.label} ${_plain(l.amount)}');
    }
    out.writeln('Net cash from ${name.split(' ').first.toLowerCase()}: ${_plain(total)}');
  }
  out
    ..writeln('Cash, end: ${_plain(c.end)}')
    ..writeln()
    ..writeln('BALANCE SHEET (as of ${period.to})');
  for (final l in b.assets) {
    out.writeln('- Asset: ${l.label} ${_plain(l.amount)}');
  }
  out.writeln('Total assets: ${_plain(b.totalAssets)}');
  for (final l in b.liabilities) {
    out.writeln('- Liability: ${l.label} ${_plain(l.amount)}');
  }
  out
    ..writeln('Total liabilities: ${_plain(b.totalLiabilities)}')
    ..writeln('Net worth: ${_plain(b.netWorth)}')
    ..writeln()
    ..writeln('Please use these as context for my questions about my money.');
  return out.toString().trimRight();
}

/// The three statements as a PDF (A4), in the app's fonts.
Future<List<int>> statementsPdf(AppState state, StatementPeriod period,
    {String? bookName}) async {
  final regular = pw.Font.ttf(await rootBundle.load('fonts/Inter-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('fonts/Inter-Bold.ttf'));
  final extRegular =
      pw.Font.ttf(await rootBundle.load('fonts/InterExt-Regular.ttf'));
  final extBold = pw.Font.ttf(await rootBundle.load('fonts/InterExt-Bold.ttf'));
  final base = pw.TextStyle(
      font: regular, fontBold: bold, fontSize: 10, fontFallback: <pw.Font>[extRegular]);
  final strong = pw.TextStyle(
      font: bold, fontSize: 10, fontFallback: <pw.Font>[extBold]);
  final green = PdfColor.fromInt(0xFF1F6B45);

  final i = state.incomeStatementFor(period.from, period.to);
  final c = state.cashFlowFor(period.from, period.to);
  final b = state.balanceSheetAt(period.to);

  pw.Widget line(String label, int amount, {bool total = false, bool indent = true}) =>
      pw.Container(
        padding: pw.EdgeInsets.only(top: total ? 4 : 2, bottom: 2),
        decoration: total
            ? const pw.BoxDecoration(
                border: pw.Border(top: pw.BorderSide(width: 0.8)))
            : null,
        child: pw.Row(children: <pw.Widget>[
          pw.Expanded(
              child: pw.Padding(
            padding: pw.EdgeInsets.only(left: indent && !total ? 12 : 0),
            child: pw.Text(label, style: total ? strong : base),
          )),
          pw.Text(_plain(amount), style: total ? strong : base),
        ]),
      );
  pw.Widget head(String t) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 10, bottom: 2),
        child: pw.Text(t.toUpperCase(),
            style: strong.copyWith(color: green, fontSize: 9, letterSpacing: 0.8)),
      );
  pw.Widget title(String t, String sub) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.SizedBox(height: 14),
            pw.Text(t, style: strong.copyWith(fontSize: 14)),
            pw.Text(sub, style: base.copyWith(color: PdfColors.grey700)),
            pw.SizedBox(height: 6),
          ]);
  pw.Widget bottom(String label, int amount) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 6),
        padding: const pw.EdgeInsets.only(top: 4),
        decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(width: 2))),
        child: pw.Row(children: <pw.Widget>[
          pw.Expanded(child: pw.Text(label, style: strong.copyWith(fontSize: 12))),
          pw.Text(_plain(amount), style: strong.copyWith(fontSize: 12)),
        ]),
      );

  final doc = pw.Document(title: 'Financial statements ${period.name}');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(40),
    build: (_) => <pw.Widget>[
      pw.Text('Financial statements', style: strong.copyWith(fontSize: 18)),
      pw.Text('${bookName ?? ''}${bookName == null ? '' : ' · '}${period.range}',
          style: base.copyWith(color: PdfColors.grey700)),
      title('Income statement', period.range),
      head('Income'),
      for (final l in i.income) line(l.label, l.amount),
      line('Total income', i.totalIncome, total: true),
      head('Expenses'),
      for (final l in i.expenses) line(l.label, l.amount),
      line('Total expenses', i.totalExpenses, total: true),
      bottom(i.netIncome >= 0 ? 'Net income' : 'Net loss', i.netIncome),
      if (i.itemsOnLoan.isNotEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4),
          child: pw.Text(itemsOnLoanNote(i, _plain),
              style: base.copyWith(fontSize: 8, color: PdfColors.grey700)),
        ),
      title('Statement of cash flows', period.range),
      head('Operating activities'),
      for (final l in c.operating) line(l.label, l.amount),
      line('Net cash from operating', c.netOperating, total: true),
      head('Investing activities'),
      for (final l in c.investing) line(l.label, l.amount),
      line('Net cash from investing', c.netInvesting, total: true),
      head('Financing activities'),
      for (final l in c.financing) line(l.label, l.amount),
      line('Net cash from financing', c.netFinancing, total: true),
      pw.SizedBox(height: 6),
      line(c.netChange >= 0 ? 'Net increase in cash' : 'Net decrease in cash',
          c.netChange, total: true),
      line('Cash, beginning', c.beginning, indent: false),
      bottom('Cash, end', c.end),
      // On its own page, so it's never split in the middle of the assets.
      pw.NewPage(),
      title('Balance sheet',
          'As of ${DateFormat('d MMMM yyyy').format(DateTime.parse(period.to))}'),
      head('Assets'),
      for (final l in b.assets) line(l.label, l.amount),
      line('Total assets', b.totalAssets, total: true),
      head('Liabilities'),
      for (final l in b.liabilities) line(l.label, l.amount),
      line('Total liabilities', b.totalLiabilities, total: true),
      bottom('Net worth', b.netWorth),
      pw.SizedBox(height: 16),
      pw.Text('Made with Finance Tracker. Loan payments are not expenses; '
          'they lower Loans payable.',
          style: base.copyWith(fontSize: 8, color: PdfColors.grey600)),
    ],
  ));
  return doc.save();
}
