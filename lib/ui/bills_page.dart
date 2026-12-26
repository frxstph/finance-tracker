import 'package:flutter/material.dart';

import '../domain/models.dart';
import '../state/app_state.dart';
import '../domain/bill_schedule.dart';
import '../domain/summary.dart';
import 'bill_form_page.dart';
import 'budget_sheet.dart';
import 'pay_pages.dart';
import 'theme.dart';
import 'widgets/dialogs.dart';
import 'widgets/group_card.dart';
import 'widgets/name_amount_dialog.dart';
import 'widgets/pinned_month_bar.dart';
import 'widgets/tab_scroll.dart';
import 'widgets/paid_stamp.dart';
import 'privacy.dart';

enum _BillAction { edit, toSavings, toBills, archive, unarchive, delete }

enum _IncomeAction { edit, archive, unarchive, delete }

/// The Monthly tab: money that comes in every month (with its day), bills
/// that go out every month and savings set aside every month, each with
/// this month's status.
class BillsPage extends StatelessWidget {
  const BillsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final s = state.summary;
    final active = state.activePayBills;
    final archived = state.archivedPayBills;
    final savings = state.activeSavings;
    final archivedSavings = state.archivedSavings;
    final incomes = state.activeIncomes;
    final archivedIncomes = state.archivedIncomes;
    final sectionStyle = theme.textTheme.titleMedium;
    final noteStyle = theme.textTheme.bodyMedium?.copyWith(
      fontFeatures: tabularFigures,
      color: theme.colorScheme.onSurfaceVariant,
    );
    // Each section's rows sit in one card on a tinted page.
    const side = 20.0;
    List<Widget> rows(List<Widget> tiles) =>
        tiles.isEmpty ? tiles : <Widget>[GroupCard(children: tiles)];
    const gap = SizedBox(height: 24);

    Widget list(ScrollController scroll) => ListView(
      controller: scroll,
      padding: const EdgeInsets.only(bottom: 96),
      children: <Widget>[

        // Everyday budget
        Padding(
          padding: const EdgeInsets.fromLTRB(side, 0, side, 0),
          child: Text('Everyday budget', style: sectionStyle),
        ),
        if (state.budget != null) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(side, 2, side, 4),
            child: Text(
              state.budget!.over
                  ? '${peso(state.budget!.overBy)} over this month'
                  : '${peso(state.budget!.left)} left this month',
              style: noteStyle,
            ),
          ),
          ...rows(<Widget>[
            ListTile(
              title: const Text('Daily and one-time'),
              subtitle:
                  Text('${peso(state.everydayBudget ?? 0)} a month'),
              trailing: FilledButton.tonal(
                onPressed: () => showBudgetSheet(context),
                child: const Text('Edit'),
              ),
            ),
          ]),
        ] else
          ...rows(<Widget>[
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Set a budget'),
              subtitle: const Text('For daily and one-time spending'),
              onTap: () => showBudgetSheet(context),
            ),
          ]),
        gap,

        // Income
        Padding(
          padding: const EdgeInsets.fromLTRB(side, 0, side, 0),
          child: Text('Monthly income', style: sectionStyle),
        ),
        if (incomes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(side, 2, side, 4),
            child: Text(
              s.incomesLeft.isEmpty
                  ? 'All received this month'
                  : '${s.incomesLeft.length} still to come · '
                      '${peso(s.incomeLeftAmount)}',
              style: noteStyle,
            ),
          ),
        ...rows(<Widget>[
          for (final i in incomes)
            _IncomeTile(
              source: i,
              received: i.id != null && s.receivedIncomeIds.contains(i.id),
            ),
          if (incomes.isEmpty)
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Add monthly income'),
              onTap: () => showNewIncomeDialog(context),
            ),
        ]),
        if (archivedIncomes.isNotEmpty)
          ExpansionTile(
            title: Text('Archived income (${archivedIncomes.length})'),
            children: <Widget>[
              for (final i in archivedIncomes)
                _IncomeTile(source: i, received: false),
            ],
          ),
        gap,

        // Bills
        Padding(
          padding: const EdgeInsets.fromLTRB(side, 0, side, 0),
          child: Text('Bills', style: sectionStyle),
        ),
        if (active.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(side, 2, side, 4),
            child: Text(
              s.payBillsLeft.isEmpty
                  ? 'Nothing left to pay this month'
                  : '${s.payBillsLeft.length} to pay · '
                      '${peso(s.payBillsLeftAmount)}',
              style: noteStyle,
            ),
          ),
        ...rows(<Widget>[
          for (final b in active)
            _BillTile(bill: b, status: state.billStatusOf(b)),
          if (active.isEmpty)
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Add a bill'),
              onTap: () => showNewBillForm(context),
            ),
        ]),
        if (archived.isNotEmpty)
          ExpansionTile(
            title: Text('Archived bills (${archived.length})'),
            children: <Widget>[
              for (final b in archived) _BillTile(bill: b, status: null),
            ],
          ),
        gap,

        // Savings
        Padding(
          padding: const EdgeInsets.fromLTRB(side, 0, side, 0),
          child: Text('Savings', style: sectionStyle),
        ),
        if (savings.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(side, 2, side, 4),
            child: Text(
              s.savingsLeft.isEmpty
                  ? 'All set aside this month'
                  : '${s.savingsLeft.length} to set aside · '
                      '${peso(s.savingsLeftAmount)}',
              style: noteStyle,
            ),
          ),
        ...rows(<Widget>[
          for (final b in savings)
            _BillTile(
              bill: b,
              status: state.billStatusOf(b),
              savedSoFar: state.savedSoFarOf(b),
            ),
          if (savings.isEmpty)
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Add savings'),
              subtitle: const Text('Money you set aside on a schedule'),
              onTap: () => showNewBillForm(context, savings: true),
            ),
        ]),
        if (archivedSavings.isNotEmpty)
          ExpansionTile(
            title: Text('Archived savings (${archivedSavings.length})'),
            children: <Widget>[
              for (final b in archivedSavings)
                _BillTile(
                  bill: b,
                  status: null,
                  savedSoFar: state.savedSoFarOf(b),
                ),
            ],
          ),
      ],
    );
    return ColoredBox(
      color: groupedPageColor(context),
      child: PinnedMonthBar(
        color: groupedPageColor(context),
        child: TabScroll(tab: 2, builder: list),
      ),
    );
  }
}

