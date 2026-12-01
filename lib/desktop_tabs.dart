import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'db.dart';
import 'screens/me_home.dart';
import 'screens/nutrition_home.dart';
import 'screens/training_home.dart';

/// Goes up when the switch for the tabs (Me, Data) is changed, so that the
/// main screen switches the layout at once.
final ValueNotifier<int> desktopPrefsChanged = ValueNotifier<int>(0);

/// Browser-style tabs are used on Windows when the window is wide (for
/// example maximized) and they are not switched off.
bool useDesktopTabs(BuildContext context) {
  if (!Platform.isWindows) return false;
  if (MediaQuery.sizeOf(context).width < 1100) return false;
  return AppDb.instance.getSetting('desktop_tabs') != '0';
}

const _labels = ['Training', 'Nutrition', 'Me'];
const _icons = [Icons.fitness_center, Icons.restaurant, Icons.person];

/// One tab of the window. [section] is 0 Training, 1 Nutrition, 2 Me, or
/// null for a "New tab" page where you choose.
class _Tab {
  final ValueNotifier<int?> section;
  final ValueNotifier<int> refresh = ValueNotifier<int>(0); // goes up: reload the page
  final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
  bool built = false; // built when first opened, then kept
  int stamp = AppDb.stamp; // data version when you last left the tab
  _Tab(int? s) : section = ValueNotifier<int?>(s);

  void dispose() {
    section.dispose();
    refresh.dispose();
  }
}

/// The whole app as tabs, like a browser. Every tab has its own pages and
/// its own back stack, so you can keep for example the food log in one tab and
/// your lifts in another.
///
/// Ctrl+T new tab, Ctrl+W close tab, Ctrl+Tab / Ctrl+Shift+Tab next / previous
/// tab, Ctrl+1 to Ctrl+9 jump to a tab. Middle click closes a tab, right click
/// opens a menu.
class DesktopTabs extends StatefulWidget {
  /// Goes up when a sync brought new data: all tabs reload.
  final int version;
  const DesktopTabs({super.key, required this.version});

  @override
  State<DesktopTabs> createState() => _DesktopTabsState();
}

