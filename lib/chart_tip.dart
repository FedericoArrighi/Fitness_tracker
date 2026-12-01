import 'package:flutter/material.dart';

/// Wraps a chart so that the position of the mouse (hover) or of a finger
/// (tap or horizontal drag) is handed to [builder], which draws the chart with
/// a tooltip there. [pos] is null while nothing is pointing at the chart.
class ChartProbe extends StatefulWidget {
  final Widget Function(BuildContext context, Offset? pos) builder;

  /// Also follow a finger that is dragged sideways (turn off inside a
  /// sideways scrolling area, where the drag has to scroll).
  final bool drag;
  const ChartProbe({super.key, required this.builder, this.drag = true});

  @override
  State<ChartProbe> createState() => _ChartProbeState();
}

class _ChartProbeState extends State<ChartProbe> {
  final ValueNotifier<Offset?> _pos = ValueNotifier<Offset?>(null);

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onHover: (e) => _pos.value = e.localPosition,
      onExit: (_) => _pos.value = null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _pos.value = d.localPosition,
        onHorizontalDragUpdate: widget.drag ? (d) => _pos.value = d.localPosition : null,
        child: RepaintBoundary(
          child: ValueListenableBuilder<Offset?>(
            valueListenable: _pos,
            builder: (context, p, _) => widget.builder(context, p),
          ),
        ),
      ),
    );
  }
}

/// Draws a small dark box with [text] (several lines are fine) next to the
/// point [x] of a chart that is [size] big, with its top at [y].
void paintChartTip(Canvas canvas, Size size, ColorScheme cs, double x, double y, String text) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(color: cs.onInverseSurface, fontSize: 12, height: 1.3),
    ),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: 260);
  final bw = tp.width + 16;
  final bh = tp.height + 12;
  var bx = x + 12;
  if (bx + bw > size.width - 4) bx = x - 12 - bw;
  if (bx < 4) bx = 4;
  var by = y;
  if (by + bh > size.height - 4) by = size.height - 4 - bh;
  if (by < 2) by = 2;
  canvas.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(bx, by, bw, bh), const Radius.circular(10)),
    Paint()..color = cs.inverseSurface,
  );
  tp.paint(canvas, Offset(bx + 8, by + 6));
}
