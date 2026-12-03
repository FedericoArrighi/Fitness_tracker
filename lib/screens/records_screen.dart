import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../analysis.dart';
import '../db.dart';
import '../nutrients.dart';
import '../widgets.dart' show EmptyState;
import '../workout_types.dart';
import 'exercise_progress_screen.dart' show ExerciseDetailScreen;
import 'workout_detail_screen.dart';

/// A card for the Training overview that opens the personal bests.
class PersonalBestsTile extends StatelessWidget {
  const PersonalBestsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.emoji_events_outlined),
        title: const Text('Personal bests and race times'),
        subtitle: const Text('Running records, predicted race times and lift records'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const PersonalBestsScreen()),
        ),
      ),
    );
  }
}

class _Effort {
  final double secs;
  final Workout w;
  const _Effort(this.secs, this.w);
}

/// The distances of the running records.
final List<MapEntry<String, double>> _targets = [
  MapEntry('1 km', 1000.0),
  MapEntry('1 mile', 1609.344),
  MapEntry('3 km', 3000.0),
  MapEntry('5 km', 5000.0),
  MapEntry('10 km', 10000.0),
  MapEntry('Half marathon', 21097.5),
  MapEntry('Marathon', 42195.0),
];

class PersonalBestsScreen extends StatefulWidget {
  const PersonalBestsScreen({super.key});

  @override
  State<PersonalBestsScreen> createState() => _PersonalBestsScreenState();
}

class _PersonalBestsScreenState extends State<PersonalBestsScreen> {
  Map<String, _Effort> _best = {};
  Map<String, _Effort> _predicted = {};
  Map<String, double> _predictedKm = {};
  List<MapEntry<String, LiftSession>> _lifts = [];
  bool _hasRuns = false;

  @override
  void initState() {
    super.initState();
    _compute();
  }

  double _secsOf(Workout w) => (w.metrics['moving_s'] ?? w.minutes * 60).toDouble();

  void _compute() {
    final all = [
      for (final w in AppDb.instance.loadAllWorkouts())
        if (!w.deleted) w
    ];
    final runs = [
      for (final w in all)
        if (categoryOf(w.type) == Cat.run && (w.distanceM ?? 0) > 0) w
    ];
    _hasRuns = runs.isNotEmpty;

    // best efforts: whole runs close to a distance, and stretches of laps
    final best = <String, _Effort>{};
    void offer(String key, double secs, Workout w) {
      final cur = best[key];
      if (secs > 0 && (cur == null || secs < cur.secs)) best[key] = _Effort(secs, w);
    }

    for (final w in runs) {
      final dist = w.distanceM ?? 0;
      final secs = _secsOf(w);
      for (final t in _targets) {
        if (dist >= t.value * 0.98 && dist <= t.value * 1.05 && secs > 0) {
          offer(t.key, secs * t.value / dist, w);
        }
      }
      final laps = <List<double>>[];
      for (final l in w.splits) {
        final d = (l['d'] as num?)?.toDouble();
        final s = (l['s'] as num?)?.toDouble();
        if (d != null && s != null && d > 0 && s > 0) laps.add([d, s]);
      }
      if (laps.length >= 2) {
        for (var i = 0; i < laps.length; i++) {
          var d = 0.0, s = 0.0;
          for (var j = i; j < laps.length; j++) {
            d += laps[j][0];
            s += laps[j][1];
            for (final t in _targets) {
              if (d >= t.value * 0.98 && d <= t.value * 1.03) offer(t.key, s * t.value / d, w);
            }
            if (d > 43000) break;
          }
        }
      }
    }
    _best = best;

    // race predictions from the best run of the last 120 days (Riegel)
    final cutoff = DateTime.now().millisecondsSinceEpoch - 120 * 86400000;
    final pred = <String, _Effort>{};
    final predKm = <String, double>{};
    for (final w in runs) {
      final d = w.distanceM ?? 0;
      final s = _secsOf(w);
      if (d < 3000 || d > 30000 || s <= 0 || w.startMs < cutoff) continue;
      for (final t in _targets) {
        if (t.value < 5000) continue;
        final ratio = t.value / d;
        if (ratio < 0.5 || ratio > 4.5) continue;
        final p = s * math.pow(ratio, 1.06).toDouble();
        final cur = pred[t.key];
        if (cur == null || p < cur.secs) {
          pred[t.key] = _Effort(p, w);
          predKm[t.key] = d / 1000;
        }
      }
    }
    _predicted = pred;
    _predictedKm = predKm;

    // lift records: the best estimated one-repetition maximum of each exercise
    final lifts = <MapEntry<String, LiftSession>>[];
    allLiftSessions(all).forEach((name, sessions) {
      LiftSession? top;
      for (final s in sessions) {
        final b = s.best1rm;
        if (b == null) continue;
        if (top == null || b > (top.best1rm ?? 0)) top = s;
      }
      if (top != null) lifts.add(MapEntry(name, top));
    });
    lifts.sort((a, b) => b.value.w.startMs.compareTo(a.value.w.startMs));
    _lifts = lifts.take(20).toList();
  }

