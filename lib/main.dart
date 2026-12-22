import 'package:flutter/material.dart';

import 'data/app_prefs.dart';
import 'data/books.dart';
import 'data/lock_store.dart';
import 'state/app_state.dart';
import 'state/books_controller.dart';
import 'state/lock_controller.dart';
import 'ui/home_shell.dart';
import 'ui/lock_screen.dart';
import 'ui/privacy.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    // Load the lock first so nothing shows before the PIN screen.
    final lock = LockController(await LockStore.open());
    await lock.load();
    final prefs = await AppPrefs.open();
    amountsHidden.value = prefs.startHidden;
    final books = BooksController(
      await BookStore.open(),
      lock: lock,
      prefs: prefs,
    );
    // Opens the last books used (its widget and reminders follow it).
    final started = books.start();
    runApp(BooksApp(books: books));
    await started;
  } catch (e) {
    runApp(StartupErrorApp(message: e.toString()));
  }
}

/// Rebuilds the whole app, from the Dashboard, when you switch books.
class BooksApp extends StatelessWidget {
  const BooksApp({super.key, required this.books});

  final BooksController books;

  @override
  Widget build(BuildContext context) {
    return BooksScope(
      controller: books,
      child: ListenableBuilder(
        listenable: books,
        builder: (context, _) {
          if (books.generation == 0) {
            return MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildTheme(Brightness.light),
              darkTheme: buildTheme(Brightness.dark),
              home: const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              ),
            );
          }
          return FinanceApp(
            key: ValueKey<int>(books.generation),
            state: books.state,
            lock: books.lock,
            prefs: books.prefs,
          );
        },
      ),
    );
  }
}

class FinanceApp extends StatelessWidget {
  const FinanceApp({
    super.key,
    required this.state,
    required this.lock,
    required this.prefs,
  });

  final AppState state;
  final LockController lock;
  final AppPrefs prefs;

  @override
  Widget build(BuildContext context) {
    return PrefsScope(
      prefs: prefs,
      child: LockScope(
      controller: lock,
      child: AppScope(
        state: state,
        // Rebuilt when Settings › Theme changes.
        child: ListenableBuilder(
          listenable: prefs,
          builder: (context, _) => MaterialApp(
          title: 'Finance Tracker',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: prefs.theme,
          home: const HomeShell(),
          // The lock screen sits on top of every page while locked.
          builder: (context, child) => ListenableBuilder(
            listenable: lock,
            builder: (context, _) {
              final locked = lock.locked;
              return Stack(
                children: <Widget>[
                  ExcludeSemantics(
                    excluding: locked,
                    child: child ?? const SizedBox.shrink(),
                  ),
                  if (locked)
                    Positioned.fill(
                      // Its own navigator so the lock screen can show
                      // dialogs and tooltips. HeroControllerScope.none keeps
                      // it from taking the app's hero controller: a hero
                      // controller can serve only one navigator, and when
                      // the lock screen closed it left the main navigator
                      // without one, so pages (Settings…) stopped opening.
                      child: HeroControllerScope.none(
                        child: Navigator(
                          onGenerateRoute: (_) => MaterialPageRoute<void>(
                            builder: (_) => const LockScreen(),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        ),
      ),
      ),
    );
  }
}

class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('The app could not start.\n\n$message'),
          ),
        ),
      ),
    );
  }
}
