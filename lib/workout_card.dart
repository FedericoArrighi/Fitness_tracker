import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:path/path.dart' as p;
import 'analysis.dart' show beatsPerKm, efficiency;
import 'backup_service.dart';
import 'db.dart';
import 'gym_data.dart';
import 'nutrients.dart';
import 'workout_summary.dart' show exerciseSummaryLine;
import 'workout_types.dart';

/// Shows a picture card of a workout that can be saved as an image file.
Future<void> showWorkoutCard(BuildContext context, Workout w,
    {List<String> records = const []}) {
  return showDialog<void>(
    context: context,
    builder: (context) => _CardDialog(w: w, records: records),
  );
}

class _CardDialog extends StatefulWidget {
  final Workout w;
  final List<String> records;
  const _CardDialog({required this.w, required this.records});

  @override
  State<_CardDialog> createState() => _CardDialogState();
}

class _CardDialogState extends State<_CardDialog> {
  final GlobalKey _key = GlobalKey();
  String _status = '';
  String _folder = '';
  bool _busy = false;

  bool get _desktop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _status = 'Saving...';
    });
    try {
      final boundary = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw 'the picture could not be made';
      final dir = await BackupService.folder();
      final out = Directory(p.join(dir.path, 'cards'));
      if (!out.existsSync()) out.createSync(recursive: true);
      final t = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final path = p.join(out.path,
          'workout_${widget.w.day}_${two(t.hour)}${two(t.minute)}${two(t.second)}.png');
      await File(path).writeAsBytes(data.buffer.asUint8List());
      if (!mounted) return;
      setState(() {
        _busy = false;
        _folder = out.path;
        _status = 'Saved: $path';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Could not save the image: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Workout card'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RepaintBoundary(
                key: _key,
                child: _WorkoutCard(w: widget.w, records: widget.records),
              ),
              if (_status.isNotEmpty) ...[
                const SizedBox(height: 10),
                SelectableText(_status, style: const TextStyle(fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (_desktop && _folder.isNotEmpty)
          TextButton(
            onPressed: () => BackupService.openFolder(_folder),
            child: const Text('Open folder'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Save image'),
        ),
      ],
    );
  }
}

class _WorkoutCard extends StatelessWidget {
  final Workout w;
  final List<String> records;
  const _WorkoutCard({required this.w, required this.records});

  Widget _stat(String value, String label) => Expanded(
        child: Column(
          children: [
            Text(value,
                style: const TextStyle(
                    color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 11)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cat = categoryOf(w.type);
    final km = (w.distanceM ?? 0) / 1000;
    final secs = (w.metrics['moving_s'] ?? w.minutes * 60).toDouble();
    final stats = <Widget>[];
    final lines = <String>[];
    if (cat == Cat.strength) {
      final m = strengthMetrics(w.exercises);
      stats
        ..add(_stat(fmtDur(w.minutes), 'Time'))
        ..add(_stat('${(m['sets'] ?? 0).round()}', 'Sets'))
        ..add(_stat('${(m['reps'] ?? 0).round()}', 'Reps'))
        ..add(_stat('${fmt(m['volume_kg'] ?? 0)} kg', 'Volume'));
      for (final ex in w.exercises) {
        final line = exerciseSummaryLine(ex);
        if (line.isNotEmpty) lines.add('${ex['name']}: $line');
      }
    } else {
      stats.add(_stat(fmtDur(w.minutes), 'Time'));
      if (km > 0) {
        stats.add(_stat('${km.toStringAsFixed(2)} km', 'Distance'));
        if (cat == Cat.cycle) {
          stats.add(_stat('${(km / (secs / 3600)).toStringAsFixed(1)} km/h', 'Speed'));
        } else {
          stats.add(_stat('${fmtPace(secs / km)} /km', 'Pace'));
        }
      }
      final hr = w.metrics['avg_hr'];
      if (hr != null) stats.add(_stat('${hr.round()} bpm', 'Avg heart rate'));
      if (km > 0) {
        final eff = efficiency(w);
        final bpk = beatsPerKm(w);
        if (eff != null) lines.add('Efficiency: ${eff.toStringAsFixed(2)} m per heartbeat');
        if (bpk != null) lines.add('Heartbeats per km: ${bpk.round()}');
      }
    }
    final head = w.title.isEmpty ? catLabel(cat) : w.title;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2E8B74), Color(0xFF0E3B33)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(w.day, style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 12)),
          const SizedBox(height: 2),
          Text(head,
              style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          Row(children: stats),
          if (records.isNotEmpty) ...[
            const SizedBox(height: 16),
            for (final r in records.take(4))
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.emoji_events, size: 15, color: Colors.amber),
                    const SizedBox(width: 6),
                    Expanded(
                        child: Text(r,
                            style: const TextStyle(color: Colors.white, fontSize: 12))),
                  ],
                ),
              ),
          ],
          if (lines.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Divider(color: Color(0x55FFFFFF), height: 1),
            const SizedBox(height: 10),
            for (final l in lines.take(8))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(l, style: const TextStyle(color: Colors.white, fontSize: 12.5)),
              ),
            if (lines.length > 8)
              Text('and ${lines.length - 8} more',
                  style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 11)),
          ],
          const SizedBox(height: 14),
          const Text('Macro Tracker',
              style: TextStyle(color: Color(0x99FFFFFF), fontSize: 10, letterSpacing: 1)),
        ],
      ),
    );
  }
}
