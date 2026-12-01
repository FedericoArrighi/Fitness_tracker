import 'package:flutter/material.dart';
import '../db.dart';
import '../metrics.dart';
import '../nutrients.dart';

/// Typing in body measurements (circumferences in cm) and the earlier entries.
class BodyPanel extends StatefulWidget {
  final VoidCallback onChanged;
  const BodyPanel({super.key, required this.onChanged});

  @override
  State<BodyPanel> createState() => _BodyPanelState();
}

class _BodyPanelState extends State<BodyPanel> {
  final Map<String, TextEditingController> _c = {
    for (final s in bodySites) s.key: TextEditingController(),
  };
  DateTime _day = DateTime.now();
  // days that have measurements: day -> {place -> cm}
  Map<String, Map<String, double>> _entries = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _load() {
    final all = AppDb.instance.loadDailyMetrics('2000-01-01', '2100-12-31');
    final out = <String, Map<String, double>>{};
    all.forEach((day, m) {
      final mine = <String, double>{};
      for (final s in bodySites) {
        final v = m['bm_${s.key}'];
        if (v != null) mine[s.key] = v;
      }
      if (mine.isNotEmpty) out[day] = mine;
    });
    setState(() {
      _entries = out;
      _fillFields();
    });
  }

  /// The boxes show what was saved for the chosen day.
  void _fillFields() {
    final cur = _entries[dayKey(_day)] ?? const <String, double>{};
    for (final s in bodySites) {
      final v = cur[s.key];
      _c[s.key]!.text = v == null ? '' : rawNum(v);
    }
  }

  /// The latest saved value of a place (shown as a hint).
  String? _hint(String key) {
    final days = _entries.keys.toList()..sort();
    for (final d in days.reversed) {
      final v = _entries[d]![key];
      if (v != null) return rawNum(v);
    }
    return null;
  }

  /// Saves the measurements of a day; other daily numbers stay as they are.
  void _store(String day, Map<String, double> bm) {
    final db = AppDb.instance;
    final old = db.loadDailyMetrics(day, day)[day] ?? <String, double>{};
    final next = <String, double>{
      for (final e in old.entries)
        if (!e.key.startsWith('bm_')) e.key: e.value,
      ...bm,
    };
    final rows = db.raw.select('SELECT source FROM daily_metrics WHERE day = ?', [day]);
    final source = rows.isEmpty ? 'manual' : (rows.first['source'] as String);
    db.saveDailyMetrics(day, next, source: source);
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void _save() {
    final bm = <String, double>{};
    for (final s in bodySites) {
      final t = _c[s.key]!.text.trim();
      if (t.isEmpty) continue;
      final v = parseNum(t);
      if (v == null || v < 5 || v > 300) {
        _snack('${s.label}: enter centimetres (5 to 300).');
        return;
      }
      bm['bm_${s.key}'] = v;
    }
    if (bm.isEmpty) {
      _snack('Enter at least one measurement.');
      return;
    }
    _store(dayKey(_day), bm);
    _snack('Saved.');
    _load();
    widget.onChanged();
  }

  Future<void> _delete(String day) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete these measurements?'),
        content: Text(_dmy(day)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _store(day, {});
    _load();
    widget.onChanged();
  }

  Future<void> _pickDay() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2015),
      lastDate: DateTime(2100),
    );
    if (d == null || !mounted) return;
    setState(() {
      _day = d;
      _fillFields();
    });
  }

  String _dmy(String day) {
    final p = day.split('-');
    return p.length == 3 ? '${p[2]}.${p[1]}.${p[0]}' : day;
  }

  /// "Waist 82 (-0.5) · Chest 101" with the change to the entry before.
  String _summary(String day, List<String> sorted) {
    final i = sorted.indexOf(day);
    final parts = <String>[];
    for (final s in bodySites) {
      final v = _entries[day]![s.key];
      if (v == null) continue;
      double? prev;
      for (var j = i - 1; j >= 0; j--) {
        final p = _entries[sorted[j]]![s.key];
        if (p != null) {
          prev = p;
          break;
        }
      }
      var t = '${s.label} ${rawNum(v)}';
      if (prev != null && (v - prev).abs() >= 0.05) {
        t += ' (${v > prev ? '+' : '-'}${rawNum(((v - prev).abs() * 10).round() / 10)})';
      }
      parts.add(t);
    }
    return parts.join('  \u00b7  ');
  }

  @override
  Widget build(BuildContext context) {
    final sorted = _entries.keys.toList()..sort();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Body measurements', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            const Text(
                'Circumferences in cm. Measure at the same place and time of day '
                'each time. Leave a box empty to skip it.',
                style: TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _pickDay,
              icon: const Icon(Icons.calendar_today, size: 16),
              label: Text(_dmy(dayKey(_day))),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in bodySites)
                  SizedBox(
                    width: 170,
                    child: TextField(
                      controller: _c[s.key],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: s.label,
                        isDense: true,
                        border: const OutlineInputBorder(),
                        hintText: _hint(s.key),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: _save, child: const Text('Save')),
            if (sorted.isNotEmpty) ...[
              const Divider(height: 24),
              Text('Earlier entries', style: Theme.of(context).textTheme.titleSmall),
              for (final day in sorted.reversed.take(10))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(_dmy(day)),
                  subtitle: Text(_summary(day, sorted)),
                  onTap: () => setState(() {
                    _day = DateTime.parse(day);
                    _fillFields();
                  }),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Delete',
                    onPressed: () => _delete(day),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
