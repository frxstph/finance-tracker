import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/app_prefs.dart';
import '../data/backup.dart';
import '../data/device_bridge.dart';
import '../domain/money.dart';
import '../state/app_state.dart';
import '../state/books_controller.dart';
import '../state/lock_controller.dart';
import 'books_pages.dart';
import 'money_sheets.dart';
import 'pin_pages.dart';
import 'theme.dart';
import 'widgets/dialogs.dart';
import 'track_mode_page.dart';

/// App lock, backups, CSV export and the app version.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _busy = false;

  Future<void> _export() async {
    final state = AppScope.read(context);
    final lock = LockScope.read(context);
    setState(() => _busy = true);
    try {
      await lock.whileAway(state.exportBackup);
    } catch (e) {
      if (mounted) showMessage(context, 'Could not export: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final state = AppScope.read(context);
    final FilePickerResult? result =
        await LockScope.read(context).whileAway(
      () => FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: false,
      ),
    );
    if (!mounted) return;
    final path =
        result == null || result.files.isEmpty ? null : result.files.first.path;
    if (path == null) return;

    setState(() => _busy = true);
    BackupContents? read;
    try {
      read = await state.readBackup(path);
    } on FormatException catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showMessage(context, e.message);
      }
      return;
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showMessage(context, 'Could not read the backup: $e');
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final BackupContents? contents = read;
    if (contents == null) return;

    final ok = await confirm(
      context,
      title: 'Restore this backup?',
      message: 'This replaces everything on this phone with the backup '
          '(${contents.bills.length} bills, ${contents.loans.length} loans, '
          '${contents.incomes.length} monthly incomes, '
          '${contents.entries.length} entries, '
          '${contents.receipts.length} photos).',
      confirmLabel: 'Restore',
      destructive: true,
    );
    if (!ok || !mounted) return;

    setState(() => _busy = true);
    try {
      await state.restoreBackup(contents);
      if (mounted) showMessage(context, 'Backup restored.');
    } on RestorePhotosException {
      if (mounted) {
        showMessage(context,
            'Data restored, but the receipt photos could not be replaced.');
      }
    } catch (e) {
      if (mounted) {
        showMessage(context, 'Restore failed. Nothing was changed. ($e)');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportCsv() async {
    final state = AppScope.read(context);
    final lock = LockScope.read(context);
    if (state.allEntries.isEmpty) {
      showMessage(context, 'No entries to export yet.');
      return;
    }
    setState(() => _busy = true);
    try {
      await lock.whileAway(state.exportCsv);
    } catch (e) {
      if (mounted) showMessage(context, 'Could not export: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleLock(bool on) async {
    final lock = LockScope.read(context);
    if (on) {
      final pin = await askNewPin(context);
      if (pin == null || !mounted) return;
      await lock.setPin(pin.pin, pin.digits);
      if (mounted) showMessage(context, 'App lock is on.');
    } else {
      final ok = await askCurrentPin(context, title: 'Turn off app lock');
      if (!ok || !mounted) return;
      await lock.disable();
      if (mounted) showMessage(context, 'App lock is off.');
    }
  }

  Future<void> _changePin() async {
    final lock = LockScope.read(context);
    final ok = await askCurrentPin(context, title: 'Change PIN');
    if (!ok || !mounted) return;
    final pin = await askNewPin(context, digits: lock.digits);
    if (pin == null || !mounted) return;
    await lock.setPin(pin.pin, pin.digits);
    if (mounted) showMessage(context, 'PIN changed.');
  }

  Future<void> _toggleBiometrics(bool on) async {
    final lock = LockScope.read(context);
    if (on) {
      final ok = await lock
          .confirmBiometrics('Confirm to use fingerprint or face unlock');
      if (!ok || !mounted) return;
    }
    await lock.setBiometrics(on);
  }

  /// Asks for notification permission when needed. False (with a note)
  /// when they stay off.
  Future<bool> _notificationsOk() async {
    var allowed = await DeviceBridge.notificationsAllowed();
    if (!allowed) {
      final asked = await DeviceBridge.askNotifications();
      if (asked) await DeviceBridge.waitForResume();
      allowed = await DeviceBridge.notificationsAllowed();
    }
    if (!mounted) return false;
    if (!allowed) {
      showMessage(
        context,
        'Notifications are off for this app. Turn them on in your phone’s '
        'settings, then try again.',
      );
    }
    return allowed;
  }

  Future<void> _toggleReminders(bool on) async {
    final prefs = PrefsScope.read(context);
    if (!on) {
      await prefs.setReminders(false);
      return;
    }
    if (!await _notificationsOk()) return;
    await prefs.setReminders(true);
    if (mounted) showMessage(context, 'Reminders are on.');
  }

  Future<void> _togglePayday(bool on) async {
    final prefs = PrefsScope.read(context);
    if (on && !await _notificationsOk()) return;
    await prefs.setPaydayNudge(on);
  }

  Future<void> _toggleCheckIn(bool on) async {
    final prefs = PrefsScope.read(context);
    if (on && !await _notificationsOk()) return;
    await prefs.setCheckIn(on);
  }

  Future<void> _pickCheckInTime() async {
    final prefs = PrefsScope.read(context);
    final m = prefs.checkInMinutes;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
    );
    if (picked == null) return;
    await prefs.setCheckInMinutes(picked.hour * 60 + picked.minute);
  }

  String _checkInTime(AppPrefs prefs) {
    final m = prefs.checkInMinutes;
    return DateFormat('h:mm a').format(DateTime(2000, 1, 1, m ~/ 60, m % 60));
  }

  Future<void> _toggleAutoBackup(bool on) async {
    final books = BooksScope.read(context);
    await PrefsScope.read(context).setAutoBackup(on);
    if (on) await books.weeklyBackup();
  }

  String _backupLine(AppPrefs prefs) {
    final at = prefs.backupAt(BooksScope.of(context).active.id);
    if (!prefs.autoBackup) return 'Off';
    if (at == null) return 'Once a week, when you open the app';
    return 'Once a week · last one '
        '${DateFormat('d MMM, h:mm a').format(at)}';
  }

  @override
  Widget build(BuildContext context) {
    final lock = LockScope.of(context);
    final prefs = PrefsScope.of(context);
    final missing = AppScope.of(context).missingDueDays;
    final theme = Theme.of(context);
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            text,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.primary),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(top: false, child: ListView(
        children: <Widget>[
          if (_busy) const LinearProgressIndicator(),
          heading('App lock'),
          SwitchListTile(
            secondary: const Icon(Icons.lock_outline),
            title: const Text('Lock the app'),
            subtitle: Text(lock.enabled
                ? 'Asks for your ${lock.digits}-digit PIN when you open it'
                : 'Ask for a PIN when the app opens'),
            value: lock.enabled,
            onChanged: _busy ? null : _toggleLock,
          ),
          if (lock.enabled) ...<Widget>[
            ListTile(
              leading: const Icon(Icons.pin_outlined),
              title: const Text('Change PIN'),
              subtitle: const Text('Switch between 4 and 6 digits here too'),
              onTap: _changePin,
            ),
            SwitchListTile(
              secondary: const Icon(Icons.fingerprint),
              title: const Text('Use fingerprint or face'),
              subtitle: Text(lock.biometricsAvailable
                  ? 'Your PIN still works as a backup'
                  : 'Not set up on this phone'),
              value: lock.biometrics,
              onChanged: lock.biometricsAvailable ? _toggleBiometrics : null,
            ),
          ],
          const Divider(),
          heading('How you keep track'),
          ListTile(
            leading: Icon(prefs.countMode
                ? Icons.savings_outlined
                : Icons.receipt_long_outlined),
            title: Text(
                prefs.countMode ? 'Just count my money' : 'Log every spend'),
            subtitle: Text(prefs.countMode
                ? 'Count what’s in your wallet and apps now and then'
                : 'Scan or type each spend'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showTrackModePage(context),
          ),
          const Divider(),
          heading('Look'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: <Widget>[
                for (final m in const <ThemeMode>[
                  ThemeMode.light,
                  ThemeMode.dark,
                  ThemeMode.system,
                ]) ...<Widget>[
                  if (m != ThemeMode.light) const SizedBox(width: 10),
                  Expanded(
                    child: _ThemeTile(
                      mode: m,
                      selected: prefs.theme == m,
                      onTap: () => prefs.setTheme(m),
                    ),
                  ),
                ],
              ],
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.visibility_off_outlined),
            title: const Text('Start with amounts hidden'),
            subtitle: const Text('Tap the eye on Dashboard to show them'),
            value: prefs.startHidden,
            onChanged: prefs.setStartHidden,
          ),
          const Divider(),
          heading('Reminders'),
          SwitchListTile(
            secondary: const Icon(Icons.notifications_outlined),
            title: const Text('Due date reminders'),
            subtitle: Text(
              'The evening before and the morning a bill or loan is due'
              '${missing > 0 ? '. $missing ${missing == 1 ? 'item has' : 'items have'} no due day and won’t get one.' : ''}',
            ),
            value: prefs.reminders,
            onChanged: _toggleReminders,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.payments_outlined),
            title: const Text('Payday nudge'),
            subtitle: const Text('The morning your monthly income is due'),
            value: prefs.paydayNudge,
            onChanged: _togglePayday,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.bedtime_outlined),
            title: const Text('Night check-in'),
            subtitle: Text('Every day at ${_checkInTime(prefs)}, if nothing '
                'was added'),
            value: prefs.checkIn,
            onChanged: _toggleCheckIn,
          ),
          if (prefs.checkIn)
            ListTile(
              leading: const Icon(Icons.schedule),
              title: const Text('Check-in time'),
              subtitle: Text(_checkInTime(prefs)),
              onTap: _pickCheckInTime,
            ),
          const Divider(),
          heading('Money'),
          ListTile(
            leading: const Icon(Icons.currency_exchange),
            title: const Text('Dollar rate'),
            subtitle: Text('${formatPeso(prefs.usdRate)} per \$1, for dollar '
                'accounts like Wise'),
            onTap: () => showUsdRateDialog(context),
          ),
          const Divider(),
          heading('Books'),
          ListTile(
            leading: const Icon(Icons.menu_book_outlined),
            title: const Text('Books'),
            subtitle: Text(BooksScope.of(context).several
                ? '${BooksScope.of(context).books.length} books · '
                    '${BooksScope.of(context).active.name} open'
                : 'Keep separate books, like Personal and Business'),
            onTap: () => showBooksPage(context),
          ),
          const Divider(),
          heading('Your data'),
          SwitchListTile(
            secondary: const Icon(Icons.cloud_done_outlined),
            title: const Text('Weekly backup'),
            subtitle: Text('${_backupLine(prefs)}\nSaved in Download › '
                'Finance backups. Keeps the last 4.'),
            isThreeLine: true,
            value: prefs.autoBackup,
            onChanged: _busy ? null : _toggleAutoBackup,
          ),
          ListTile(
            leading: const Icon(Icons.upload_file_outlined),
            title: const Text('Export backup'),
            subtitle: const Text('Save a zip to Drive, Files or anywhere'),
            enabled: !_busy,
            onTap: _export,
          ),
          ListTile(
            leading: const Icon(Icons.settings_backup_restore),
            title: const Text('Restore backup'),
            subtitle: const Text('Replace everything with a backup zip'),
            enabled: !_busy,
            onTap: _restore,
          ),
          ListTile(
            leading: const Icon(Icons.table_view_outlined),
            title: const Text('Export entries (CSV)'),
            subtitle: const Text('Opens in Excel or Google Sheets'),
            enabled: !_busy,
            onTap: _exportCsv,
          ),
          const Divider(),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Finance Tracker'),
            subtitle: Text('Version $appVersion · works offline'),
          ),
        ],
      )),
    );
  }
}

