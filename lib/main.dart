import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_nav.dart';
import 'app_theme.dart';
import 'db.dart';
import 'backup_service.dart';
import 'desktop_integration.dart';
import 'global_search.dart';
import 'screens/glance_screen.dart';
import 'screens/me_home.dart';
import 'screens/nutrition_home.dart';
import 'screens/training_home.dart';
import 'health_import.dart';
import 'hevy_api.dart';
import 'sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Windows, finished program: a second start only shows the window of the first
  if (!await DesktopIntegration.claimSingleInstance()) exit(0);
  await AppDb.init();
  AppTheme.load();
  await DesktopIntegration.init(); // Windows: tray icon, close button hides the window
  runApp(const MacroApp());
}

class MacroApp extends StatelessWidget {
  const MacroApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppTheme.changes,
      builder: (context, _) => MaterialApp(
        title: 'Macro Tracker',
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: AppTheme.mode.value,
        navigatorKey: AppNav.navigatorKey,
        builder: (context, child) => _AppFrame(child: child ?? const SizedBox.shrink()),
        home: const HomeShell(),
      ),
    );
  }
}

/// On a very wide window the app keeps a comfortable column in the middle
/// instead of stretching every line across the whole screen. The widgets
/// around the app stay the same, so nothing is lost when the window is resized.
class _WideLimit extends StatelessWidget {
  final Widget child;
  const _WideLimit({required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) => ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: c.maxWidth > 1240 ? 1200 : double.infinity),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The frame around every screen of the app. On a wide window it adds the
/// menu at the left edge of the window (so it stays visible on every screen)
/// and keeps the screens in a comfortable column in the space that is left.
class _AppFrame extends StatelessWidget {
  final Widget child;
  const _AppFrame({required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < AppNav.sideMenuWidth) return _WideLimit(child: child);
        return Row(
          children: [
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: ValueListenableBuilder<int>(
                valueListenable: AppNav.index,
                builder: (context, i, _) => NavigationRail(
                  leading: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    // no tooltip here: this menu sits above the app's Navigator, so
                    // there is no Overlay for a tooltip to float in
                    child: IconButton(
                      icon: const Icon(Icons.search),
                      onPressed: () => AppNav.search?.call(),
                    ),
                  ),
                  selectedIndex: i,
                  onDestinationSelected: (n) {
                    // close what is open on top of the home screen, then switch
                    AppNav.navigatorKey.currentState?.popUntil((r) => r.isFirst);
                    AppNav.select?.call(n);
                  },
                  labelType: NavigationRailLabelType.all,
                  destinations: const [
                    NavigationRailDestination(icon: Icon(Icons.today), label: Text('Today')),
                    NavigationRailDestination(
                        icon: Icon(Icons.fitness_center), label: Text('Training')),
                    NavigationRailDestination(
                        icon: Icon(Icons.restaurant), label: Text('Nutrition')),
                    NavigationRailDestination(icon: Icon(Icons.person), label: Text('Me')),
                  ],
                ),
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(child: _WideLimit(child: child)),
          ],
        );
      },
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;
  int _version = 0; // goes up when a sync brought new data: all tabs are rebuilt
  Timer? _timer;
  bool _autoRunning = false;
  DateTime _lastAuto = DateTime.fromMillisecondsSinceEpoch(0);

  // A tab is built when it is first opened and then kept, so that switching
  // is instant. A tab that was left in the background is rebuilt (and reloads
  // its data) when you come back to it after data changed elsewhere.
  final Set<int> _built = {0};
  final List<int> _keys = [0, 0, 0, 0];
  final List<int> _stamps = [AppDb.stamp, AppDb.stamp, AppDb.stamp, AppDb.stamp];

  bool _searchOpen = false;

  /// Ctrl+K (or Cmd+K) opens the search from anywhere in the app.
  bool _onKey(KeyEvent e) {
    if (e is KeyDownEvent &&
        e.logicalKey == LogicalKeyboardKey.keyK &&
        (HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed)) {
      _openSearch();
      return true;
    }
    return false;
  }

  Future<void> _openSearch() async {
    if (_searchOpen || !mounted) return;
    _searchOpen = true;
    await showGlobalSearch(context);
    _searchOpen = false;
  }

  /// Keeps the tabs (and what is open in them) alive when the window is
  /// resized between the bottom bar and the side menu.
  final GlobalKey _stackKey = GlobalKey();


  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppNav.select = _select;
    AppNav.search = _openSearch;
    HardwareKeyboard.instance.addHandler(_onKey);
    SyncService.dataChanged.addListener(_onSyncedData);
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => _autoSync(reload: false));
    _autoSync(); // once at start
    // one automatic backup a day, a few seconds after start so it does not slow the start
    Future.delayed(const Duration(seconds: 8), BackupService.autoBackup);
  }

  @override
  void dispose() {
    _timer?.cancel();
    AppNav.select = null;
    AppNav.search = null;
    HardwareKeyboard.instance.removeHandler(_onKey);
    SyncService.dataChanged.removeListener(_onSyncedData);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// [reload]: also rebuild the tab you are looking at if something new came in.
  Future<void> _autoSync({bool reload = true}) async {
    if (_autoRunning) return;
    _autoRunning = true;
    try {
      // Health Connect first, so new weights are included in the sync.
      final imported = await HealthImport.autoImport();
      final hevy = await HevySync.auto();
      if (imported > 0 || hevy > 0) {
        AppDb.stamp++; // the other tabs reload when you open them
        if (reload) _onSyncedData();
      }
      if (SyncService.configured) await SyncService.run();
    } finally {
      _autoRunning = false;
      _lastAuto = DateTime.now();
    }
  }

  void _onSyncedData() {
    if (mounted) setState(() => _version++);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        DateTime.now().difference(_lastAuto) > const Duration(minutes: 3)) {
      _autoSync();
    }
  }

  void _select(int i) {
    if (i == _index) return;
    setState(() {
      _stamps[_index] = AppDb.stamp; // the tab you leave is up to date as of now
      if (_built.contains(i) && _stamps[i] != AppDb.stamp) {
        _keys[i]++;
      }
      _stamps[i] = AppDb.stamp;
      _built.add(i);
      _index = i;
    });
    AppNav.index.value = i;
  }

  /// The parts of the app: a bar at the bottom, or a menu at the left on a wide window.
  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      GlanceScreen(onOpenPart: _select),
      const TrainingHome(),
      const NutritionHome(),
      const MeHome(),
    ];
    final stack = IndexedStack(
      key: _stackKey,
      index: _index,
      children: [
        for (var i = 0; i < pages.length; i++)
          ExcludeFocus(
            excluding: i != _index,
            child: TickerMode(
              enabled: i == _index,
              child: _built.contains(i)
                  ? KeyedSubtree(
                      key: ValueKey('tab$i-${_keys[i]}-$_version'),
                      child: pages[i],
                    )
                  : const SizedBox.shrink(),
            ),
          ),
      ],
    );
    // On a wide window the menu is at the left edge (see _AppFrame), not at the bottom.
    if (MediaQuery.of(context).size.width >= AppNav.sideMenuWidth) {
      return Scaffold(body: stack);
    }
    return Scaffold(
      body: stack,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _select,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.today), label: 'Today'),
          NavigationDestination(icon: Icon(Icons.fitness_center), label: 'Training'),
          NavigationDestination(icon: Icon(Icons.restaurant), label: 'Nutrition'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Me'),
        ],
      ),
    );
  }
}
