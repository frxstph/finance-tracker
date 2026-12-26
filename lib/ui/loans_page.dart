import 'dart:io';

import 'package:flutter/material.dart';

import '../domain/dates.dart';
import '../domain/models.dart';
import '../domain/paid_off.dart';
import '../domain/summary.dart';
import '../state/app_state.dart';
import 'loan_form_page.dart';
import 'pay_pages.dart';
import 'entry_detail_page.dart';
import 'theme.dart';
import 'widgets/dialogs.dart';
import 'widgets/empty_state.dart';
import 'widgets/month_switcher.dart';
import 'widgets/photo_viewer.dart';
import 'privacy.dart';

enum _LoanAction { edit, delete }

/// Each loan with what has been paid, the balance and a progress bar.
class LoansPage extends StatelessWidget {
  const LoansPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final loans = state.loans;
    if (state.loaded && loans.isEmpty) {
      return EmptyState(
        icon: Icons.account_balance_outlined,
        message: 'Track what you owe and watch it go down.',
        actionLabel: 'Add your first loan',
        onAction: () => showNewLoanForm(context),
      );
    }
    final split = splitPaidOff(loans, state.allEntries);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
      children: <Widget>[
        const MonthSwitcher(),
        for (final l in split.open)
          _LoanCard(
            loan: l,
            paid: state.loanPaid(l),
            balance: state.loanBalanceOf(l),
            due: state.loanDueOf(l),
            photo: state.loanPhotoFile(l),
            month: state.monthKeyValue,
          ),
        if (split.open.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 8, 4, 16),
            child: Text('Nothing left to pay on any loan.'),
          ),
        if (split.paidOff.isNotEmpty) _PaidOffSection(split: split),
      ],
    );
  }
}

/// The open loans' cards, for the Owed tab.
class LoanCards extends StatelessWidget {
  const LoanCards({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final split = splitPaidOff(state.loans, state.allEntries);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final l in split.open)
          _LoanCard(
            loan: l,
            paid: state.loanPaid(l),
            balance: state.loanBalanceOf(l),
            due: state.loanDueOf(l),
            photo: state.loanPhotoFile(l),
            month: state.monthKeyValue,
          ),
      ],
    );
  }
}

/// The Paid off card, for the Owed tab; nothing when no loan is paid off.
class PaidOffLoans extends StatelessWidget {
  const PaidOffLoans({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final split = splitPaidOff(state.loans, state.allEntries);
    if (split.paidOff.isEmpty) return const SizedBox.shrink();
    return _PaidOffSection(split: split);
  }
}

/// Loans with nothing left to pay, closed by default so they stay out of
/// the way: a count and the total paid off. Opened, one line per loan.
class _PaidOffSection extends StatelessWidget {
  const _PaidOffSection({required this.split});

  final LoanSplit split;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final small = theme.textTheme.bodyMedium
        ?.copyWith(fontFeatures: tabularFigures, color: muted);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text('Paid off · ${split.paidOff.length}',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600)),
        subtitle: Text('${peso(split.paidOffTotal)} paid in full',
            style: small),
        children: <Widget>[
          for (final p in split.paidOff)
            ListTile(
              title: Text(p.loan.name, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                p.finishedMonth == null
                    ? 'Paid off'
                    : 'Finished ${shortMonthLabel(p.finishedMonth!)}',
                style: small,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(peso(p.paid),
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(fontFeatures: tabularFigures)),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right, color: muted),
                ],
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _PaidOffLoanPage(loanId: p.loan.id),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A paid-off loan's full card, photo and every payment made on it.
class _PaidOffLoanPage extends StatelessWidget {
  const _PaidOffLoanPage({required this.loanId});

  final int? loanId;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final loan = state.loanById(loanId);
    if (loan == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This loan no longer exists.')),
      );
    }
    final theme = Theme.of(context);
    final payments = <Entry>[
      for (final e in state.allEntries)
        if (e.type == EntryType.loanPayment && e.loanId == loan.id) e,
    ]..sort((a, b) => b.date.compareTo(a.date));
    return Scaffold(
      appBar: AppBar(title: Text(loan.name)),
      body: SafeArea(top: false, child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: <Widget>[
          _LoanCard(
            loan: loan,
            paid: state.loanPaid(loan),
            balance: state.loanBalanceOf(loan),
            due: state.loanDueOf(loan),
            photo: state.loanPhotoFile(loan),
            month: state.monthKeyValue,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
            child: Text('Payments (${payments.length})',
                style: theme.textTheme.titleMedium),
          ),
          for (final e in payments)
            ListTile(
              title: Text(dayLabel(parseDateKey(e.date))),
              subtitle: e.note.trim().isEmpty ? null : Text(e.note.trim()),
              trailing: Text(
                peso(e.amount),
                style: theme.textTheme.bodyLarge
                    ?.copyWith(fontFeatures: tabularFigures),
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EntryDetailPage(entryId: e.id!),
                ),
              ),
            ),
        ],
      )),
    );
  }
}

class _LoanCard extends StatelessWidget {
  const _LoanCard({
    required this.loan,
    required this.paid,
    required this.balance,
    required this.due,
    required this.month,
    required this.photo,
  });

