part of 'gym_workout_screen.dart';

/// Asks how to start (resume, empty, repeat a previous workout) and opens
/// the logger. Returns true if a workout was saved.
Future<bool> startGymWorkout(BuildContext context) async {
  final db = AppDb.instance;
  final draft = db.getSetting('gym_draft') ?? '';
  final recent = <Workout>[];
  final seen = <String>{};
  for (final w in db.loadAllWorkouts()) {
    if (categoryOf(w.type) != Cat.strength || w.title.isEmpty) continue;
    if (seen.add(w.title.toLowerCase())) recent.add(w);
    if (recent.length >= 8) break;
  }
  final routines = db.loadItems('gym_template');
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Start a gym workout'),
      children: [
        if (draft.isNotEmpty)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'resume'),
            child: const Text('Resume the workout in progress'),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, 'empty'),
          child: const Text('Empty workout'),
        ),
        for (final r in routines)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'routine:${r.id}'),
            child: Text('Routine: ${routineLabel(r)}'),
          ),
        for (final w in recent)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'tpl:${w.id}'),
            child: Text('Repeat: ${w.title}  (${w.day})'),
          ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return false;
  Workout? tpl;
  String? routineId;
  if (choice.startsWith('tpl:')) tpl = db.loadWorkout(choice.substring(4));
  if (choice.startsWith('routine:')) {
    final id = choice.substring(8);
    final found = routines.where((x) => x.id == id).toList();
    if (found.isNotEmpty) {
      tpl = routineToWorkout(found.first);
      routineId = id;
    }
  }
  final saved = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
        builder: (_) => GymWorkoutScreen(
            template: tpl, resume: choice == 'resume', routineId: routineId)),
  );
  return saved == true;
}

/// Starts a new workout with the exercises, sets, weights and repetitions of
/// an earlier one (effort values are left out). Returns true if a workout was
/// saved.
Future<bool> repeatGymWorkout(BuildContext context, Workout w) async {
  final exs = routineExercises(w.exercises);
  if (exs.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This workout has no sets to repeat.')));
    return false;
  }
  if ((AppDb.instance.getSetting('gym_draft') ?? '').isNotEmpty) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Repeat this workout?'),
        content: const Text(
            'A workout is in progress. Repeating replaces it. '
            '(To keep it, go back and resume it first.)'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Replace')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return false;
  }
  final template = Workout(
    id: w.id,
    day: '',
    startMs: 0,
    endMs: 0,
    type: 'STRENGTH_TRAINING',
    source: 'routine',
    title: w.title,
    exercises: exs,
  );
  final saved = await Navigator.push<bool>(
    context,
    MaterialPageRoute(builder: (_) => GymWorkoutScreen(template: template)),
  );
  return saved == true;
}

