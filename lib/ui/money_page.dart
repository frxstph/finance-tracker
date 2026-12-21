import 'package:flutter/material.dart';

import '../data/app_prefs.dart';
import '../domain/accounts.dart';
import '../domain/models.dart';
import '../domain/money.dart';
import '../state/app_state.dart';
import 'account_form_page.dart';
import 'accounts_page.dart';
import 'money_sheets.dart';
import 'theme.dart';
import 'widgets/count_cash_dialog.dart';
import 'widgets/parallax_header.dart';

/// Opens "Your money".
Future<void> showMoneyPage(BuildContext context) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const MoneyPage()),
  );
}

/// Where the money is: net worth (cash, savings, owed to you, what you
/// owe), Cash and every account with its balance, and the savings funds with what they hold and what is
/// owed back to them.
class MoneyPage extends StatelessWidget {
  const MoneyPage({super.key});

  Future<void> _countAll(BuildContext context) async {
    final state = AppScope.read(context);
    final ids = <int?>[null, for (final a in state.accounts) a.id];
    for (final id in ids) {
      if (!context.mounted) return;
      await showCountDialog(context, accountId: id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final rate = PrefsScope.of(context).usdRate;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final accounts = state.accounts;
    final funds = <Bill>[
      for (final b in state.bills)
        if (b.savings && (b.active || state.fundOf(b).balance > 0)) b,
    ];
    final total = state.accountsTotal;
    final count = accounts.length + 1;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Your money'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Add account',
            icon: const Icon(Icons.add),
            onPressed: () => showAccountForm(context),
          ),
        ],
      ),
      body: SafeArea(top: false, child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: <Widget>[
          ParallaxHeader(child: Card(
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Net worth',
                      style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      formatPeso(state.netWorth),
                      maxLines: 1,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: balanceColor(context, state.netWorth),
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  _WorthLine(
                    label: count == 1
                        ? 'Cash on hand'
                        : 'Cash on hand · $count accounts',
                    value: formatPeso(total),
                  ),
                  if (state.savingsTotal > 0)
                    _WorthLine(
                        label: 'Savings',
                        value: formatPeso(state.savingsTotal)),
                  if (state.owedToMe > 0)
                    _WorthLine(
                      label: 'Owed to you',
                      value: '+${formatPeso(state.owedToMe)}',
                      color: incomeColor(context),
                    ),
                  if (state.loansOwed + state.iOwePeople > 0)
                    _WorthLine(
                      label: 'You owe',
                      value:
                          '−${formatPeso(state.loansOwed + state.iOwePeople)}',
                      color: debtColor(context),
                    ),
                ],
              ),
            ),
          )),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                FilledButton.tonalIcon(
                  onPressed: () => showMoveMoneySheet(context),
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Move money'),
                ),
                TextButton(
                  onPressed: () => _countAll(context),
                  child: Text(count == 1 ? 'Count' : 'Count all'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
            child: Text('Accounts', style: theme.textTheme.titleMedium),
          ),
          _AccountRow(accountId: null, name: 'Cash', rate: rate),
          for (final a in accounts)
            _AccountRow(accountId: a.id, name: a.name, usd: a.usd, rate: rate),
          if (accounts.isEmpty)
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Add an account'),
              subtitle: const Text('GCash, Maya, a bank, Wise'),
              onTap: () => showAccountForm(context),
            ),
          if (funds.isNotEmpty) ...<Widget>[
            const Divider(height: 24),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child:
                        Text('Savings', style: theme.textTheme.titleMedium),
                  ),
                  Text(
                    formatPeso(state.savingsTotal),
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontFeatures: tabularFigures),
                  ),
                ],
              ),
            ),
            for (final f in funds) _FundRow(fund: f),
          ],
          const Divider(height: 24),
          ListTile(
            title: const Text('Dollar rate'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text('${formatPeso(rate)} per \$1',
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, color: muted),
              ],
            ),
            onTap: () => showUsdRateDialog(context),
          ),
        ],
      )),
    );
  }
}