class _DesktopTabsState extends State<DesktopTabs> {
  final List<_Tab> _tabs = [_Tab(0), _Tab(1), _Tab(2)];
  int _index = 0;

  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];

  @override
  void initState() {
    super.initState();
    _tabs[0].built = true;
  }

  @override
  void didUpdateWidget(DesktopTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.version != widget.version) {
      // after this frame, so that no page is rebuilt while we are building
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        for (final t in _tabs) {
          t.refresh.value++;
        }
      });
    }
  }

  @override
  void dispose() {
    for (final t in _tabs) {
      t.dispose();
    }
    super.dispose();
  }

  /// Makes a tab the one on show; it reloads if data changed while you were
  /// somewhere else.
  void _activate(_Tab t) {
    if (t.built && t.stamp != AppDb.stamp) t.refresh.value++;
    t.stamp = AppDb.stamp;
    t.built = true;
  }

  void _select(int i) {
    if (i < 0 || i >= _tabs.length || i == _index) return;
    setState(() {
      _tabs[_index].stamp = AppDb.stamp; // the tab you leave is up to date as of now
      _activate(_tabs[i]);
      _index = i;
    });
  }

  void _newTab([int? section]) {
    setState(() {
      _tabs[_index].stamp = AppDb.stamp;
      final t = _Tab(section)..built = true;
      _tabs.add(t);
      _index = _tabs.length - 1;
    });
  }

  void _removeTabs(Iterable<_Tab> gone) {
    for (final t in gone) {
      _tabs.remove(t);
      // the page may still be fading out for a moment
      Future.delayed(const Duration(seconds: 1), t.dispose);
    }
    if (_tabs.isEmpty) _tabs.add(_Tab(null));
  }

  void _closeTab(int i) {
    if (i < 0 || i >= _tabs.length) return;
    setState(() {
      final current = _tabs[_index];
      _removeTabs([_tabs[i]]);
      _index = _tabs.contains(current)
          ? _tabs.indexOf(current)
          : i.clamp(0, _tabs.length - 1).toInt();
      _activate(_tabs[_index]);
    });
  }

  void _closeOthers(int i) {
    setState(() {
      final keep = _tabs[i];
      _removeTabs(_tabs.where((t) => t != keep).toList());
      _index = 0;
      _activate(_tabs[0]);
    });
  }

  Future<void> _tabMenu(int i, Offset pos) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(pos & const Size(1, 1), Offset.zero & overlay.size),
      items: const [
        PopupMenuItem(value: 'dup', child: Text('Duplicate tab')),
        PopupMenuItem(value: 'close', child: Text('Close tab')),
        PopupMenuItem(value: 'others', child: Text('Close other tabs')),
      ],
    );
    if (!mounted || choice == null || i >= _tabs.length) return;
    if (choice == 'dup') _newTab(_tabs[i].section.value);
    if (choice == 'close') _closeTab(i);
    if (choice == 'others') _closeOthers(i);
  }

  Widget _tabButton(int i) {
    final cs = Theme.of(context).colorScheme;
    final t = _tabs[i];
    final selected = i == _index;
    const round = BorderRadius.vertical(top: Radius.circular(10));
    return Listener(
      onPointerDown: (e) {
        if (e.buttons == kMiddleMouseButton) {
          _closeTab(i);
        } else if (e.buttons == kSecondaryMouseButton) {
          _tabMenu(i, e.position);
        }
      },
      child: Padding(
        padding: const EdgeInsets.only(right: 2),
        child: Material(
          color: selected ? cs.surface : Colors.transparent,
          borderRadius: round,
          child: InkWell(
            borderRadius: round,
            onTap: () => _select(i),
            child: SizedBox(
              width: 190,
              child: Padding(
                padding: const EdgeInsets.only(left: 10),
                child: ListenableBuilder(
                  listenable: t.section,
                  builder: (context, _) {
                    final s = t.section.value;
                    return Row(
                      children: [
                        Icon(s == null ? Icons.add_box_outlined : _icons[s], size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            s == null ? 'New tab' : _labels[s],
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontWeight: selected ? FontWeight.w600 : FontWeight.normal),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 15),
                          tooltip: 'Close tab (Ctrl+W)',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          onPressed: () => _closeTab(i),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _strip() {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerHighest,
      child: SizedBox(
        height: 42,
        child: Row(
          children: [
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(8, 6, 0, 0),
                children: [for (var i = 0; i < _tabs.length; i++) _tabButton(i)],
              ),
            ),
            IconButton(
              tooltip: 'New tab (Ctrl+T)',
              icon: const Icon(Icons.add),
              onPressed: () => _newTab(),
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyT, control: true): () => _newTab(),
        const SingleActivator(LogicalKeyboardKey.keyW, control: true): () => _closeTab(_index),
        const SingleActivator(LogicalKeyboardKey.tab, control: true): () =>
            _select((_index + 1) % _tabs.length),
        const SingleActivator(LogicalKeyboardKey.tab, control: true, shift: true): () =>
            _select((_index - 1 + _tabs.length) % _tabs.length),
        for (var n = 0; n < _digits.length; n++)
          SingleActivator(_digits[n], control: true): () => _select(n),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Column(
            children: [
              _strip(),
              Expanded(
                child: IndexedStack(
                  index: _index,
                  children: [
                    for (var i = 0; i < _tabs.length; i++)
                      KeyedSubtree(
                        key: ObjectKey(_tabs[i]),
                        child: ExcludeFocus(
                          excluding: i != _index,
                          child: TickerMode(
                            enabled: i == _index,
                            child: _tabs[i].built
                                ? _TabNavigator(tab: _tabs[i])
                                : const SizedBox.shrink(),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The pages of one tab: its own Navigator, so pages you open stay in that tab.
class _TabNavigator extends StatelessWidget {
  final _Tab tab;
  const _TabNavigator({required this.tab});

  @override
  Widget build(BuildContext context) {
    return Navigator(
      key: tab.navKey,
      onGenerateRoute: (settings) => MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => _TabRoot(tab: tab),
      ),
    );
  }
}

class _TabRoot extends StatelessWidget {
  final _Tab tab;
  const _TabRoot({required this.tab});

  Widget _page(int s) => switch (s) {
        0 => const TrainingHome(),
        1 => const NutritionHome(),
        _ => const MeHome(),
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([tab.section, tab.refresh]),
        builder: (context, _) {
          final s = tab.section.value;
          if (s == null) return _NewTabPage(onPick: (v) => tab.section.value = v);
          return KeyedSubtree(
            key: ValueKey('${tab.refresh.value}-$s'),
            child: _page(s),
          );
        },
      ),
    );
  }
}

class _NewTabPage extends StatelessWidget {
  final void Function(int) onPick;
  const _NewTabPage({required this.onPick});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('New tab', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 16),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              for (var i = 0; i < _labels.length; i++)
                SizedBox(
                  width: 180,
                  height: 120,
                  child: Card(
                    child: InkWell(
                      onTap: () => onPick(i),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(_icons[i], size: 36),
                          const SizedBox(height: 8),
                          Text(_labels[i]),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
