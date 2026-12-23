import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Small settings kept in their own file (not in backups).
class AppPrefs extends ChangeNotifier {
  AppPrefs._(this._file);

  final File _file;
  bool _reminders = false;
  int _usdRate = 6400;
  bool _startHidden = false;
  ThemeMode _theme = ThemeMode.system;
  bool _paydayNudge = false;
  bool _checkIn = false;
  int _checkInMinutes = 21 * 60;
  bool _autoBackup = true;
  Map<String, int> _backupAt = <String, int>{};
  bool _setupSeen = false;
  Set<String> _tipsSeen = <String>{};
  bool _countMode = false;

  /// "Just count my money": count what's in each account now and then
  /// instead of logging every spend. Off = log every spend.
  bool get countMode => _countMode;

  /// The first-start "How do you want to keep track?" was answered.
  bool _modeAsked = false;
  bool get modeAsked => _modeAsked;

  /// Pesos per US dollar, in centavos (6400 = ₱64.00 per \$1). Converts
  /// dollar accounts (Wise) for typing in and showing.
  int get usdRate => _usdRate;

  /// Due date reminders on or off. Off until turned on in Settings, since
  /// it needs notification permission.
  bool get reminders => _reminders;

  /// Open the app with amounts hidden (the eye on Dashboard shows them).
  bool get startHidden => _startHidden;

  /// Light, dark, or follow the phone.
  ThemeMode get theme => _theme;

  /// A notification the morning a monthly income is due.
  bool get paydayNudge => _paydayNudge;

  /// A notification each evening at [checkInMinutes] when nothing was
  /// spent that day.
  bool get checkIn => _checkIn;

  /// Minutes after midnight for the night check-in (21:00 = 1260).
  int get checkInMinutes => _checkInMinutes;

  /// Save a backup to Download › Finance backups once a week.
  bool get autoBackup => _autoBackup;

  /// When the open books last got a weekly backup, or null.
  DateTime? backupAt(int bookId) {
    final ms = _backupAt['$bookId'];
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// The first-run setup was shown (or skipped).
  bool get setupSeen => _setupSeen;

  /// A tip that was closed with Got it.
  bool tipSeen(String id) => _tipsSeen.contains(id);

  static Future<AppPrefs> open() async {
    final dir = await getApplicationSupportDirectory();
    final prefs = AppPrefs._(File(p.join(dir.path, 'prefs.json')));
    try {
      if (await prefs._file.exists()) {
        final json = jsonDecode(await prefs._file.readAsString());
        if (json is Map<String, Object?>) prefs._read(json);
      }
    } catch (_) {
      // Unreadable: keep the defaults.
    }
    return prefs;
  }

  void _read(Map<String, Object?> json) {
    _reminders = json['reminders'] == true;
    final rate = json['usd_rate'];
    if (rate is int && rate > 0) _usdRate = rate;
    _startHidden = json['start_hidden'] == true;
    _theme = switch (json['theme']) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    _paydayNudge = json['payday_nudge'] == true;
    _checkIn = json['check_in'] == true;
    final m = json['check_in_minutes'];
    if (m is int && m >= 0 && m < 24 * 60) _checkInMinutes = m;
    _autoBackup = json['auto_backup'] != false;
    final at = json['backup_at'];
    if (at is Map) {
      _backupAt = <String, int>{
        for (final e in at.entries)
          if (e.value is int) '${e.key}': e.value as int,
      };
    }
    _setupSeen = json['setup_seen'] == true;
    _countMode = json['count_mode'] == true;
    _modeAsked = json['mode_asked'] == true;
    final tips = json['tips_seen'];
    if (tips is List) _tipsSeen = <String>{for (final t in tips) '$t'};
  }

  Future<void> _set(void Function() change) async {
    change();
    notifyListeners();
    await _save();
  }

  Future<void> setReminders(bool on) => _set(() => _reminders = on);

  Future<void> setUsdRate(int centavosPerDollar) async {
    if (centavosPerDollar <= 0) return;
    await _set(() => _usdRate = centavosPerDollar);
  }

  Future<void> setStartHidden(bool on) => _set(() => _startHidden = on);

  Future<void> setTheme(ThemeMode mode) => _set(() => _theme = mode);

  Future<void> setPaydayNudge(bool on) => _set(() => _paydayNudge = on);

  Future<void> setCheckIn(bool on) => _set(() => _checkIn = on);

  Future<void> setCheckInMinutes(int minutes) =>
      _set(() => _checkInMinutes = minutes.clamp(0, 24 * 60 - 1));

  Future<void> setAutoBackup(bool on) => _set(() => _autoBackup = on);

  Future<void> markBackup(int bookId, DateTime at) =>
      _set(() => _backupAt['$bookId'] = at.millisecondsSinceEpoch);

  Future<void> markSetupSeen() => _set(() => _setupSeen = true);

  Future<void> markTipSeen(String id) => _set(() => _tipsSeen.add(id));

  Future<void> setCountMode(bool on) => _set(() {
        _countMode = on;
        _modeAsked = true;
      });

  Future<void> _save() async {
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(jsonEncode(<String, Object?>{
      'reminders': _reminders,
      'usd_rate': _usdRate,
      'start_hidden': _startHidden,
      'theme': switch (_theme) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      },
      'payday_nudge': _paydayNudge,
      'check_in': _checkIn,
      'check_in_minutes': _checkInMinutes,
      'auto_backup': _autoBackup,
      'backup_at': _backupAt,
      'setup_seen': _setupSeen,
      'tips_seen': _tipsSeen.toList(),
      'count_mode': _countMode,
      'mode_asked': _modeAsked,
    }), flush: true);
    await tmp.rename(_file.path);
  }
}

/// Gives the widget tree access to [AppPrefs].
class PrefsScope extends InheritedNotifier<AppPrefs> {
  const PrefsScope({super.key, required AppPrefs prefs, required super.child})
      : super(notifier: prefs);

  /// Without listening for changes: for use in callbacks.
  static AppPrefs read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<PrefsScope>();
    assert(scope != null, 'No PrefsScope above this widget');
    return scope!.notifier!;
  }

  static AppPrefs of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<PrefsScope>();
    assert(scope != null, 'No PrefsScope above this widget');
    return scope!.notifier!;
  }
}
