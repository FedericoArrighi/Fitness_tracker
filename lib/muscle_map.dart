import 'package:flutter/material.dart';
import 'muscles.dart';

/// A front and a back view of a body with every muscle group coloured by how
/// many hard sets it gets (darker = more). Hover or tap a muscle to see its
/// number; [onTap] is called with the muscle group when it is tapped.
class MuscleBodyMap extends StatefulWidget {
  /// Hard sets per week for each muscle group (see muscles.dart).
  final Map<String, double> sets;

  /// The number of sets that gets the darkest colour.
  final double full;
  final void Function(String muscle)? onTap;
  const MuscleBodyMap({super.key, required this.sets, this.full = 20, this.onTap});

  @override
  State<MuscleBodyMap> createState() => _MuscleBodyMapState();
}

// Every figure is drawn in a space 100 wide and 210 high. The back view sits
// 120 units to the right of the front view.
const double _figW = 100, _figH = 210, _gap = 20;

Path _rr(double l, double t, double r, double b, [double radius = 5]) =>
    Path()..addRRect(RRect.fromLTRBR(l, t, r, b, Radius.circular(radius)));

Path _oval(double cx, double cy, double rx, double ry) =>
    Path()..addOval(Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2));

Path _join(List<Path> ps) {
  final out = Path();
  for (final p in ps) {
    out.addPath(p, Offset.zero);
  }
  return out;
}

Map<String, Path> _buildPaths(bool front) {
  final back = Path()
    ..moveTo(38, 31)
    ..lineTo(62, 31)
    ..lineTo(69, 52)
    ..lineTo(61, 86)
    ..lineTo(39, 86)
    ..lineTo(31, 52)
    ..close();
  return {
    'shoulders': _join([_oval(29, 43, 9, 9), _oval(71, 43, 9, 9)]),
    'chest': front ? _join([_rr(33, 37, 49, 57, 7), _rr(51, 37, 67, 57, 7)]) : Path(),
    'back': front ? Path() : back,
    'biceps': front ? _join([_rr(18, 52, 28, 78, 5), _rr(72, 52, 82, 78, 5)]) : Path(),
    'triceps': front ? Path() : _join([_rr(18, 52, 28, 78, 5), _rr(72, 52, 82, 78, 5)]),
    'forearms': _join([_rr(14, 80, 25, 112, 5), _rr(75, 80, 86, 112, 5)]),
    'core': front ? _rr(38, 59, 62, 96, 6) : Path(),
    'glutes': front ? Path() : _join([_rr(35, 90, 49, 110, 7), _rr(51, 90, 65, 110, 7)]),
    'quads': front ? _join([_rr(34, 100, 49, 150, 7), _rr(51, 100, 66, 150, 7)]) : Path(),
    'hamstrings': front ? Path() : _join([_rr(34, 112, 49, 152, 7), _rr(51, 112, 66, 152, 7)]),
    'calves': _join([_rr(35, 154, 46, 194, 6), _rr(54, 154, 65, 194, 6)]),
  };
}

Path _neutral() => _join([
      _oval(50, 15, 11, 12), // head
      _rr(45, 26, 55, 34, 3), // neck
      _oval(19, 115, 5, 6), // hands
      _oval(81, 115, 5, 6),
      _rr(33, 196, 47, 206, 4), // feet
      _rr(53, 196, 67, 206, 4),
    ]);

final Map<String, Path> _frontPaths = _buildPaths(true);
final Map<String, Path> _backPaths = _buildPaths(false);
final Path _neutralPath = _neutral();

class _MuscleBodyMapState extends State<MuscleBodyMap> {
  String? _hover;

  /// The muscle group at a point of the drawing (unit space), or null.
  String? _hit(Offset u) {
    final front = u.dx < _figW + _gap / 2;
    final p = Offset(front ? u.dx : u.dx - (_figW + _gap), u.dy);
    final paths = front ? _frontPaths : _backPaths;
    for (final e in paths.entries) {
      if (e.value.contains(p)) return e.key;
    }
    return null;
  }

  void _point(Offset local, double scale) {
    final m = _hit(Offset(local.dx / scale, local.dy / scale));
    if (m != _hover) setState(() => _hover = m);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hv = _hover;
    return Column(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: AspectRatio(
              aspectRatio: (2 * _figW + _gap) / (_figH + 14),
              child: LayoutBuilder(
                builder: (context, box) {
                  final scale = box.maxWidth / (2 * _figW + _gap);
                  return MouseRegion(
                    onHover: (e) => _point(e.localPosition, scale),
                    onExit: (_) => setState(() => _hover = null),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) {
                        _point(d.localPosition, scale);
                        final m = _hover;
                        if (m != null) widget.onTap?.call(m);
                      },
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _BodyPainter(widget.sets, widget.full, cs, hv, scale),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          hv == null
              ? 'Hover or tap a muscle'
              : '${muscleLabels[hv] ?? hv}: ${_n(widget.sets[hv] ?? 0)} hard sets a week',
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        ),
      ],
    );
  }

  String _n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

class _BodyPainter extends CustomPainter {
  final Map<String, double> sets;
  final double full;
  final ColorScheme cs;
  final String? hover;
  final double scale;
  _BodyPainter(this.sets, this.full, this.cs, this.hover, this.scale);

  Color _tint(double v) {
    if (v <= 0) return cs.surfaceContainerHighest;
    final t = (v / full).clamp(0.0, 1.0).toDouble();
    return Color.lerp(cs.primaryContainer, cs.primary, t) ?? cs.primary;
  }

  void _figure(Canvas canvas, Map<String, Path> paths, double dx, String title) {
    canvas.save();
    canvas.translate(dx, 0);
    canvas.drawPath(_neutralPath, Paint()..color = cs.surfaceContainerHigh);
    final line = Paint()
      ..color = cs.outline.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    for (final e in paths.entries) {
      canvas.drawPath(e.value, Paint()..color = _tint(sets[e.key] ?? 0));
      canvas.drawPath(e.value, line);
      if (e.key == hover) {
        canvas.drawPath(
            e.value,
            Paint()
              ..color = cs.onSurface
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2);
      }
    }
    final tp = TextPainter(
      text: TextSpan(text: title, style: TextStyle(fontSize: 9, color: cs.onSurfaceVariant)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(_figW / 2 - tp.width / 2, _figH + 2));
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(scale);
    _figure(canvas, _frontPaths, 0, 'Front');
    _figure(canvas, _backPaths, _figW + _gap, 'Back');
  }

  @override
  bool shouldRepaint(covariant _BodyPainter old) => true;
}
