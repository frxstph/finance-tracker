import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';

import '../data/app_prefs.dart';
import '../data/device_bridge.dart';
import '../data/receipt_reader.dart';
import '../domain/receipt_match.dart';
import '../domain/receipt_parser.dart';
import '../state/app_state.dart';
import '../state/books_controller.dart';
import '../state/lock_controller.dart';

import 'accounts_page.dart';
import 'bill_form_page.dart';
import 'books_pages.dart';
import 'calculator_page.dart';
import 'bills_page.dart';
import 'budget_sheet.dart';
import 'dashboard_page.dart';
import 'entries_page.dart';
import 'import_page.dart';
import 'owed_page.dart';
import 'quick_add_page.dart';
import 'scan_camera_page.dart';
import 'theme.dart';
import 'privacy.dart';
import 'privacy_gate.dart';
import 'settings_page.dart';
import 'setup_page.dart';
import 'track_mode_page.dart';
import 'count_money_page.dart';
import 'widgets/app_sheet.dart';
import 'widgets/celebration.dart';
import 'widgets/count_cash_dialog.dart';
import 'widgets/dialogs.dart';
import 'widgets/group_card.dart';
import 'widgets/name_amount_dialog.dart';
import 'widgets/pop_icon.dart';
import 'widgets/tab_scroll.dart';

