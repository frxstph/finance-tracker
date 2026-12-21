import 'package:flutter/material.dart';

/// Tapping the tab you're already on: each tab's list listens and scrolls
/// back to the top.
class TabReselect extends ChangeNotifier {
  int _tab = -1;

  /// The tab that was tapped again (0 Dashboard, 1 Entries, 2 Monthly,
  /// 3 Owed).
  int get tab => _tab;

  void reselect(int tab) {
    _tab = tab;
    notifyListeners();
  }
}

/// One for the whole app; the tab bar calls [TabReselect.reselect].
final TabReselect tabReselect = TabReselect();

/// Gives [builder] a ScrollController that scrolls to the top when tab
/// [tab] is tapped again.
class TabScroll extends StatefulWidget {
  const TabScroll({super.key, required this.tab, required this.builder});

  final int tab;
  final Widget Function(ScrollController controller) builder;

  @override
  State<TabScroll> createState() => _TabScrollState();
}

class _TabScrollState extends State<TabScroll> {
  final ScrollController _controller = ScrollController();

  void _onReselect() {
    if (tabReselect.tab != widget.tab || !_controller.hasClients) return;
    if (_controller.offset <= 0) return;
    final reduce = MediaQuery.of(context).disableAnimations;
    if (reduce) {
      _controller.jumpTo(0);
    } else {
      _controller.animateTo(
        0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    tabReselect.addListener(_onReselect);
  }

  @override
  void dispose() {
    tabReselect.removeListener(_onReselect);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller);
}