class _IncomeTile extends StatelessWidget {
  const _IncomeTile({required this.source, required this.received});

  final IncomeSource source;
  final bool received;

  Future<void> _onAction(BuildContext context, _IncomeAction action) async {
    final state = AppScope.read(context);
    try {
      switch (action) {
        case _IncomeAction.edit:
          await showEditIncomeDialog(context, source);
        case _IncomeAction.archive:
          await state.setIncomeActive(source, false);
        case _IncomeAction.unarchive:
          await state.setIncomeActive(source, true);
        case _IncomeAction.delete:
          final ok = await confirm(
            context,
            title: 'Delete ${source.name}?',
            message: 'This monthly income will be removed.',
            confirmLabel: 'Delete',
            destructive: true,
          );
          if (!ok) return;
          await state.deleteIncome(source);
      }
    } on ActionNotAllowed catch (e) {
      if (!context.mounted) return;
      showMessage(context, e.message);
    } catch (e) {
      if (!context.mounted) return;
      showMessage(context, 'Something went wrong: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Widget trailingState;
    if (!source.active) {
      trailingState = const SizedBox.shrink();
    } else if (received) {
      // A small outlined pill, so the amount line stays on one line.
      trailingState = Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.check, size: 16, color: incomeColor(context)),
            const SizedBox(width: 4),
            Text(
              'Received',
              style: theme.textTheme.labelLarge
                  ?.copyWith(color: incomeColor(context)),
            ),
          ],
        ),
      );
    } else {
      trailingState = FilledButton.tonal(
        onPressed: () => showReceiveIncome(context, source),
        child: const Text('Receive'),
      );
    }

    return ListTile(
      title: Text(source.name),
      subtitle: Text(
        '${peso(source.amount)} · ${ordinalDay(source.day)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontFeatures: tabularFigures,
        ),
      ),
      contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 4),
      onTap: () => showEditIncomeDialog(context, source),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          trailingState,
          PopupMenuButton<_IncomeAction>(
            tooltip: 'More',
            onSelected: (a) => _onAction(context, a),
            itemBuilder: (_) => <PopupMenuEntry<_IncomeAction>>[
              const PopupMenuItem<_IncomeAction>(
                value: _IncomeAction.edit,
                child: Text('Edit'),
              ),
              if (source.active)
                const PopupMenuItem<_IncomeAction>(
                  value: _IncomeAction.archive,
                  child: Text('Archive'),
                )
              else
                const PopupMenuItem<_IncomeAction>(
                  value: _IncomeAction.unarchive,
                  child: Text('Unarchive'),
                ),
              const PopupMenuItem<_IncomeAction>(
                value: _IncomeAction.delete,
                child: Text('Delete'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BillTile extends StatelessWidget {
  const _BillTile({
    required this.bill,
    required this.status,
    this.savedSoFar = 0,
  });

  final Bill bill;

  /// Everything set aside so far, for savings.
  final int savedSoFar;

  /// This month's due and paid counts; null when archived.
  final BillStatus? status;

  void _pay(BuildContext context) {
    showPayBill(context, bill);
  }

  /// "₱500 a week · 2 of 4 paid", "₱3,000 a month", "… · Starts Jan 2027".
  String _statusLine(BillStatus? st, String month) {
    final schedule = billSubtitle(bill);
    if (!bill.active || st == null) return schedule;
    if (st.due == 0) {
      final why = billNotDueReason(bill, month);
      return why == null ? schedule : '$schedule · $why';
    }
    final done = bill.savings ? 'set aside' : 'paid';
    if (st.due > 1) return '$schedule · ${st.paid} of ${st.due} $done';
    return schedule;
  }

  Future<void> _onAction(BuildContext context, _BillAction action) async {
    final state = AppScope.read(context);
    try {
      switch (action) {
        case _BillAction.edit:
          await showEditBillForm(context, bill);
        case _BillAction.toSavings:
          await state.setBillSavings(bill, true);
          if (!context.mounted) return;
          showMessage(context, '${bill.name} moved to Savings');
        case _BillAction.toBills:
          await state.setBillSavings(bill, false);
          if (!context.mounted) return;
          showMessage(context, '${bill.name} moved to Bills');
        case _BillAction.archive:
          await state.setBillActive(bill, false);
        case _BillAction.unarchive:
          await state.setBillActive(bill, true);
        case _BillAction.delete:
          final ok = await confirm(
            context,
            title: 'Delete ${bill.name}?',
            message: bill.savings
                ? 'This savings will be removed.'
                : 'This bill will be removed.',
            confirmLabel: 'Delete',
            destructive: true,
          );
          if (!ok) return;
          await state.deleteBill(bill);
      }
    } on ActionNotAllowed catch (e) {
      if (!context.mounted) return;
      showMessage(context, e.message);
    } catch (e) {
      if (!context.mounted) return;
      showMessage(context, 'Something went wrong: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final st = status;
    final month = AppScope.of(context).monthKeyValue;
    final Widget trailingState;
    if (!bill.active || st == null || st.due == 0) {
      trailingState = const SizedBox.shrink();
    } else if (st.left == 0) {
      trailingState = Padding(
        key: const ValueKey<String>('done'),
        padding: const EdgeInsets.only(right: 4),
        child: PaidStamp(label: bill.savings ? 'SAVED' : 'PAID'),
      );
    } else {
      // v1.27: dark Pay buttons; green is kept for "done".
      trailingState = FilledButton(
        key: const ValueKey<String>('pay'),
        style: FilledButton.styleFrom(
          backgroundColor: theme.colorScheme.onSurface,
          foregroundColor: theme.colorScheme.surface,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
        onPressed: () => _pay(context),
        child: Text(bill.savings ? 'Set aside' : 'Pay'),
      );
    }

    final lineStyle =
        theme.textTheme.bodyMedium?.copyWith(fontFeatures: tabularFigures);
    return ListTile(
      title: Text(bill.name),
      subtitle: bill.savings
          ? Text(
              '${_statusLine(st, month)}\n'
              '${peso(savedSoFar)} saved'
              // "in GoTyme" stays together when it moves to the next line.
              '${bill.keptIn.trim().isEmpty ? '' : ' in\u00A0${bill.keptIn.trim()}'}',
              style: lineStyle,
            )
          : Text(_statusLine(st, month), style: lineStyle),
      isThreeLine: bill.savings,
      // Same as the income rows, so every ⋮ is in one line.
      contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 4),
      onTap: () => showEditBillForm(context, bill),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          StampSwitcher(child: trailingState),
          PopupMenuButton<_BillAction>(
            tooltip: 'More',
            onSelected: (a) => _onAction(context, a),
            itemBuilder: (_) => <PopupMenuEntry<_BillAction>>[
              const PopupMenuItem<_BillAction>(
                value: _BillAction.edit,
                child: Text('Edit'),
              ),
              if (bill.savings)
                const PopupMenuItem<_BillAction>(
                  value: _BillAction.toBills,
                  child: Text('Move to Bills'),
                )
              else
                const PopupMenuItem<_BillAction>(
                  value: _BillAction.toSavings,
                  child: Text('Move to Savings'),
                ),
              if (bill.active)
                const PopupMenuItem<_BillAction>(
                  value: _BillAction.archive,
                  child: Text('Archive'),
                )
              else
                const PopupMenuItem<_BillAction>(
                  value: _BillAction.unarchive,
                  child: Text('Unarchive'),
                ),
              const PopupMenuItem<_BillAction>(
                value: _BillAction.delete,
                child: Text('Delete'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