  void _open(Workout w) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => WorkoutDetailScreen(workoutId: w.id)),
      );

  String _pace(double secs, double meters) => '${fmtPace(secs / (meters / 1000))} /km';

  Widget _card(String title, List<Widget> children, {String? note}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(title, style: Theme.of(context).textTheme.titleMedium),
            ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                child: Text(note,
                    style: TextStyle(
                        fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ),
            const SizedBox(height: 4),
            ...children,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final haveAny = _best.isNotEmpty || _lifts.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Personal bests')),
      body: !haveAny
          ? const EmptyState(
              icon: Icons.emoji_events_outlined,
              title: 'No records yet',
              hint: 'They appear once you have runs with a distance or gym workouts.')
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (_best.isNotEmpty)
                  _card(
                    'Running records',
                    [
                      for (final t in _targets)
                        if (_best[t.key] != null)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.directions_run),
                            title: Text('${t.key}:  ${hms(_best[t.key]!.secs)}',
                                style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text('${_pace(_best[t.key]!.secs, t.value)}   |   '
                                '${_best[t.key]!.w.day}'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _open(_best[t.key]!.w),
                          ),
                    ],
                    note: 'Found in your whole runs and in stretches of laps, so a fast 5 km inside '
                        'a longer run counts too.',
                  )
                else if (_hasRuns)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('None of your runs reaches 1 km with laps or a matching distance yet.'),
                    ),
                  ),
                if (_predicted.isNotEmpty)
                  _card(
                    'Predicted race times',
                    [
                      for (final t in _targets)
                        if (_predicted[t.key] != null)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.flag_outlined),
                            title: Text('${t.key}:  ${hms(_predicted[t.key]!.secs)}',
                                style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text('${_pace(_predicted[t.key]!.secs, t.value)}   |   from the '
                                '${_predictedKm[t.key]!.toStringAsFixed(1)} km run on '
                                '${_predicted[t.key]!.w.day}'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _open(_predicted[t.key]!.w),
                          ),
                    ],
                    note: 'An estimate with the Riegel formula from your best run of the last 120 days '
                        '(3 to 30 km). A relaxed training run gives a cautious time; a hard effort '
                        'gives a realistic one.',
                  ),
                if (_lifts.isNotEmpty)
                  _card(
                    'Lift records (estimated 1RM)',
                    [
                      for (final e in _lifts)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.fitness_center),
                          title: Text(
                              '${e.value.name}:  ${(e.value.best1rm ?? 0).round()} kg',
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(() {
                            final s = e.value.bestSet;
                            final set = s == null
                                ? ''
                                : '${rawNum((s.kg * 10).round() / 10)} kg x ${s.reps.round()}   |   ';
                            return '$set${e.value.w.day}';
                          }()),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => ExerciseDetailScreen(name: e.value.name)),
                          ),
                        ),
                    ],
                    note: 'The most recent records first. Tap a lift for its full history.',
                  ),
              ],
            ),
    );
  }
}
