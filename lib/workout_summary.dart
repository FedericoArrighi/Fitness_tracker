import 'package:flutter/material.dart';
import 'db.dart';
import 'gym_data.dart';
import 'muscles.dart';
import 'nutrients.dart';
import 'workout_card.dart';
import 'workout_types.dart';

String _kgText(double kg) => rawNum((kg * 10).round() / 10);

String _setsText(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// "4 sets, best 80 kg × 8" for one exercise (warm-up sets do not count).
String _exerciseLine(Map<String, dynamic> ex) {
  var n = 0;
  var bestKg = -1.0, bestReps = 0.0;
  for (final s in ((ex['sets'] as List?) ?? const [])) {
    final m = (s as Map).cast<String, dynamic>();
    if ((m['type'] ?? 'normal') == 'warmup') continue;
    n++;
    final kg = (m['kg'] as num?)?.toDouble() ?? 0;
    final reps = (m['reps'] as num?)?.toDouble() ?? 0;
    if (kg > bestKg || (kg == bestKg && reps > bestReps)) {
      bestKg = kg;
      bestReps = reps;
    }
  }
  if (n == 0) return '';
  var best = '';
  if (bestReps > 0) {
    best = bestKg > 0
        ? ', best ${_kgText(bestKg)} kg × ${bestReps.round()}'
        : ', best ${bestReps.round()} reps';
  } else if (bestKg > 0) {
    best = ', best ${_kgText(bestKg)} kg';
  }
  return '$n ${n == 1 ? 'set' : 'sets'}$best';
}

/// "4 sets, best 80 kg x 8" for one exercise map (used by the workout card).
String exerciseSummaryLine(Map<String, dynamic> ex) => _exerciseLine(ex);

Widget _stat(BuildContext context, String value, String label) {
  return Container(
    width: 92,
    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      children: [
        Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    ),
  );
}

/// The summary card of a gym workout: time, sets, reps, volume, every
/// exercise with its best set, new records and the muscles that were trained.
/// Shown after saving a workout and from the workout page.
Future<void> showWorkoutSummary(
  BuildContext context,
  Workout w, {
  List<String> records = const [],
  String title = 'Workout summary',
}) {
  final mt = strengthMetrics(w.exercises);
  final muscles = muscleSets([w], w.day, w.day, loadMuscleOverrides());
  final trained = <MapEntry<String, double>>[
    for (final m in muscleGroups)
      if ((muscles.sets[m] ?? 0) > 0) MapEntry(m, muscles.sets[m]!)
  ]..sort((a, b) => b.value.compareTo(a.value));
  final maxSets = trained.isEmpty ? 1.0 : trained.first.value;
  final head = w.title.isEmpty ? 'Gym workout' : w.title;

  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$head  ·  ${w.day}', style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _stat(context, fmtDur(w.minutes), 'Time'),
                  _stat(context, (mt['sets'] ?? 0.0).round().toString(), 'Sets'),
                  _stat(context, (mt['reps'] ?? 0.0).round().toString(), 'Reps'),
                  _stat(context, '${fmt(mt['volume_kg'] ?? 0.0)} kg', 'Volume'),
                ],
              ),
              if (records.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text('New records', style: TextStyle(fontWeight: FontWeight.w600)),
                for (final r in records)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.emoji_events, size: 16, color: Colors.amber),
                        const SizedBox(width: 6),
                        Expanded(child: Text(r)),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 14),
              const Text('Exercises', style: TextStyle(fontWeight: FontWeight.w600)),
              for (final ex in w.exercises)
                if (_exerciseLine(ex).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('${ex['name']}: ${_exerciseLine(ex)}'),
                  ),
              if (trained.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text('Muscles trained (hard sets)',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                for (final e in trained)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 96,
                          child: Text(muscleLabels[e.key] ?? e.key,
                              style: const TextStyle(fontSize: 12)),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: e.value / maxSets,
                              minHeight: 8,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 36,
                          child: Text(_setsText(e.value),
                              textAlign: TextAlign.right,
                              style: const TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 4),
                const Text('Main muscle = 1 per set, helping muscle = 0.5.',
                    style: TextStyle(fontSize: 11)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => showWorkoutCard(context, w, records: records),
          child: const Text('Image card'),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK')),
      ],
    ),
  );
}