/// Bottom navigation: Dashboard, Entries, a raised Scan button in the
/// middle, Monthly and Loans. Scan (camera, gallery or by hand) is how
/// spending is added on Dashboard and Entries; Monthly and Loans keep their
/// own add button.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  /// Switches to tab [index] (0 Dashboard, 1 Entries, 2 Monthly, 3 Owed).
  static void showTab(BuildContext context, int index) {
    context.findAncestorStateOfType<_HomeShellState>()?._show(index);
  }

  /// Opens the Scan sheet (camera, photos or type it).
  static void openScan(BuildContext context) {
    context.findAncestorStateOfType<_HomeShellState>()?._openScan();
  }

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell>
    with SingleTickerProviderStateMixin {
  int _index = 0;

  /// Dashboard's Today (false) or Plan ahead (true).
  final ValueNotifier<bool> _planAhead = ValueNotifier<bool>(false);

  /// Plan ahead was on when you left Dashboard.
  bool _leftPlanAhead = false;
  bool _budgetOpen = false;

  late final List<Widget> _tabs = <Widget>[
    DashboardPage(planAhead: _planAhead),
    const EntriesPage(),
    const BillsPage(),
    const OwedPage(),
  ];

  /// Tabs fade and slide up a little as they come in.
  late final AnimationController _tabIn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late final Animation<double> _tabFade =
      CurvedAnimation(parent: _tabIn, curve: Curves.easeOut);
  late final Animation<Offset> _tabSlide = Tween<Offset>(
    begin: const Offset(0, 0.015),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _tabIn, curve: Curves.easeOutCubic));

  late final AppLifecycleListener _lifecycle;
  AppState? _state;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _checkLaunch);
    DeviceBridge.setLaunchListener(_checkLaunch);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkLaunch();
      _maybeSetup();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_state == null) {
      _state = AppScope.read(context);
      _state!.celebration.addListener(_celebrate);
    }
  }

  @override
  void dispose() {
    _state?.celebration.removeListener(_celebrate);
    DeviceBridge.setLaunchListener(null);
    _lifecycle.dispose();
    _tabIn.dispose();
    _planAhead.dispose();
    super.dispose();
  }

  void _show(int index) {
    if (index < 0 || index > 3 || index == _index) return;
    _goTo(index);
  }

  void _goTo(int tab) {
    // Switched off on the way out, so Dashboard is already on Today by the
    // time you see it again.
    if (_index == 0 && _planAhead.value) {
      _planAhead.value = false;
      _leftPlanAhead = true;
    }
    if (tab == 0) _backToToday();
    setState(() {
      _index = tab;
      _fabSmall = false;
    });
    _playTabIn();
  }

  /// Pressing Dashboard always shows Today. If Plan ahead had moved to a
  /// later month, that goes back to this month too.
  void _backToToday() {
    final wasPlanning = _planAhead.value || _leftPlanAhead;
    _planAhead.value = false;
    _leftPlanAhead = false;
    if (!wasPlanning) return;
    final state = AppScope.read(context);
    if (state.monthKeyValue.compareTo(state.currentMonthKey) > 0) {
      state.showThisMonth();
    }
  }

  void _playTabIn() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _tabIn.forward(from: 0.35);
  }

  /// A paid-off loan or debt: Coin pal cheers once the payment screen has
  /// closed.
  void _celebrate() {
    final c = _state?.celebration.value;
    if (c == null) return;
    _state!.celebration.value = null;
    Future<void>.delayed(const Duration(milliseconds: 450), () {
      if (mounted) showCelebration(context, c);
    });
  }

  /// Opened from the Scan widget, an app icon shortcut or a notification:
  /// go straight there (after the PIN, when the app is locked).
  Future<void> _checkLaunch() async {
    final action = await DeviceBridge.takeLaunch();
    if (action == null || !mounted) return;
    final lock = LockScope.read(context);
    if (lock.locked) {
      void waitForUnlock() {
        if (lock.locked) return;
        lock.removeListener(waitForUnlock);
        if (mounted) _runLaunch(action);
      }

      lock.addListener(waitForUnlock);
      return;
    }
    _runLaunch(action);
  }

  void _runLaunch(String action) {
    switch (action) {
      case 'scan':
        _openScanCamera();
      case 'add':
        _openQuickAdd();
      case 'count':
        if (PrefsScope.read(context).countMode) {
          showCountMoneyPage(context);
        } else {
          showCountCashDialog(context);
        }
      case 'monthly':
        _show(2);
      case 'budget':
        _openBudget();
    }
  }

  /// From the budget widget: the budget, over the Dashboard. Tapping the
  /// widget again while it's open doesn't open a second one.
  Future<void> _openBudget() async {
    if (_budgetOpen) return;
    _budgetOpen = true;
    if (_index != 0) _goTo(0);
    await showBudgetSheet(context);
    _budgetOpen = false;
  }

  /// A new book opens the 3-step setup once; so does a first start with
  /// nothing in it yet.
  Future<void> _maybeSetup() async {
    final books = BooksScope.read(context);
    final prefs = PrefsScope.read(context);
    final state = AppScope.read(context);
    final setupNow = books.takePendingSetup();
    // Last month under budget? (Not on a brand-new book.)
    if (!setupNow) {
      if (!state.loaded) {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        if (!mounted) return;
      }
      if (state.loaded) await state.checkBudgetWin();
      if (!mounted) return;
    }
    var show = setupNow;
    if (!show && !prefs.setupSeen) {
      if (!state.loaded) {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        if (!mounted) return;
      }
      show = state.loaded &&
          state.allEntries.isEmpty &&
          state.incomes.isEmpty &&
          state.bills.isEmpty &&
          state.loans.isEmpty;
      if (!show) await prefs.markSetupSeen();
    }
    if (!show || !mounted) return;
    await prefs.markSetupSeen();
    if (!mounted) return;
    if (!prefs.modeAsked) {
      await showTrackModePage(context);
      if (!mounted) return;
    }
    await showSetupPage(context);
  }

  /// The eye: hide or show amounts on every screen (and the widget).
  /// Showing them asks for the fingerprint or PIN when the lock is on.
  Future<void> _toggleHidden() async {
    if (amountsHidden.value && !await confirmShowAmounts(context)) return;
    if (!mounted) return;
    HapticFeedback.selectionClick();
    amountsHidden.value = !amountsHidden.value;
    AppScope.read(context).refreshView();
    setState(() {});
  }

  static const List<String> _titles = <String>[
    'Dashboard',
    'Entries',
    'Monthly',
    'Owed',
  ];

  void _openQuickAdd() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const QuickAddPage(),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
    );
  }

  /// With more than one book, the Dashboard's title is the open book's
  /// name; tap it to switch.
  Widget _title(BuildContext context) {
    final books = BooksScope.of(context);
    if (_index != 0 || !books.several) return Text(_titles[_index]);
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => showBooksSheet(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Dashboard',
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Flexible(
                  child: Text(books.active.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _actions() {
    final hidden = amountsHidden.value;
    final eye = IconButton(
      tooltip: hidden ? 'Show amounts' : 'Hide amounts',
      isSelected: hidden,
      icon: const Icon(Icons.visibility_outlined),
      selectedIcon: const Icon(Icons.visibility_off_outlined),
      onPressed: _toggleHidden,
    );
    if (_index != 0) return <Widget>[eye, const SizedBox(width: 4)];
    return <Widget>[
      eye,
      IconButton(
        tooltip: 'Calculator',
        icon: const Icon(Icons.calculate_outlined),
        onPressed: () => showCalculator(context),
      ),
      IconButton(
        tooltip: 'My accounts and QR codes',
        icon: const Icon(Icons.qr_code_2),
        onPressed: () => showAccountsPage(context),
      ),
      IconButton(
        tooltip: 'Settings',
        icon: const Icon(Icons.settings_outlined),
        onPressed: _openSettings,
      ),
    ];
  }

  /// On the Monthly tab, ask whether to add income, a bill or savings.
  Future<void> _chooseMonthlyAdd() async {
    final choice = await showAppSheet<int>(
      context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: Icon(Icons.arrow_downward, color: incomeColor(context)),
              title: const Text('Monthly income'),
              subtitle: const Text('Comes in on a set day each month'),
              onTap: () => Navigator.of(sheetContext).pop(0),
            ),
            ListTile(
              leading: Icon(Icons.receipt_long, color: billsColor(context)),
              title: const Text('Bill'),
              subtitle: const Text('Monthly, weekly, daily or one time'),
              onTap: () => Navigator.of(sheetContext).pop(1),
            ),
            ListTile(
              leading: const Icon(Icons.savings_outlined),
              title: const Text('Savings'),
              subtitle: const Text('Money you set aside on a schedule'),
              onTap: () => Navigator.of(sheetContext).pop(2),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 0) {
      await showNewIncomeDialog(context);
    } else {
      await showNewBillForm(context, savings: choice == 2);
    }
  }

  Widget? _addButton() {
    switch (_index) {
      case 2:
        return FloatingActionButton.extended(
          key: const ValueKey<String>('add-monthly'),
          heroTag: 'add-monthly',
          onPressed: _chooseMonthlyAdd,
          isExtended: !_fabSmall,
          tooltip: 'Add',
          icon: const Icon(Icons.add),
          label: const Text('Add'),
        );
      case 3:
        return FloatingActionButton.extended(
          key: const ValueKey<String>('add-owed'),
          heroTag: 'add-owed',
          onPressed: () =>
              showAddOwed(context, toMe: owedShowsToMe.value),
          isExtended: !_fabSmall,
          tooltip: 'Add',
          icon: const Icon(Icons.add),
          label: const Text('Add'),
        );
      default:
        // Dashboard and Entries add through the Scan button.
        return null;
    }
  }

  /// The middle Scan button: a sheet with the ways to add a spend.
  Future<void> _openScan() async {
    final theme = Theme.of(context);
    final choice = await showAppSheet<_ScanChoice>(
      context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('Add a spend', style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Scan a receipt and the app fills in the amount for you.',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              _ScanOption(
                icon: Icons.document_scanner_outlined,
                title: 'Scan a receipt',
                subtitle: 'Opens the camera',
                primary: true,
                onTap: () =>
                    Navigator.of(sheetContext).pop(_ScanChoice.camera),
              ),
              const SizedBox(height: 8),
              _ScanOption(
                icon: Icons.photo_library_outlined,
                title: 'Choose photos',
                subtitle: 'Receipts or e-wallet screenshots from your gallery',
                onTap: () =>
                    Navigator.of(sheetContext).pop(_ScanChoice.gallery),
              ),
              const SizedBox(height: 8),
              _ScanOption(
                icon: Icons.edit_outlined,
                title: 'Add without a photo',
                subtitle: 'Type the amount yourself',
                onTap: () =>
                    Navigator.of(sheetContext).pop(_ScanChoice.manual),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == _ScanChoice.manual) {
      _openQuickAdd();
      return;
    }
    if (choice == _ScanChoice.camera) {
      await _openScanCamera();
    } else {
      await _choosePhotos();
    }
  }

  /// The in-app scan camera; falls back to the phone's camera app when it
  /// can't start.
  Future<void> _openScanCamera() async {
    final result = await Navigator.of(context).push<ScanCameraResult>(
      MaterialPageRoute<ScanCameraResult>(
        fullscreenDialog: true,
        builder: (_) => const ScanCameraPage(),
      ),
    );
    if (!mounted || result == null) return;
    switch (result) {
      case ScanPhoto(:final path):
        await _readOne(path);
      case ScanUseGallery():
        await _choosePhotos();
      case ScanTypeIt():
        _openQuickAdd();
      case ScanUseSystemCamera():
        await _scanReceipt(ImageSource.camera);
    }
  }

  /// Most photos read in one go.
  static const int _maxPhotos = 30;

  /// Gallery with multi-select. One photo → Check and save, as with the
  /// camera; several → read them all, then Check before adding.
  Future<void> _choosePhotos() async {
    List<XFile> photos;
    try {
      photos = await LockScope.read(context).whileAway(
        () => ImagePicker().pickMultiImage(
          maxWidth: 2000,
          imageQuality: 85,
          limit: _maxPhotos,
        ),
      );
    } catch (e) {
      if (mounted) showMessage(context, 'Could not open your photos: $e');
      return;
    }
    if (photos.isEmpty || !mounted) return;
    if (photos.length == 1) {
      await _readOne(photos.single.path);
      return;
    }
    // Older phones' pickers may ignore the limit.
    if (photos.length > _maxPhotos) {
      showMessage(
        context,
        'Reading the first $_maxPhotos of ${photos.length} photos. Add the '
        'rest after.',
      );
      photos = photos.sublist(0, _maxPhotos);
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => ImportPage(
          photoPaths: <String>[for (final p in photos) p.path],
        ),
      ),
    );
  }

  /// Takes or picks the photo, reads it on the phone, then opens Check and
  /// save with what was found.
  Future<void> _scanReceipt(ImageSource source) async {
    final XFile? photo;
    try {
      photo = await LockScope.read(context).whileAway(
        () => ImagePicker().pickImage(
          source: source,
          maxWidth: 2000,
          imageQuality: 85,
        ),
      );
    } catch (e) {
      if (mounted) showMessage(context, 'Could not open the camera: $e');
      return;
    }
    if (photo == null || !mounted) return;
    await _readOne(photo.path);
  }

  /// Reads one photo, then opens Check and save with what was found.
  Future<void> _readOne(String path) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: <Widget>[
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              SizedBox(width: 16),
              Expanded(child: Text('Reading the receipt…')),
            ],
          ),
        ),
      ),
    );
    final guess = await ReceiptReader.read(path);
    // A receipt that pays one of your loans or bills goes in as that payment.
    final match = mounted
        ? matchPayment(guess, AppScope.read(context).paymentCandidates)
        : null;
    if (!mounted) return;
    Navigator.of(context).pop(); // the "Reading" dialog
    // A transfer to a person: Check and save asks what it was.
    if (guess.isPersonTransfer) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => ImportPage(
            photoPaths: <String>[path],
            guesses: <ReceiptGuess>[guess],
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => QuickAddPage(
          scan: ScannedReceipt(photoPath: path, guess: guess, match: match),
          initialType: match?.type,
          initialLoanId: match?.loanId,
          initialBillId: match?.billId,
        ),
      ),
    );
  }

  /// Tab bar slots: Dashboard, Entries, (Scan), Monthly, Owed.
  int get _navIndex => _index < 2 ? _index : _index + 1;

  void _onNav(int i) {
    if (i == 2) {
      _openScan();
      return;
    }
    final tab = i < 2 ? i : i - 1;
    if (tab == _index) {
      // Tapping the tab you're on scrolls it back to the top.
      tabReselect.reselect(tab);
      if (tab == 0) _backToToday();
      setState(() => _fabSmall = false);
      return;
    }
    _goTo(tab);
  }

  /// The Add button shrinks to a round + while you scroll down, so it
  /// doesn't cover the rows, and grows back when you scroll up.
  bool _fabSmall = false;

  bool _onUserScroll(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final small = n.direction == ScrollDirection.reverse
        ? true
        : n.direction == ScrollDirection.forward
            ? false
            : (n.metrics.pixels <= 0 ? false : _fabSmall);
    if (small != _fabSmall) setState(() => _fabSmall = small);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tinted = _index == 1 || _index == 2;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: tinted ? groupedPageColor(context) : null,
        title: _title(context),
        actions: _actions(),
      ),
      body: NotificationListener<UserScrollNotification>(
        onNotification: _onUserScroll,
        child: FadeTransition(
          opacity: _tabFade,
          child: SlideTransition(
            position: _tabSlide,
            child: IndexedStack(
              index: _index,
              children: _tabs,
            ),
          ),
        ),
      ),
      floatingActionButton: _addButton(),
      bottomNavigationBar: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: <Widget>[
          // v1.27: white bar with a thin line on top instead of a tint.
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
            child: NavigationBar(
            selectedIndex: _navIndex,
            onDestinationSelected: _onNav,
            destinations: const <NavigationDestination>[
              NavigationDestination(
                icon: Icon(Icons.dashboard_outlined),
                selectedIcon: PopIcon(Icons.dashboard),
                label: 'Dashboard',
              ),
              NavigationDestination(
                icon: Icon(Icons.list_alt_outlined),
                selectedIcon: PopIcon(Icons.list_alt),
                label: 'Entries',
              ),
              // Room for the raised Scan circle drawn on top.
              NavigationDestination(
                icon: SizedBox(width: 24, height: 24),
                label: 'Scan',
                tooltip: 'Scan a receipt',
              ),
              NavigationDestination(
                icon: Icon(Icons.event_repeat_outlined),
                selectedIcon: PopIcon(Icons.event_repeat),
                label: 'Monthly',
              ),
              NavigationDestination(
                icon: Icon(Icons.account_balance_outlined),
                selectedIcon: PopIcon(Icons.account_balance),
                label: 'Owed',
              ),
            ],
          ),
          ),
          Positioned(
            top: -18,
            child: Semantics(
              button: true,
              label: 'Scan a receipt',
              excludeSemantics: true,
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.surface, width: 5),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Material(
                  color: scheme.primary,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _openScan,
                    child: Icon(
                      Icons.document_scanner_outlined,
                      color: scheme.onPrimary,
                      size: 26,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What was picked in the Scan sheet.
enum _ScanChoice { camera, gallery, manual }

/// One choice in the Scan sheet. The [primary] one is filled green.
class _ScanOption extends StatelessWidget {
  const _ScanOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = primary ? scheme.onPrimary : scheme.onSurface;
    return Material(
      color: primary ? scheme.primary : scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: primary
            ? BorderSide.none
            : BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: <Widget>[
                Icon(icon, color: primary ? fg : scheme.primary),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(color: fg, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: primary
                              ? fg.withAlpha(220)
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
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
