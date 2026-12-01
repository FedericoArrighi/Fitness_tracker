import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../app_nav.dart';
import '../db.dart';
import '../nutrients.dart';
import '../workout_format.dart';
import 'gym_workout_screen.dart';
import 'weekly_volume_screen.dart';
import 'workout_detail_screen.dart';

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
  'September', 'October', 'November', 'December',
];

/// Blue while under the target, green around it, orange when over it.
/// For protein more is fine ([moreIsGood]).
Color _statusColor(BuildContext context, double ratio, {bool moreIsGood = false}) {
  if (ratio >= 1.1 && !moreIsGood) return Colors.deepOrange;
  if (ratio >= 0.9) return Colors.green;
  return Theme.of(context).colorScheme.primary;
}

/// The start screen: food, training, sleep, steps and weight of today.
class GlanceScreen extends StatefulWidget {
  /// Opens another part of the app: 1 Training, 2 Nutrition, 3 Me.
  final void Function(int) onOpenPart;
  const GlanceScreen({super.key, required this.onOpenPart});

  @override
  State<GlanceScreen> createState() => _GlanceScreenState();
}

class _GlanceScreenState extends State<GlanceScreen> {
  Map<String, double> _totals = {};
  Map<String, double> _targets = {};
  List<Workout> _today = [];
  Map<String, double> _daily = {}; // sleep, steps, resting heart rate of today
  double? _weight; // the latest weigh-in
  String? _weightDay;
  double? _weekAvg; // average of the last 7 days of weigh-ins
  double? _weekChange; // against the 7 days before

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final db = AppDb.instance;
    final now = DateTime.now();
    final day = dayKey(now);

    final totals = <String, double>{};
    for (final e in db.loadDay(day)) {
      for (final n in nutrients) {
        final v = e.values[n.key];
        if (v != null) totals[n.key] = (totals[n.key] ?? 0) + v * e.grams / 100;
      }
    }

    final workouts = [
      for (final w in db.loadWorkouts(day))
        if (w.day == day) w
    ]..sort((a, b) => a.startMs.compareTo(b.startMs));

    // weight: the latest weigh-in and the average of the last 7 days
    final points = db.loadWeights(dayKey(now.subtract(const Duration(days: 30))));
    points.sort((a, b) => a.day.compareTo(b.day));
    double? latest, avg, change;
    String? latestDay;
    if (points.isNotEmpty) {
      latest = points.last.kg;
      latestDay = points.last.day;
      final end = DateTime.tryParse(latestDay) ?? now;
      double? mean(int fromDaysBack, int toDaysBack) {
        final a = dayKey(end.subtract(Duration(days: fromDaysBack)));
        final b = dayKey(end.subtract(Duration(days: toDaysBack)));
        final xs = [
          for (final p in points)
            if (p.day.compareTo(a) > 0 && p.day.compareTo(b) <= 0) p.kg
        ];
        return xs.isEmpty ? null : xs.reduce((x, y) => x + y) / xs.length;
      }

      avg = mean(7, 0);
      final before = mean(14, 7);
      if (avg != null && before != null) change = avg - before;
    }

