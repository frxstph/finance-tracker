import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../domain/dates.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import '../domain/search.dart';
import '../domain/summary.dart';
import '../state/app_state.dart';
import 'entry_actions.dart';
import 'entry_detail_page.dart';
import 'quick_add_page.dart';
import 'theme.dart';
import 'widgets/empty_state.dart';
import 'widgets/entry_tile.dart';
import 'widgets/group_card.dart';
import 'widgets/parallax_header.dart';
import 'widgets/pinned_month_bar.dart';
import 'widgets/tab_scroll.dart';
import 'widgets/tip_card.dart';
import 'privacy.dart';

/// Which entries the list shows.
enum EntryFilter {
  all('All'),
  income('Income'),
  spending('Spending'),
  oneTime('One-time'),
  loans('Loan payments'),
  adjustments('Adjustments');

  const EntryFilter(this.label);

  final String label;

  bool matches(EntryType t) {
    switch (this) {
      case EntryFilter.all:
        return true;
      case EntryFilter.income:
        return t == EntryType.income || t == EntryType.loanReceived;
      case EntryFilter.spending:
        return t == EntryType.bill ||
            t == EntryType.oneTime ||
            t == EntryType.daily;
      case EntryFilter.oneTime:
        return t == EntryType.oneTime;
      case EntryFilter.loans:
        return t == EntryType.loanPayment;
      case EntryFilter.adjustments:
        return t.isAdjustment;
    }
  }
}

/// Entries newest first, grouped by day: one month or all months, filtered
/// by kind (income, spending, one-time, loan payments), with a total.
class EntriesPage extends StatefulWidget {
  const EntriesPage({super.key});

  @override
  State<EntriesPage> createState() => _EntriesPageState();
}

class _EntriesPageState extends State<EntriesPage> {
  EntryFilter _filter = EntryFilter.all;
  bool _allMonths = false;
  bool _searching = false;
  final TextEditingController _search = TextEditingController();

