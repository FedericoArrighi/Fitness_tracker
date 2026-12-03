import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'chart_tip.dart';
import 'db.dart';
import 'fitness.dart';

/// One day of the fitness, fatigue and form curves.
class FormDay {
  final DateTime day;
  final double fitness; // long-term load (average of the last ~6 weeks)
  final double fatigue; // short-term load (average of the last ~week)
  const FormDay(this.day, this.fitness, this.fatigue);

  /// Fitness minus fatigue: above 0 you are fresher than your training level.
  double get form => fitness - fatigue;
}

/// The curves for the last [days] days, from the load of every workout
/// (see sessionLoad). Fitness and fatigue are exponential moving averages of
/// the daily load with time constants of 42 and 7 days.
List<FormDay> computeForm(int days) {
  final maxHr = maxHrSetting();
  final loads = <String, double>{};
  for (final w in AppDb.instance.loadAllWorkouts()) {
    final d = DateTime.fromMillisecondsSinceEpoch(w.startMs);
    final k = dayKey(DateTime(d.year, d.month, d.day));
    loads[k] = (loads[k] ?? 0) + sessionLoad(w, maxHr);
  }
  final now = DateTime.now();
  final end = DateTime(now.year, now.month, now.day);
  final first = DateTime(end.year, end.month, end.day - days - 120); // warm-up
  var ctl = 0.0, atl = 0.0;
  final out = <FormDay>[];
  for (var d = first; !d.isAfter(end); d = DateTime(d.year, d.month, d.day + 1)) {
    final l = loads[dayKey(d)] ?? 0;
    ctl += (l - ctl) / 42;
    atl += (l - atl) / 7;
    if (!d.isBefore(DateTime(end.year, end.month, end.day - days))) {
      out.add(FormDay(d, ctl, atl));
    }
  }
  return out;
}

/// A card with the fitness, fatigue and form chart (hover or tap for values).
class FormChartCard extends StatefulWidget {
  const FormChartCard({super.key});

  @override
  State<FormChartCard> createState() => _FormChartCardState();
}

class _FormChartCardState extends State<FormChartCard> {
  int _days = 180;
  List<FormDay> _data = [];

  @override
  void initState() {
    super.initState();
    _data = computeForm(_days);
  }

  static const _fatigueColor = Color(0xFFD9822B);

  Widget _legend(Color c, String text) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 14,
            height: 5,
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
          ),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(fontSize: 12)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final has = _data.any((d) => d.fitness > 0.5 || d.fatigue > 0.5);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Fitness, fatigue and form', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final d in const [90, 180, 365])
                  ChoiceChip(
                    label: Text(d == 365 ? '1 year' : '${d ~/ 30} months'),
                    selected: _days == d,
                    onSelected: (_) => setState(() {
                      _days = d;
                      _data = computeForm(d);
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (!has)
              const Text('Needs a few weeks of workouts.')
            else ...[
              Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  _legend(cs.primary, 'Fitness'),
                  _legend(_fatigueColor, 'Fatigue'),
                  _legend(cs.tertiary, 'Form'),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 220,
                child: ChartProbe(
                  builder: (context, pos) => CustomPaint(
                    size: Size.infinite,
                    painter: _FormPainter(_data, cs, _fatigueColor, pos),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Fitness is your training load of the last weeks, fatigue the load of the last days. '
                'Form is fitness minus fatigue: above 0 you are fresher than your recent training level, '
                'below 0 you are carrying fatigue. Hover or tap the chart for the values.',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FormPainter extends CustomPainter {
  final List<FormDay> data;
  final ColorScheme cs;
  final Color fatigueColor;
  final Offset? hover;
  _FormPainter(this.data, this.cs, this.fatigueColor, this.hover);

  void _text(Canvas canvas, String t, double x, double y, {bool right = false, bool center = false}) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(right ? x - tp.width : (center ? x - tp.width / 2 : x), y));
  }

  String _dm(DateTime d) => '${d.day}.${d.month}.';

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2) return;
    const left = 40.0, right = 8.0, top = 8.0, bottom = 22.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    var lo = 0.0, hi = 1.0;
    for (final d in data) {
      lo = math.min(lo, d.form);
      hi = math.max(hi, math.max(d.fitness, d.fatigue));
    }
    final span = hi - lo;
    double xOf(int i) => left + w * i / (data.length - 1);
    double yOf(double v) => top + h * (1 - (v - lo) / span);

    final grid = Paint()
      ..color = cs.outlineVariant.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final v = lo + span * i / 4;
      final y = yOf(v);
      canvas.drawLine(Offset(left, y), Offset(left + w, y), grid);
      _text(canvas, v.round().toString(), left - 6, y - 7, right: true);
    }
    if (lo < 0) {
      canvas.drawLine(
          Offset(left, yOf(0)),
          Offset(left + w, yOf(0)),
          Paint()
            ..color = cs.outline
            ..strokeWidth = 1.2);
    }

    void line(double Function(FormDay) v, Color color, double width) {
      final path = Path();
      for (var i = 0; i < data.length; i++) {
        final p = Offset(xOf(i), yOf(v(data[i])));
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round);
    }

    line((d) => d.form, cs.tertiary, 2);
    line((d) => d.fatigue, fatigueColor, 1.8);
    line((d) => d.fitness, cs.primary, 2.6);

    _text(canvas, _dm(data.first.day), left, top + h + 5);
    _text(canvas, _dm(data[data.length ~/ 2].day), left + w / 2, top + h + 5, center: true);
    _text(canvas, _dm(data.last.day), left + w, top + h + 5, right: true);

    final hv = hover;
    if (hv != null && hv.dx >= left - 2 && hv.dx <= left + w + 2) {
      final i = (((hv.dx - left) / w) * (data.length - 1)).round().clamp(0, data.length - 1).toInt();
      final d = data[i];
      final x = xOf(i);
      canvas.drawLine(
          Offset(x, top),
          Offset(x, top + h),
          Paint()
            ..color = cs.outline
            ..strokeWidth = 1);
      canvas.drawCircle(Offset(x, yOf(d.fitness)), 4, Paint()..color = cs.primary);
      canvas.drawCircle(Offset(x, yOf(d.fatigue)), 4, Paint()..color = fatigueColor);
      canvas.drawCircle(Offset(x, yOf(d.form)), 4, Paint()..color = cs.tertiary);
      paintChartTip(
          canvas,
          size,
          cs,
          x,
          top + 4,
          '${d.day.day}.${d.day.month}.${d.day.year}\n'
          'Fitness ${d.fitness.toStringAsFixed(1)}\n'
          'Fatigue ${d.fatigue.toStringAsFixed(1)}\n'
          'Form ${d.form >= 0 ? '+' : ''}${d.form.toStringAsFixed(1)}');
    }
  }

  @override
  bool shouldRepaint(covariant _FormPainter old) => true;
}
