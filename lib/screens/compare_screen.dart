import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../analysis.dart';
import '../db.dart';
import '../nutrients.dart';
import '../scatter_chart.dart';
import '../widgets.dart';
import '../workout_format.dart';
import '../workout_types.dart';

/// Compares two to four workouts of the same kind next to each other, with
/// graphs: runs, walks, hikes and rides by pace or speed, heart rate and
/// efficiency; gym workouts by volume and by every lift they have in common.
class CompareScreen extends StatefulWidget {
  final List<String> ids; // the workouts to start with
  final bool pickOnOpen; // open the list for adding workouts right away
  const CompareScreen({super.key, required this.ids, this.pickOnOpen = false});

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

/// What one workout did with one lift.
class _ExStat {
  double e1 = 0; // best estimated one-repetition maximum
  double volume = 0; // kg x repetitions
  double reps = 0;
  int sets = 0;
  double bestKg = 0, bestReps = 0; // the best set
}

class _CompareScreenState extends State<CompareScreen> {
  static const int _maxWorkouts = 4; // one colour each
  List<String> _ids = [];
  List<Workout> _all = [];

  @override
  void initState() {
    super.initState();
    _ids = [...widget.ids];
    _all = AppDb.instance.loadAllWorkouts();
    if (widget.pickOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pick();
      });
    }
  }

  static bool _isDist(Cat c) =>
      c == Cat.run || c == Cat.walk || c == Cat.hike || c == Cat.cycle;

  /// The chosen workouts in full (laps, heart rate, exercises), oldest first.
  List<Workout> _selected() {
    final out = <Workout>[];
    for (final id in _ids) {
      final w = AppDb.instance.loadWorkout(id);
      if (w != null && !w.deleted) out.add(w);
    }
    out.sort((a, b) => a.startMs.compareTo(b.startMs));
    return out;
  }

  String _label(Workout w, List<Workout> ws) {
    final same = ws.where((x) => x.day == w.day).toList();
    if (same.length < 2) return w.day;
    return '${w.day} #${same.indexOf(w) + 1}';
  }

  Set<String> _liftNames(Workout w) {
    final out = <String>{};
    for (final ex in w.exercises) {
      final n = (ex['name'] ?? '').toString().toLowerCase();
      if (n.isNotEmpty) out.add(n);
    }
    return out;
  }

  // ---------- choosing workouts ----------

  Future<void> _pick() async {
    if (_ids.isEmpty) return;
    final base = AppDb.instance.loadWorkout(_ids.first);
    if (base == null) return;
    final cat = categoryOf(base.type);
    final mine = _liftNames(base);
    final baseKm = (base.distanceM ?? 0) / 1000;
    final candidates = <Workout>[
      for (final w in _all)
        if (!w.deleted &&
            categoryOf(w.type) == cat &&
            (_isDist(cat) ? (w.distanceM ?? 0) > 0 : w.exercises.isNotEmpty))
          w
    ];
    // the most similar first
    double score(Workout w) {
      if (_isDist(cat)) {
        final d = baseKm <= 0 ? 0.0 : ((w.distanceM ?? 0) / 1000 - baseKm).abs() / baseKm;
        return compareRank(d, w, base);
      }
      final theirs = _liftNames(w);
      final union = mine.union(theirs).length;
      final share = union == 0 ? 0.0 : mine.intersection(theirs).length / union;
      return compareRank(1 - share, w, base, diffWeight: 2);
    }

    candidates.sort((a, b) {
      final c = score(a).compareTo(score(b));
      return c != 0 ? c : b.startMs.compareTo(a.startMs);
    });
    final shown = candidates.take(80).toList();
    final chosen = <String>{..._ids};

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setS) => AlertDialog(
          title: Text('Choose up to $_maxWorkouts workouts'),
          content: SizedBox(
            width: 460,
            height: 440,
            child: ListView(
              children: [
                for (final w in shown)
                  CheckboxListTile(
                    dense: true,
                    value: chosen.contains(w.id),
                    title: Text(summaryLine(w), maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: w.id == base.id
                        ? const Text('The workout you started from')
                        : (_isDist(cat)
                            ? Text('${signed((w.distanceM ?? 0) / 1000 - baseKm, ((w.distanceM ?? 0) / 1000 - baseKm).abs().toStringAsFixed(2))} km')
                            : Text('${(mine.intersection(_liftNames(w)).length)} lifts in common')),
                    onChanged: (v) {
                      setS(() {
                        if (v == true) {
                          if (chosen.length < _maxWorkouts) chosen.add(w.id);
                        } else if (chosen.length > 1) {
                          chosen.remove(w.id);
                        }
                      });
                    },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Compare')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _ids = [base.id, ...chosen.where((i) => i != base.id)]);
  }

  // ---------- building ----------

  @override
  Widget build(BuildContext context) {
    final ws = _selected();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Compare workouts'),
        actions: [
          IconButton(icon: const Icon(Icons.add), tooltip: 'Choose workouts', onPressed: _pick),
        ],
      ),
      body: ws.isEmpty
          ? const EmptyState(
              icon: Icons.compare_arrows,
              title: 'Nothing to compare',
              hint: 'Choose workouts with the + button.')
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _chips(ws),
                const SizedBox(height: 12),
                if (ws.length < 2)
                  const EmptyState(
                      icon: Icons.compare_arrows,
                      title: 'Choose a second workout',
                      hint: 'Tap + (top right) and tick the workouts to compare.')
                else
                  ..._content(ws),
              ],
            ),
    );
  }

  Widget _chips(List<Workout> ws) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (var i = 0; i < ws.length; i++)
          Chip(
            avatar: CircleAvatar(
                radius: 6, backgroundColor: chartPalette[i % chartPalette.length]),
            label: Text(_label(ws[i], ws)),
            onDeleted: ws.length > 1
                ? () => setState(() => _ids.remove(ws[i].id))
                : null,
          ),
        ActionChip(
          avatar: const Icon(Icons.add, size: 18),
          label: const Text('Add'),
          onPressed: _pick,
        ),
      ],
    );
  }

  List<Widget> _content(List<Workout> ws) {
    final cat = categoryOf(ws.first.type);
    if (cat == Cat.strength) return _gymContent(ws);
    if (_isDist(cat)) return _runContent(ws, cat);
    return const [
      Text('Comparison is available for runs, walks, hikes, rides and gym workouts.')
    ];
  }

  Widget _card(String title, Widget child, {String? note}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(note,
                    style: TextStyle(
                        fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }

  /// A table with a label column and one column per workout (scrolls sideways
  /// when it does not fit).
  Widget _table(List<TableRow> rows) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const FixedColumnWidth(104),
        columnWidths: const {0: FixedColumnWidth(124)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: rows,
      ),
    );
  }

  Widget _cell(String text, {bool bold = false, String? sub, bool head = false}) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text,
              style: TextStyle(
                  fontSize: head ? 13 : 12,
                  fontWeight: (bold || head) ? FontWeight.w700 : FontWeight.w400,
                  color: bold && !head ? cs.primary : null)),
          if (sub != null && sub.isNotEmpty)
            Text(sub, style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }

  /// Rows of coloured bars, one per workout.
  Widget _bars(List<Workout> ws, List<double?> fracs, List<String> texts, {int? best}) {
    return Column(
      children: [
        for (var i = 0; i < ws.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(
                    width: 84,
                    child: Text(_label(ws[i], ws), style: const TextStyle(fontSize: 12))),
                Expanded(
                  child: SoftBar(
                    value: fracs[i] ?? 0,
                    color: chartPalette[i % chartPalette.length],
                    height: 10,
                  ),
                ),
                SizedBox(
                  width: 112,
                  child: Text(texts[i],
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: best == i ? FontWeight.w700 : FontWeight.w400)),
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ---------- runs, walks, hikes, rides ----------

  String _delta(String key, double? v, double? base) {
    if (v == null || base == null) return '';
    final d = v - base;
    if (key == 'pace' || key == 'time') {
      return signed(d, key == 'pace' ? fmtPace(d.abs()) : hms(d.abs()));
    }
    return signed(d, d.abs().toStringAsFixed(key == 'eff' ? 2 : 1));
  }

  /// The index of the best value, or null.
  int? _best(String key, List<double?> vs) {
    if (!lowerIsBetter(key) && !higherIsBetter(key)) return null;
    int? bi;
    for (var i = 0; i < vs.length; i++) {
      final v = vs[i];
      if (v == null) continue;
      if (bi == null) {
        bi = i;
      } else {
        final b = vs[bi]!;
        if (lowerIsBetter(key) ? v < b : v > b) bi = i;
      }
    }
    return bi;
  }

  List<Widget> _runContent(List<Workout> ws, Cat cat) {
    final cycle = cat == Cat.cycle;
    final order = cycle
        ? ['time', 'speed', 'hr', 'maxhr', 'eff', 'bpk', 'drift', 'power', 'elev']
        : ['time', 'pace', 'hr', 'maxhr', 'eff', 'bpk', 'drift', 'cadence', 'power', 'elev'];
    final keys = [for (final k in order) if (ws.any((w) => runMetric(k, w) != null)) k];

    final rows = <TableRow>[
      TableRow(children: [
        const SizedBox.shrink(),
        for (final w in ws) _cell(_label(w, ws), head: true),
      ]),
      TableRow(children: [
        _cell('Distance'),
        for (final w in ws) _cell('${fmt((w.distanceM ?? 0) / 1000)} km'),
      ]),
      for (final k in keys)
        TableRow(children: () {
          final vs = [for (final w in ws) runMetric(k, w)];
          final best = _best(k, vs);
          return <Widget>[
            _cell(runMetricLabels[k] ?? k),
            for (var i = 0; i < ws.length; i++)
              _cell(
                vs[i] == null ? '-' : runMetricText(k, vs[i]!),
                bold: best == i,
                sub: i == 0 ? '' : _delta(k, vs[i], vs[0]),
              ),
          ];
        }()),
    ];

    final out = <Widget>[
      _card('Side by side', _table(rows),
          note: 'Best value in colour. Small grey numbers: change compared with the first column.'),
    ];

    // bars for the main numbers
    final barKeys = [
      cycle ? 'speed' : 'pace',
      'hr',
      'eff',
      'bpk',
    ].where((k) => ws.any((w) => runMetric(k, w) != null)).toList();
    for (final k in barKeys) {
      final raw = [for (final w in ws) runMetric(k, w)];
      // for pace the bar is the speed, so a longer bar always means faster
      final vals = k == 'pace'
          ? [for (final v in raw) (v == null || v <= 0) ? null : 1 / v]
          : raw;
      var mx = 0.0;
      for (final v in vals) {
        if (v != null) mx = math.max(mx, v);
      }
      final fracs = [for (final v in vals) (v == null || mx <= 0) ? null : v / mx];
      final texts = [for (final v in raw) v == null ? '-' : runMetricText(k, v)];
      final notes = {
        'pace': 'Longer bar = faster.',
        'speed': 'Longer bar = faster.',
        'hr': 'Average heart rate.',
        'eff': 'Metres you cover per heartbeat. Longer bar = more efficient.',
        'bpk':
            'Heartbeats needed for one kilometre (average heart rate x minutes per km). Shorter bar = more efficient.',
      };
      out.add(_card(runMetricLabels[k] ?? k, _bars(ws, fracs, texts, best: _best(k, raw)),
          note: notes[k]));
    }

    // heart rate during the workouts
    if (ws.every((w) => w.hr.length > 1)) {
      out.add(_card(
        'Heart rate during the workout',
        OverlayChart(series: [
          for (final w in ws) OverlaySeries(_label(w, ws), w.hr),
        ]),
        note: 'Hover or tap the chart for the values.',
      ));
    }

    // speed of each lap along the distance
    final lapSeries = <OverlaySeries>[];
    for (final w in ws) {
      final pts = <List<double>>[];
      var km = 0.0;
      for (final l in w.splits) {
        final d = (l['d'] as num?)?.toDouble();
        final s = (l['s'] as num?)?.toDouble();
        if (d == null || s == null || d <= 0 || s <= 0) continue;
        km += d / 1000;
        pts.add([km, d / s * 3.6]);
      }
      if (pts.length >= 2) lapSeries.add(OverlaySeries(_label(w, ws), pts));
    }
    if (lapSeries.length == ws.length) {
      out.add(_card(
        'Speed of each lap (km/h)',
        OverlayChart(series: lapSeries, xUnit: 'km'),
        note: 'Every point is the end of a lap. Higher is faster.',
      ));
    }
    return out;
  }

  // ---------- gym ----------

  Map<String, _ExStat> _statsOf(Workout w) {
    final out = <String, _ExStat>{};
    for (final ex in w.exercises) {
      final name = (ex['name'] ?? '').toString().toLowerCase();
      if (name.isEmpty) continue;
      final st = out.putIfAbsent(name, () => _ExStat());
      for (final s in ((ex['sets'] as List?) ?? const [])) {
        final m = (s as Map).cast<String, dynamic>();
        if ((m['type'] ?? 'normal') == 'warmup') continue;
        final kg = (m['kg'] as num?)?.toDouble() ?? 0;
        final reps = (m['reps'] as num?)?.toDouble() ?? 0;
        st.sets++;
        st.reps += reps;
        st.volume += kg * reps;
        final e = (kg > 0 && reps > 0) ? (e1rm(kg, reps) ?? 0.0) : 0.0;
        if (e > st.e1) {
          st.e1 = e;
          st.bestKg = kg;
          st.bestReps = reps;
        } else if (st.e1 == 0 && (kg > st.bestKg || (kg == st.bestKg && reps > st.bestReps))) {
          st.bestKg = kg;
          st.bestReps = reps;
        }
      }
    }
    return out;
  }

  String _round1(double v) => rawNum((v * 10).round() / 10);

  List<Widget> _gymContent(List<Workout> ws) {
    double? m(Workout w, String k) => w.metrics[k];
    final vols = [for (final w in ws) m(w, 'volume_kg')];
    final sets = [for (final w in ws) m(w, 'sets')];
    final reps = [for (final w in ws) m(w, 'reps')];
    int? top(List<double?> vs) {
      int? bi;
      for (var i = 0; i < vs.length; i++) {
        final v = vs[i];
        if (v != null && (bi == null || v > vs[bi]!)) bi = i;
      }
      return bi;
    }

    final rows = <TableRow>[
      TableRow(children: [
        const SizedBox.shrink(),
        for (final w in ws) _cell(_label(w, ws), head: true),
      ]),
      TableRow(children: [
        _cell('Duration'),
        for (final w in ws) _cell(fmtDur(w.minutes)),
      ]),
      TableRow(children: [
        _cell('Sets'),
        for (var i = 0; i < ws.length; i++)
          _cell(sets[i] == null ? '-' : '${sets[i]!.round()}', bold: top(sets) == i),
      ]),
      TableRow(children: [
        _cell('Repetitions'),
        for (var i = 0; i < ws.length; i++)
          _cell(reps[i] == null ? '-' : '${reps[i]!.round()}', bold: top(reps) == i),
      ]),
      TableRow(children: [
        _cell('Volume'),
        for (var i = 0; i < ws.length; i++)
          _cell(vols[i] == null ? '-' : '${fmt(vols[i]!)} kg', bold: top(vols) == i),
      ]),
    ];

    final out = <Widget>[
      _card('Side by side', _table(rows), note: 'The highest value is in colour.'),
    ];

    // volume bars
    var mxVol = 0.0;
    for (final v in vols) {
      if (v != null) mxVol = math.max(mxVol, v);
    }
    if (mxVol > 0) {
      out.add(_card(
        'Volume',
        _bars(
          ws,
          [for (final v in vols) v == null ? null : v / mxVol],
          [for (final v in vols) v == null ? '-' : '${fmt(v)} kg'],
          best: top(vols),
        ),
        note: 'Weight x repetitions of all working sets.',
      ));
    }

    // the lifts that appear in more than one workout
    final stats = [for (final w in ws) _statsOf(w)];
    final names = <String, String>{};
    for (final w in ws) {
      for (final ex in w.exercises) {
        final n = (ex['name'] ?? '').toString();
        if (n.isNotEmpty) names.putIfAbsent(n.toLowerCase(), () => n);
      }
    }
    final common = [
      for (final k in names.keys)
        if (stats.where((s) => s.containsKey(k)).length >= 2) k
    ];
    if (common.isEmpty) {
      out.add(const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('These workouts have no lift in common.'),
        ),
      ));
    }
    for (final k in common) {
      // the number the bars show: estimated 1RM, or else the volume
      double val(int i) {
        final s = stats[i][k];
        if (s == null) return 0;
        return s.e1 > 0 ? s.e1 : s.volume;
      }

      var mx = 0.0;
      for (var i = 0; i < ws.length; i++) {
        mx = math.max(mx, val(i));
      }
      final fracs = [
        for (var i = 0; i < ws.length; i++)
          stats[i][k] == null || mx <= 0 ? null : val(i) / mx
      ];
      final texts = [
        for (var i = 0; i < ws.length; i++)
          () {
            final s = stats[i][k];
            if (s == null) return '-';
            final best = s.bestKg > 0
                ? '${_round1(s.bestKg)} kg x ${s.bestReps.round()}'
                : '${s.reps.round()} reps';
            return s.e1 > 0 ? '$best (1RM ~${s.e1.round()})' : best;
          }()
      ];
      var bi = -1;
      for (var i = 0; i < ws.length; i++) {
        if (stats[i][k] != null && (bi < 0 || val(i) > val(bi))) bi = i;
      }
      out.add(_card(
        names[k] ?? k,
        _bars(ws, fracs, texts, best: bi < 0 ? null : bi),
        note: 'Best set of each workout. Bars: estimated one-repetition maximum (1RM).',
      ));
    }
    return out;
  }
}
