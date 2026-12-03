import 'package:flutter/material.dart';
import 'app_nav.dart';
import 'fitness.dart';

/// The recovery guide (resting heart rate, sleep and recent load) as a card
/// for the Today screen. It shows the numbers behind the verdict; tap it to
/// open the Fitness tab.
class ReadinessCard extends StatefulWidget {
  const ReadinessCard({super.key});

  @override
  State<ReadinessCard> createState() => _ReadinessCardState();
}

class _ReadinessCardState extends State<ReadinessCard> {
  late RecoveryStatus _rec;

  @override
  void initState() {
    super.initState();
    _rec = computeRecovery(DateTime.now());
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    String label;
    Color color;
    IconData icon;
    switch (_rec.level) {
      case 'good':
        label = 'Well recovered';
        color = Colors.green;
        icon = Icons.battery_full;
        break;
      case 'okay':
        label = 'Okay, train as planned';
        color = Colors.orange;
        icon = Icons.battery_4_bar;
        break;
      case 'low':
        label = 'Take it easy today';
        color = cs.error;
        icon = Icons.battery_2_bar;
        break;
      default:
        label = 'Not enough data yet';
        color = cs.outline;
        icon = Icons.battery_unknown;
    }
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => AppNav.open(1, 3),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 30),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('Readiness: $label',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(color: color)),
                  ),
                  Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
                ],
              ),
              const SizedBox(height: 8),
              if (_rec.factors.isEmpty)
                Text('Needs resting heart rate, sleep and a few weeks of workouts.',
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
              for (final f in _rec.factors)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        f.points > 0
                            ? Icons.arrow_upward
                            : (f.points < 0 ? Icons.arrow_downward : Icons.remove),
                        size: 15,
                        color: f.points > 0
                            ? Colors.green
                            : (f.points < 0 ? cs.error : cs.outline),
                      ),
                      const SizedBox(width: 6),
                      Expanded(child: Text(f.text, style: const TextStyle(fontSize: 12.5))),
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