/// A small picture of the app in that look, with its name. The chosen one
/// gets a green outline and a check.
class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final ThemeMode mode;
  final bool selected;
  final VoidCallback onTap;

  static const _light = (page: Color(0xFFF6F4EF), card: Color(0xFFFFFFFF),
      line: Color(0xFFE6E1D8), hero: Color(0xFF1F1E1B));
  static const _dark = (page: Color(0xFF161513), card: Color(0xFF22211E),
      line: Color(0xFF34322D), hero: Color(0xFF2B2A26));

  Widget _screen(
      ({Color page, Color card, Color line, Color hero}) c) {
    Widget tile() => Expanded(
          child: Container(
            height: 14,
            decoration: BoxDecoration(
              color: c.card,
              border: Border.all(color: c.line),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        );
    return Container(
      color: c.page,
      padding: const EdgeInsets.all(7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            height: 24,
            decoration: BoxDecoration(
              color: c.hero,
              borderRadius: BorderRadius.circular(5),
            ),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.only(left: 6),
            child: Container(
              width: 22,
              height: 5,
              decoration: BoxDecoration(
                color: const Color(0xFFA8E6C1),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Row(children: <Widget>[tile(), const SizedBox(width: 4), tile()]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = switch (mode) {
      ThemeMode.light => 'Light',
      ThemeMode.dark => 'Dark',
      ThemeMode.system => 'Phone',
    };
    final picture = switch (mode) {
      ThemeMode.light => _screen(_light),
      ThemeMode.dark => _screen(_dark),
      ThemeMode.system => Row(
          children: <Widget>[
            Expanded(
              child: ClipRect(
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: 0.5,
                  child: SizedBox(width: 200, child: _screen(_light)),
                ),
              ),
            ),
            Expanded(
              child: ClipRect(
                child: Align(
                  alignment: Alignment.centerRight,
                  widthFactor: 0.5,
                  child: SizedBox(width: 200, child: _screen(_dark)),
                ),
              ),
            ),
          ],
        ),
    };
    return Semantics(
      button: true,
      selected: selected,
      label: '$label theme',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 70,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: selected ? scheme.primary : scheme.outlineVariant,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ExcludeSemantics(child: picture),
                  ),
                ),
                if (selected)
                  Positioned(
                    top: -6,
                    right: -6,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: scheme.surface, width: 2),
                      ),
                      child: Icon(Icons.check,
                          size: 13, color: scheme.onPrimary),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