  /// Photo of the loan agreement, or null.
  final File? photo;

  final Loan loan;
  final int paid;
  final int balance;

  /// Still due in the selected month.
  final int due;

  /// Selected month, "yyyy-MM".
  final String month;



  void _pay(BuildContext context) {
    showPayLoan(context, loan);
  }

  Future<void> _onAction(BuildContext context, _LoanAction action) async {
    final state = AppScope.read(context);
    switch (action) {
      case _LoanAction.edit:
        await showEditLoanForm(context, loan);
      case _LoanAction.delete:
        final ok = await confirm(
          context,
          title: 'Delete ${loan.name}?',
          message: 'This loan and the money received for it will be '
              'removed.',
          confirmLabel: 'Delete',
          destructive: true,
        );
        if (!ok) return;
        try {
          await state.deleteLoan(loan);
        } on ActionNotAllowed catch (e) {
          if (!context.mounted) return;
          showMessage(context, e.message);
        } catch (e) {
          if (!context.mounted) return;
          showMessage(context, 'Something went wrong: $e');
        }
    }
  }

  /// "1 of 6 paid" for an installment loan.
  String _countText() {
    if (loan.plan == LoanPlan.full) return loan.plan.label;
    return '${paymentsCovered(loan, paid)} of ${loan.paymentCount} paid';
  }

  /// "Nov 2026 – Apr 2027 · 5th", or "by 15 Nov 2026" for a one-time loan
  /// ("by Nov 2026" with no day set).
  String _spanText() {
    final day = loan.dueDay;
    final due = day == null ? '' : ' · ${ordinalDay(day)}';
    if (loan.plan == LoanPlan.full) {
      final month = shortMonthLabel(loan.startMonth);
      if (day == null) return 'by $month';
      return 'by ${dayInMonth(parseMonthKey(loan.startMonth), day).day} $month';
    }
    final last = monthKey(
        addMonths(parseMonthKey(loan.startMonth), loan.paymentCount - 1));
    return '${shortMonthLabel(loan.startMonth)} – ${shortMonthLabel(last)}$due';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final progress = loan.principal <= 0
        ? 1.0
        : (paid / loan.principal).clamp(0.0, 1.0).toDouble();
    final small = theme.textTheme.bodyMedium
        ?.copyWith(fontFeatures: tabularFigures, color: muted);
    final done = balance == 0;
    final green = incomeColor(context);

    // Status pill: what this month asks of you.
    final String pillText;
    final Color pillColor;
    if (done) {
      pillText = 'Paid off';
      pillColor = green;
    } else if (due > 0) {
      pillText = 'Due this month · ${peso(due)}';
      pillColor = billsColor(context);
    } else if (monthsBetween(loan.startMonth, month) < 0) {
      // A one-time loan already says "by 15 Jan 2027" beside this.
      pillText = loan.plan == LoanPlan.full
          ? 'Not due yet'
          : 'Starts ${shortMonthLabel(loan.startMonth)}';
      pillColor = muted;
    } else {
      pillText = 'Nothing due this month';
      pillColor = green;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // Name and actions
            Row(
              children: <Widget>[
                if (photo != null) ...<Widget>[
                  _Thumbnail(file: photo!, title: loan.name),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    loan.name,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!done)
                  FilledButton.tonal(
                    onPressed: () => _pay(context),
                    child: const Text('Pay'),
                  ),
                PopupMenuButton<_LoanAction>(
                  tooltip: 'More',
                  onSelected: (a) => _onAction(context, a),
                  itemBuilder: (_) => const <PopupMenuEntry<_LoanAction>>[
                    PopupMenuItem<_LoanAction>(
                      value: _LoanAction.edit,
                      child: Text('Edit'),
                    ),
                    PopupMenuItem<_LoanAction>(
                      value: _LoanAction.delete,
                      child: Text('Delete'),
                    ),
                  ],
                ),
              ],
            ),

            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  // The one number to read first
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            peso(balance),
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              fontFeatures: tabularFigures,
                              color: done
                                  ? green
                                  : theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text('left of ${peso(loan.principal)}',
                            style: small),
                      ),
                    ],
                  ),

                  // Progress and its numbers
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child:
                        LinearProgressIndicator(value: progress, minHeight: 8),
                  ),
                  const SizedBox(height: 6),
                  // Side by side when both fit, else one under the other.
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 12,
                      children: <Widget>[
                        Text('${peso(paid)} paid · ${_countText()}',
                            style: small),
                        if (loan.plan == LoanPlan.monthly)
                          Text('${peso(loan.installment)} / month',
                              style: small),
                      ],
                    ),
                  ),

                  // This month
                  const SizedBox(height: 14),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: pillColor.withAlpha(36),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          pillText,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: pillColor,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                      ),
                      Text(_spanText(), style: small),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.file, required this.title});

  final File file;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'View photo',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => showPhotoViewer(context, file, title),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.file(
            file,
            width: 44,
            height: 44,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => const SizedBox(
              width: 44,
              height: 44,
              child: Icon(Icons.broken_image_outlined),
            ),
          ),
        ),
      ),
    );
  }
}