  String get _query => _searching ? _search.text.trim() : '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _closeSearch() {
    setState(() {
      _searching = false;
      _search.clear();
    });
  }

  /// Long-press: Edit, Copy as new, Delete.
  Future<void> _entryActions(Entry e) async {
    HapticFeedback.selectionClick();
    final state = AppScope.read(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              title: Text(state.titleFor(e),
                  style: Theme.of(sheet).textTheme.titleMedium),
              subtitle: Text('${peso(e.amount)} · ${_dayHeader(e.date)}'),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit'),
              onTap: () => Navigator.of(sheet).pop('edit'),
            ),
            if (e.type.userSelectable)
              ListTile(
                leading: const Icon(Icons.content_copy_outlined),
                title: const Text('Copy as new'),
                subtitle: const Text('Same details, dated today'),
                onTap: () => Navigator.of(sheet).pop('copy'),
              ),
            ListTile(
              leading: Icon(Icons.delete_outline,
                  color: Theme.of(sheet).colorScheme.error),
              title: Text('Delete',
                  style: TextStyle(color: Theme.of(sheet).colorScheme.error)),
              onTap: () => Navigator.of(sheet).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'edit':
        Navigator.of(context).push(MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => QuickAddPage(existing: e),
        ));
      case 'copy':
        Navigator.of(context).push(MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => QuickAddPage(copyOf: e),
        ));
      case 'delete':
        if (await askDeleteEntry(context, e) && mounted) {
          await deleteEntryWithUndo(context, e);
        }
    }
  }

  void _openDetail(Entry e) {
    final id = e.id;
    if (id == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => EntryDetailPage(entryId: id)),
    );
  }

  void _openAdd() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const QuickAddPage(),
      ),
    );
  }

  /// "Net +₱1,250 · 12 entries" for All, "₱3,400 · 5 entries" otherwise.
  String _totalLine(List<Entry> entries) {
    final n = entries.length;
    final count = '$n ${n == 1 ? 'entry' : 'entries'}';
    if (_filter == EntryFilter.all || _filter == EntryFilter.adjustments) {
      final net = entries.fold<int>(0, (sum, e) => sum + signedAmount(e));
      final sign = net > 0 ? '+' : '';
      return 'Net $sign${peso(net)} · $count';
    }
    final total = entries.fold<int>(0, (sum, e) => sum + e.amount);
    return 'Total ${peso(total)} · $count';
  }

  Color? _totalColor(BuildContext context) {
    switch (_filter) {
      case EntryFilter.income:
        return incomeColor(context);
      case EntryFilter.spending:
      case EntryFilter.oneTime:
      case EntryFilter.loans:
        return debtColor(context);
      case EntryFilter.all:
      case EntryFilter.adjustments:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final query = _query;
    // Search looks through every month.
    final source = _allMonths || query.isNotEmpty
        ? state.allEntries
        : state.monthEntries;
    final entries = <Entry>[
      for (final e in source)
        if ((_searching || _filter.matches(e.type)) &&
            entryMatches(
              query,
              words: <String>[
                state.titleFor(e),
                e.note,
                e.type.label,
                if (e.accountId != null) state.accountName(e.accountId),
              ],
              amount: e.amount,
            ))
          e,
    ];

    final children = <Widget>[
      ParallaxHeader(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
      if (_searching)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextField(
            controller: _search,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search name or amount',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                tooltip: 'Close search',
                icon: const Icon(Icons.close),
                onPressed: _closeSearch,
              ),
              filled: true,
              fillColor: theme.colorScheme.surfaceContainerLowest,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide.none,
              ),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        )
      else
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(
          children: <Widget>[
            ActionChip(
              avatar: const Icon(Icons.search, size: 18),
              label: const Text('Search'),
              onPressed: () => setState(() => _searching = true),
            ),
            const SizedBox(width: 8),
            FilterChip(
              label: const Text('All months'),
              selected: _allMonths,
              onSelected: (v) => setState(() => _allMonths = v),
            ),
            const SizedBox(width: 8),
            for (final f in EntryFilter.values) ...<Widget>[
              ChoiceChip(
                label: Text(f.label),
                selected: _filter == f,
                onSelected: (_) => setState(() => _filter = f),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(
          query.isEmpty
              ? _totalLine(entries)
              : '${entries.length} found in all months',
          style: theme.textTheme.titleSmall?.copyWith(
            color: _totalColor(context),
            fontFeatures: tabularFigures,
          ),
        ),
      ),
          ],
        ),
      ),
    ];

    if (state.loaded && entries.isNotEmpty && query.isEmpty) {
      children.add(const TipCard(
        id: 'entry_long_press',
        text: 'Long-press an entry to copy it as a new one, edit it or '
            'delete it.',
      ));
    }

    if (state.loaded && entries.isEmpty) {
      final nothingAtAll = source.isEmpty;
      final mk = state.monthKeyValue;
      final month = DateFormat('MMMM').format(
          DateTime(int.parse(mk.substring(0, 4)), int.parse(mk.substring(5, 7))));
      children.add(EmptyState(
        title: query.isEmpty && nothingAtAll ? 'Nothing here yet' : null,
        message: query.isNotEmpty
            ? 'Nothing matches "$query".'
            : nothingAtAll
            ? (_allMonths
                ? 'Your spends will show up here. Scan a receipt or add one '
                    'by hand.'
                : 'Your spends for $month will show up here. Scan a receipt '
                    'or add one by hand.')
            : 'No ${_filter.label.toLowerCase()} entries here.',
        actionLabel: 'Add a spend',
        onAction: _openAdd,
      ));
    } else {
      String? currentDay;
      final headerStyle = theme.textTheme.labelLarge?.copyWith(
        color: theme.colorScheme.primary,
      );
      // Each day's rows go in one card under its day header.
      var day = <Widget>[];
      void endDay() {
        if (day.isEmpty) return;
        children.add(GroupCard(children: day));
        day = <Widget>[];
      }

      for (final e in entries) {
        if (e.date != currentDay) {
          endDay();
          currentDay = e.date;
          children.add(Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Text(_dayHeader(e.date), style: headerStyle),
          ));
        }
        day.add(EntryTile(
          entry: e,
          onTap: () => _openDetail(e),
          onLongPress: () => _entryActions(e),
        ));
      }
      endDay();
    }

    return ColoredBox(
      color: groupedPageColor(context),
      child: PinnedMonthBar(
        color: groupedPageColor(context),
        showBar: !_allMonths && !_searching,
        child: TabScroll(
          tab: 1,
          builder: (scroll) => ListView(
            controller: scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(bottom: 96),
            children: children,
          ),
        ),
      ),
    );
  }

  String _dayHeader(String date) {
    if (!isValidDateKey(date)) return date;
    return dayLabel(parseDateKey(date));
  }
}
