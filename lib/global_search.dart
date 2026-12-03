import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_nav.dart';
import 'db.dart';
import 'exercise_library.dart' show allExercises;
import 'workout_format.dart' show summaryLine;
import 'screens/exercise_progress_screen.dart' show ExerciseDetailScreen;
import 'screens/food_edit_screen.dart' show FoodEditScreen;
import 'screens/gym_workout_screen.dart' show startGymWorkout;
import 'screens/recipe_edit_screen.dart' show RecipeEditScreen;
import 'screens/records_screen.dart' show PersonalBestsScreen;
import 'screens/weekly_volume_screen.dart' show WeeklyVolumeScreen;
import 'screens/workout_detail_screen.dart' show WorkoutDetailScreen;

/// Opens the search box (Ctrl+K): foods, recipes, exercises, workouts and
/// quick actions. [context] must be below the app's Navigator (a screen's).
Future<void> showGlobalSearch(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => _SearchDialog(parent: context),
  );
}

class _Hit {
  final IconData icon;
  final String title;
  final String kind;
  final void Function(NavigatorState nav) run;
  const _Hit(this.icon, this.title, this.kind, this.run);
}

class _SearchDialog extends StatefulWidget {
  final BuildContext parent;
  const _SearchDialog({required this.parent});

  @override
  State<_SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<_SearchDialog> {
  static const double _rowH = 56;
  final _ctl = TextEditingController();
  final _scroll = ScrollController();
  List<Workout> _workouts = [];
  List<_Hit> _hits = [];
  int _sel = 0;

  @override
  void initState() {
    super.initState();
    _workouts = [...AppDb.instance.loadAllWorkouts()]
      ..sort((a, b) => b.startMs.compareTo(a.startMs));
    _search('');
  }

  @override
  void dispose() {
    _ctl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  _Hit _tab(String title, IconData icon, int part, int tab) => _Hit(icon, title, 'Go to', (nav) {
        nav.popUntil((r) => r.isFirst);
        AppNav.open(part, tab);
      });

  List<_Hit> get _actions => [
        _tab('Log food', Icons.restaurant, 2, 0),
        _Hit(Icons.fitness_center, 'Start a gym workout', 'Action',
            (nav) => startGymWorkout(widget.parent)),
        _Hit(Icons.bar_chart, 'Weekly volume', 'Go to',
            (nav) => nav.push(MaterialPageRoute(builder: (_) => const WeeklyVolumeScreen()))),
        _Hit(Icons.emoji_events_outlined, 'Personal bests and race times', 'Go to',
            (nav) => nav.push(MaterialPageRoute(builder: (_) => const PersonalBestsScreen()))),
        _tab('Training overview', Icons.directions_run, 1, 0),
        _tab('Workouts', Icons.list_alt, 1, 1),
        _tab('Lifts', Icons.show_chart, 1, 2),
        _tab('Fitness', Icons.favorite_border, 1, 3),
        _tab('Foods', Icons.restaurant_menu, 2, 1),
        _tab('Recipes', Icons.menu_book_outlined, 2, 2),
        _tab('Intake', Icons.pie_chart_outline, 2, 3),
        _tab('Targets', Icons.flag_outlined, 2, 4),
        _tab('Calendar', Icons.calendar_month, 3, 0),
        _tab('Weight', Icons.monitor_weight_outlined, 3, 2),
        _tab('Body measurements and photos', Icons.accessibility_new, 3, 3),
        _tab('Sleep and activity', Icons.bedtime_outlined, 3, 4),
        _tab('Backup and data', Icons.backup_outlined, 3, 5),
      ];

  void _search(String text) {
    final q = text.trim().toLowerCase();
    final hits = <_Hit>[];
    for (final a in _actions) {
      if (q.isEmpty || a.title.toLowerCase().contains(q)) hits.add(a);
    }
    if (q.length >= 2) {
      for (final f in AppDb.instance.loadFoods(q, false, 6)) {
        hits.add(_Hit(Icons.restaurant_menu, f.name, 'Food',
            (nav) => nav.push(MaterialPageRoute(builder: (_) => FoodEditScreen(food: f)))));
      }
      for (final r in AppDb.instance.loadRecipes(q).take(5)) {
        hits.add(_Hit(Icons.menu_book_outlined, r.name, 'Recipe',
            (nav) => nav.push(MaterialPageRoute(builder: (_) => RecipeEditScreen(recipe: r)))));
      }
      var n = 0;
      for (final e in allExercises()) {
        if (!e.name.toLowerCase().contains(q)) continue;
        hits.add(_Hit(Icons.fitness_center, e.name, 'Exercise',
            (nav) => nav.push(MaterialPageRoute(builder: (_) => ExerciseDetailScreen(name: e.name)))));
        if (++n >= 6) break;
      }
      n = 0;
      for (final w in _workouts) {
        final s = summaryLine(w);
        if (!s.toLowerCase().contains(q)) continue;
        hits.add(_Hit(Icons.timer_outlined, s, 'Workout',
            (nav) => nav.push(MaterialPageRoute(builder: (_) => WorkoutDetailScreen(workoutId: w.id)))));
        if (++n >= 8) break;
      }
    }
    setState(() {
      _hits = hits;
      _sel = 0;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _move(int delta) {
    if (_hits.isEmpty) return;
    setState(() => _sel = (_sel + delta + _hits.length) % _hits.length);
    if (!_scroll.hasClients) return;
    final top = _sel * _rowH;
    final view = _scroll.position.viewportDimension;
    if (top < _scroll.offset) {
      _scroll.jumpTo(top);
    } else if (top + _rowH > _scroll.offset + view) {
      _scroll.jumpTo(top + _rowH - view);
    }
  }

  void _open(int i) {
    if (i < 0 || i >= _hits.length) return;
    final nav = Navigator.of(context);
    final hit = _hits[i];
    nav.pop();
    hit.run(nav);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.only(top: 80, left: 16, right: 16, bottom: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 520),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  controller: _ctl,
                  autofocus: true,
                  onChanged: _search,
                  onSubmitted: (_) => _open(_sel),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search foods, recipes, exercises, workouts, actions...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              Flexible(
                child: _hits.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('Nothing found.'),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        shrinkWrap: true,
                        itemExtent: _rowH,
                        itemCount: _hits.length,
                        itemBuilder: (context, i) {
                          final h = _hits[i];
                          return ListTile(
                            dense: true,
                            selected: i == _sel,
                            leading: Icon(h.icon),
                            title: Text(h.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(h.kind),
                            onTap: () => _open(i),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}