/// One line under Net worth: "Savings ₱6,500".
class _WorthLine extends StatelessWidget {
  const _WorthLine({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(
            top: BorderSide(color: theme.colorScheme.outlineVariant)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(label,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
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
  }
}

/// A plain letter instead of each app's brand colours, so the screen keeps
/// the app's own colours.
class _Letter extends StatelessWidget {
  const _Letter(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final letter = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return CircleAvatar(
      radius: 18,
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
      foregroundColor: theme.colorScheme.onSurface,
      child: Text(letter,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
    );
  }
}

enum _AccountAction { count, move, edit, qr }

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.accountId,
    required this.name,
    required this.rate,
    this.usd = false,
  });

  final int? accountId;
  final String name;
  final bool usd;
  final int rate;

  Future<void> _open(BuildContext context) async {
    final state = AppScope.read(context);
    final account = state.accountById(accountId);
    final action = await showModalBottomSheet<_AccountAction>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.calculate_outlined),
              title: Text('Count $name'),
              subtitle: Text(accountId == null
                  ? 'Type the cash you really have'
                  : 'Type the balance your $name app shows'),
              onTap: () => Navigator.of(sheetContext).pop(_AccountAction.count),
            ),
            ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: Text('Move money from $name'),
              onTap: () => Navigator.of(sheetContext).pop(_AccountAction.move),
            ),
            if (account != null) ...<Widget>[
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Edit account'),
                onTap: () =>
                    Navigator.of(sheetContext).pop(_AccountAction.edit),
              ),
              if (account.photo != null)
                ListTile(
                  leading: const Icon(Icons.qr_code_2),
                  title: const Text('Show QR code'),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_AccountAction.qr),
                ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _AccountAction.count:
        await showCountDialog(context, accountId: accountId);
      case _AccountAction.move:
        await showMoveMoneySheet(context, from: accountId);
      case _AccountAction.edit:
        if (account != null) await showAccountForm(context, existing: account);
      case _AccountAction.qr:
        await showAccountsPage(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final balance = state.balanceOf(accountId);
    final style = theme.textTheme.bodyLarge?.copyWith(
      fontWeight: FontWeight.w600,
      fontFeatures: tabularFigures,
      color: balance == 0
          ? theme.colorScheme.onSurfaceVariant
          : balance < 0
              ? debtColor(context)
              : null,
    );
    return ListTile(
      leading: _Letter(name),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: usd
          ? Text('≈ ${formatPeso(balance)} at ${formatPeso(rate)}',
              style: theme.textTheme.bodySmall)
          : null,
      trailing: Text(
        usd ? formatUsd(toUsdCents(balance, rate)) : formatPeso(balance),
        style: style,
      ),
      onTap: () => _open(context),
    );
  }
}

enum _FundAction { take, putBack }

class _FundRow extends StatelessWidget {
  const _FundRow({required this.fund});

  final Bill fund;

  Future<void> _open(BuildContext context) async {
    final action = await showModalBottomSheet<_FundAction>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.south_west),
              title: Text('Take from ${fund.name}'),
              onTap: () => Navigator.of(sheetContext).pop(_FundAction.take),
            ),
            ListTile(
              leading: const Icon(Icons.north_east),
              title: Text('Put back to ${fund.name}'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_FundAction.putBack),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _FundAction.take:
        await showMoveMoneySheet(context, fund: fund);
      case _FundAction.putBack:
        await showPutBackDialog(context, fund);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final f = state.fundOf(fund);
    return ListTile(
      leading: _Letter(fund.name),
      title: Text(fund.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: f.owed > 0 || fund.keptIn.trim().isNotEmpty
          ? Text(
              <String>[
                if (fund.keptIn.trim().isNotEmpty) 'In ${fund.keptIn.trim()}',
                if (f.owed > 0) 'You owe it ${formatPeso(f.owed)}',
              ].join(' · '),
              style: theme.textTheme.bodySmall)
          : null,
      trailing: Text(
        formatPeso(f.balance),
        style: theme.textTheme.bodyLarge?.copyWith(
          fontWeight: FontWeight.w600,
          fontFeatures: tabularFigures,
        ),
      ),
      onTap: () => _open(context),
    );
  }
}
