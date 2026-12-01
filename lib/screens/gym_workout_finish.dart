part of 'gym_workout_screen.dart';

/// What the finish dialog gives back.
class _FinishDetails {
  final bool ok;
  final int? feel, effort;
  final String feedback;
  const _FinishDetails(this.ok, this.feel, this.effort, this.feedback);
}

/// At the end of a workout: the gym, how it felt and a few words about it.
Future<_FinishDetails> _askFinishDetails(
  BuildContext context, {
  required bool editing,
  required TextEditingController place,
  required int? feel,
  required int? effort,
  required String feedback,
}) async {
  final fb = TextEditingController(text: feedback);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setS) => AlertDialog(
        title: Text(editing ? 'Save the workout' : 'Finish the workout'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: place,
                  decoration: const InputDecoration(
                    labelText: 'Gym (name, city)',
                    prefixIcon: Icon(Icons.place_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('How did you feel?'),
                Wrap(
                  spacing: 6,
                  children: [
                    for (var n = 1; n <= 5; n++)
                      ChoiceChip(
                        label: Text('$n'),
                        selected: feel == n,
                        onSelected: (v) => setS(() => feel = v ? n : null),
                      ),
                  ],
                ),
                const Text('1 = weak, 5 = strong', style: TextStyle(fontSize: 11)),
                const SizedBox(height: 14),
                const Text('How hard was it?'),
                Wrap(
                  spacing: 6,
                  children: [
                    for (var n = 1; n <= 10; n++)
                      ChoiceChip(
                        label: Text('$n'),
                        selected: effort == n,
                        onSelected: (v) => setS(() => effort = v ? n : null),
                      ),
                  ],
                ),
                const Text('1 = very easy, 10 = maximal effort',
                    style: TextStyle(fontSize: 11)),
                const SizedBox(height: 14),
                TextField(
                  controller: fb,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'Feedback on the workout',
                    hintText: 'Energy, pain, what to change next time...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Back')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(editing ? 'Save' : 'Finish')),
        ],
      ),
    ),
  );
  final text = fb.text.trim().replaceAll('\n', ' / ');
  Future.delayed(const Duration(seconds: 1), fb.dispose);
  return _FinishDetails(ok == true, feel, effort, text);
}

/// New personal records of a workout, compared with the earlier sessions in
/// [history] (by lower-case exercise name).
List<String> _newRecordsOf(
    List<Map<String, dynamic>> exs, Map<String, List<LiftSession>> history) {
  final out = <String>[];
  for (final ex in exs) {
    final name = ex['name'] as String;
    final hist = history[name.toLowerCase()] ?? [];
    if (hist.isEmpty) continue;
    var best1 = 0.0, bestKg = 0.0;
    for (final s in hist) {
      final e = s.best1rm;
      if (e != null && e > best1) best1 = e;
      if (s.maxKg > bestKg) bestKg = s.maxKg;
    }
    var new1 = 0.0, newKg = 0.0;
    var newSet = '';
    for (final s in (ex['sets'] as List)) {
      final m = (s as Map).cast<String, dynamic>();
      if (m['type'] == 'warmup') continue;
      final kg = (m['kg'] as num?)?.toDouble() ?? 0;
      final reps = (m['reps'] as num?)?.toDouble() ?? 0;
      if (reps <= 0) continue;
      final e = e1rm(kg, reps);
      if (e != null && e > new1) {
        new1 = e;
        newSet = '${rawNum(kg)} x ${reps.round()}';
      }
      if (kg > newKg) newKg = kg;
    }
    if (best1 > 0 && new1 > best1) {
      out.add('$name: new best estimated 1RM, ${fmt(new1)} kg ($newSet)');
    } else if (bestKg > 0 && newKg > bestKg) {
      out.add('$name: new heaviest weight, ${fmt(newKg)} kg');
    }
  }
  return out;
}

/// After a workout that was started from a routine: use today's weights
/// and reps the next time.
Future<void> _routineUpdateOffer(
    BuildContext context, String? id, List<Map<String, dynamic>> done) async {
  if (id == null) return;
  final found = AppDb.instance.loadItems('gym_template').where((i) => i.id == id).toList();
  if (found.isEmpty) return;
  final r = found.first;
  final doneByName = {
    for (final e in routineExercises(done)) (e['name'] as String).toLowerCase(): e
  };
  final old = routineExercisesOf(r);
  final next = [
    for (final e in old) doneByName[(e['name'] ?? '').toString().toLowerCase()] ?? e
  ];
  if (jsonEncode(next) == jsonEncode(old)) return; // nothing changed
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Update the routine?'),
      content: Text('Use the weights and reps of this workout in "${r.data['name']}" '
          'the next time you start it.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep as is')),
        TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Update')),
      ],
    ),
  );
  if (yes != true) return;
  AppDb.instance.saveItem('gym_template', id, {...r.data, 'exercises': next});
}