    setState(() {
      _totals = totals;
      _targets = db.loadTargets();
      _today = workouts;
      _daily = db.loadDailyMetrics(day, day)[day] ?? <String, double>{};
      _weight = latest;
      _weightDay = latestDay;
      _weekAvg = avg;
      _weekChange = change;
    });
  }

  Future<void> _startWorkout() async {
    final saved = await startGymWorkout(context);
    if (saved && mounted) _load();
  }

  String _hm(double minutes) {
    final m = minutes.round();
    return '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')} min';
  }

  Widget _macro(String label, String key, {bool moreIsGood = false}) {
    final v = _totals[key] ?? 0;
    final t = _targets[key];
    final hasTarget = t != null && t > 0;
    final color = hasTarget
        ? _statusColor(context, v / t, moreIsGood: moreIsGood)
        : Theme.of(context).colorScheme.primary;
    final cs = Theme.of(context).colorScheme;
    final pct = hasTarget ? (v / t).clamp(0.0, 1.0).toDouble() : 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text.rich(TextSpan(children: [
                TextSpan(
                    text: fmt(v),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                TextSpan(
                    text: hasTarget ? ' / ${fmt(t)} g' : ' g',
                    style: TextStyle(color: cs.onSurfaceVariant)),
              ])),
            ],
          ),
          const SizedBox(height: 5),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: pct),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) => ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: value,
                minHeight: 10,
                color: color,
                backgroundColor: cs.surfaceContainerHighest,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _foodCard() {
    final kcal = _totals['calories'] ?? 0;
    final target = _targets['calories'];
    final hasTarget = target != null && target > 0;
    final ratio = hasTarget ? kcal / target : 0.0;
    final color = hasTarget ? _statusColor(context, ratio) : Theme.of(context).colorScheme.primary;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => AppNav.open(2, 0),
        child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Food', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => AppNav.open(2, 0),
                  icon: const Icon(Icons.add),
                  label: const Text('Log food'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                SizedBox(
                  width: 150,
                  height: 150,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: ratio.clamp(0.0, 1.0).toDouble()),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, child) => CustomPaint(
                      painter: _RingPainter(
                        fraction: value,
                        color: color,
                        track: Theme.of(context).colorScheme.surfaceContainerHighest,
                      ),
                      child: child,
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(fmt(kcal),
                              style: Theme.of(context).textTheme.headlineMedium),
                          Text(hasTarget ? 'of ${fmt(target)} kcal' : 'kcal',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    children: [
                      _macro('Protein', 'protein', moreIsGood: true),
                      _macro('Carbs', 'carbs'),
                      _macro('Fat', 'fat'),
                    ],
                  ),
                ),
              ],
            ),
            if (hasTarget)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  kcal <= target
                      ? '${fmt(target - kcal)} kcal left today'
                      : '${fmt(kcal - target)} kcal over the target',
                  style: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(color: color),
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _trainingCard() {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => AppNav.open(1, 0),
        child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Training', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                TextButton.icon(
                  onPressed: _startWorkout,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Start workout'),
                ),
              ],
            ),
            if (_today.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Row(
                  children: [
                    Icon(Icons.fitness_center,
                        size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    const SizedBox(width: 8),
                    Text('No workout yet today.',
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ],
                ),
              )
            else
              for (final w in _today)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.timer_outlined),
                  title: Text(workoutTitle(w)),
                  subtitle: Text(summaryLine(w)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => WorkoutDetailScreen(workoutId: w.id)),
                    );
                    if (mounted) _load();
                  },
                ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _stat(double width, IconData icon, String label, String value, [String? sub, VoidCallback? onTap]) {
    return SizedBox(
      width: width,
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(icon,
                          size: 18, color: Theme.of(context).colorScheme.onPrimaryContainer),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(label,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13,
                              color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(value, style: Theme.of(context).textTheme.headlineSmall),
                if (sub != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(sub,
                        style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final sleep = _daily['sleep_total'];
    final steps = _daily['steps'];
    final rhr = _daily['resting_hr'];
    String? weightSub;
    if (_weekAvg != null) {
      weightSub = '7-day average ${fmt(_weekAvg!)} kg';
      final c = _weekChange;
      if (c != null && c.abs() >= 0.05) {
        weightSub += '  (${c > 0 ? '+' : '-'}${fmt(((c.abs()) * 10).round() / 10)} on the week before)';
      }
    } else if (_weightDay != null) {
      weightSub = _weightDay;
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Today')),
      body: LayoutBuilder(
        builder: (context, c) {
          // two tiles per row on a phone, four on a wide window
          final cols = c.maxWidth > 800 ? 4 : 2;
          final tileW = math.max(120.0, (c.maxWidth - 24 - 12 * (cols - 1)) / cols);
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => AppNav.open(3, 0),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_weekdays[now.weekday - 1],
                          style: Theme.of(context).textTheme.headlineMedium),
                      Text(
                        '${now.day} ${_months[now.month - 1]} ${now.year}',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
              _foodCard(),
              _trainingCard(),
              const WeeklyVolumeCard(),
              Wrap(
                spacing: 12,
                runSpacing: 0,
                children: [
                  _stat(tileW, Icons.bedtime_outlined, 'Sleep',
                      sleep == null ? '-' : _hm(sleep), 'last night',
                      () => AppNav.open(3, 4)),
                  _stat(tileW, Icons.directions_walk, 'Steps',
                      steps == null ? '-' : fmt(steps.roundToDouble()), null,
                      () => AppNav.open(3, 4)),
                  _stat(tileW, Icons.favorite_border, 'Resting heart rate',
                      rhr == null ? '-' : '${rhr.round()} bpm', null,
                      () => AppNav.open(3, 4)),
                  _stat(tileW, Icons.monitor_weight_outlined, 'Weight',
                      _weight == null ? '-' : '${fmt(_weight!)} kg', weightSub,
                      () => AppNav.open(3, 2)),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double fraction; // 1 = the whole ring; more than 1 is shown as full
  final Color color;
  final Color track;
  const _RingPainter({required this.fraction, required this.color, required this.track});

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 16.0;
    final rect = Offset.zero & size;
    final center = rect.center;
    final radius = (math.min(size.width, size.height) - stroke) / 2;
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawCircle(center, radius, trackPaint);
    final f = fraction.clamp(0.0, 1.0).toDouble();
    if (f <= 0) return;
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(Rect.fromCircle(center: center, radius: radius), -math.pi / 2,
        2 * math.pi * f, false, arcPaint);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.color != color || old.track != track;
}
