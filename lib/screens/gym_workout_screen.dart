import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../analysis.dart';
import '../db.dart';
import '../exercise_library.dart';
import '../exercise_setup.dart';
import '../gym_data.dart';
import '../muscles.dart';
import '../nutrients.dart';
import '../routines.dart';
import '../workout_types.dart';
import 'exercise_picker.dart';
import 'lift_tools_screen.dart';
import '../workout_summary.dart';

part 'gym_workout_models.dart';
part 'gym_workout_start.dart';
part 'gym_workout_finish.dart';

/// Logs a gym workout like Hevy: exercises with sets of weight and
/// repetitions, the previous values next to each set, a rest timer, and a
/// summary with new records at the end. Also edits a saved workout.
class GymWorkoutScreen extends StatefulWidget {
  final Workout? editing;
  final Workout? template;
  final bool resume;

  /// Set when the workout was started from a saved routine.
  final String? routineId;
  const GymWorkoutScreen(
      {super.key, this.editing, this.template, this.resume = false, this.routineId});

  @override
  State<GymWorkoutScreen> createState() => _GymWorkoutScreenState();
}

class _GymWorkoutScreenState extends State<GymWorkoutScreen> {
  final _title = TextEditingController();
  final _notes = TextEditingController();
  final _place = TextEditingController(); // gym: name, city
  int? _feel; // how you felt, 1 (weak) to 5 (strong)
  int? _effort; // how hard it was, 1 (very easy) to 10 (maximal effort)
  String _feedback = ''; // a few words about the workout, written at the end
  final List<_GEx> _ex = [];
  final List<_GSet> _graveyard = []; // removed sets, disposed at the end
  late DateTime _start;
  final ValueNotifier<int> _elapsed = ValueNotifier(0);
  final ValueNotifier<int> _rest = ValueNotifier(0); // seconds left
  int _restSeconds = 90; // default rest, for exercises without their own
  Map<String, int> _restByEx = {}; // rest in seconds per exercise (lower-case name)
  static const _restChoices = [0, 30, 45, 60, 75, 90, 105, 120, 150, 180, 210, 240, 300, 360];
  static const _defaultChoices = [30, 60, 90, 120, 150, 180, 240, 300];
  Timer? _timer;
  Timer? _saveTimer;
  _GSet? _watchSet; // the set whose stopwatch is running
  DateTime? _watchStart;
  Timer? _watchTimer;
  bool _finished = false;
  Map<String, List<LiftSession>> _history = {};

  bool get _editing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final savedDefault = int.tryParse(AppDb.instance.getSetting('gym_rest_default') ?? '');
    if (savedDefault != null && _defaultChoices.contains(savedDefault)) {
      _restSeconds = savedDefault;
    }
    try {
      final m = jsonDecode(AppDb.instance.getSetting('gym_rest') ?? '{}') as Map;
      _restByEx = {for (final e in m.entries) e.key as String: (e.value as num).toInt()};
    } catch (_) {
      _restByEx = {};
    }
    _history = allLiftSessions(AppDb.instance.loadAllWorkouts(withEx: true));
    if (_editing) {
      final w = widget.editing!;
      _history.forEach((k, v) => v.removeWhere((s) => s.w.id == w.id));
      _start = DateTime.fromMillisecondsSinceEpoch(w.startMs);
      _title.text = w.title;
      final noteLine = w.notes.split('\n').where((l) => l.startsWith('Note: ')).toList();
      if (noteLine.isNotEmpty) _notes.text = noteLine.first.substring(6);
      for (final l in w.notes.split('\n')) {
        if (l.startsWith('Place: ')) _place.text = l.substring(7);
        if (l.startsWith('Feel: ')) _feel = int.tryParse(l.substring(6).split('/').first.trim());
        if (l.startsWith('Effort: ')) _effort = int.tryParse(l.substring(8).split('/').first.trim());
        if (l.startsWith('Feedback: ')) _feedback = l.substring(10);
      }
      for (final ex in w.exercises) {
        _ex.add(_fromMap(ex, done: true));
      }
    } else {
      var restored = false;
      if (widget.resume) restored = _restoreDraft();
      if (!restored) {
        _start = DateTime.now();
        final places = _recentPlaces();
        if (places.isNotEmpty) _place.text = places.first;
        final t = widget.template;
        if (t != null) {
          _title.text = t.title;
          for (final ex in t.exercises) {
            _ex.add(_fromMap(ex, done: false, prefill: true));
          }
        }
      }
      _elapsed.value = DateTime.now().difference(_start).inSeconds;
      _timer = Timer.periodic(const Duration(seconds: 1), _tick);
      _scheduleSave();
    }
  }

  @override
  void dispose() {
    if (!_editing && !_finished && _ex.isNotEmpty) {
      AppDb.instance.setSetting('gym_draft', jsonEncode(_toDraft()));
    }
    _timer?.cancel();
    _saveTimer?.cancel();
    _watchTimer?.cancel();
    _title.dispose();
    _notes.dispose();
    _place.dispose();
    for (final e in _ex) {
      for (final s in e.sets) {
        s.dispose();
      }
    }
    for (final s in _graveyard) {
      s.dispose();
    }
    _elapsed.dispose();
    _rest.dispose();
    super.dispose();
  }

  void _tick(Timer t) {
    _elapsed.value = DateTime.now().difference(_start).inSeconds;
    if (_rest.value > 0) {
      _rest.value--;
      if (_rest.value == 0) {
        HapticFeedback.heavyImpact();
        SystemSound.play(SystemSoundType.alert);
      }
    }
  }

  _GEx _fromMap(Map<String, dynamic> ex, {required bool done, bool prefill = false}) {
    final sets = <_GSet>[];
    for (final s in ((ex['sets'] as List?) ?? const [])) {
      final m = (s as Map).cast<String, dynamic>();
      final kg = (m['kg'] as num?)?.toDouble() ?? 0;
      final assist = (m['assist'] as num?)?.toDouble() ?? 0;
      final reps = (m['reps'] as num?)?.toDouble();
      final rpe = (m['rpe'] as num?)?.toDouble();
      final sec = (m['sec'] as num?)?.toDouble() ?? 0;
      final km = (m['km'] as num?)?.toDouble() ?? 0;
      sets.add(_GSet(
        type: (m['type'] ?? 'normal').toString(),
        // an assisted set keeps the help in the same box
        kg: assist > 0 ? rawNum(assist) : (kg > 0 ? rawNum(kg) : ''),
        reps: reps == null ? '' : rawNum(reps),
        rpe: rpe == null ? '' : rawNum(rpe),
        sec: sec > 0 ? _hhmmss(sec.round()) : '',
        km: km > 0 ? rawNum(km) : '',
        done: done,
      ));
    }
    if (sets.isEmpty) sets.add(_GSet());
    final exName = (ex['name'] ?? '').toString();
    final g = _GEx(exName, sets)
      ..kind = (ex['kind'] ?? findExercise(exName)?.kind ?? _guessKind((ex['sets'] as List?) ?? const [])).toString()
      ..ss = ex['ss']?.toString()
      ..note = (ex['note'] ?? '').toString();
    g.machine = (ex['mach'] ?? '').toString();
    g.cfg = settingsFromJson(ex['cfg']);
    if (prefill && g.machine.isEmpty && g.cfg.isEmpty) {
      // a routine or an earlier workout: use what you saved for this exercise
      final saved = loadExerciseSetup(g.name);
      g.machine = saved.machine;
      g.cfg = saved.settings;
    }
    return g;
  }

  // ---------- gym places ----------

  List<String> _recentPlaces() {
    try {
      final l = jsonDecode(AppDb.instance.getSetting('gym_places') ?? '[]') as List;
      return [for (final x in l) x.toString()];
    } catch (_) {
      return [];
    }
  }

  void _rememberPlace(String p) {
    final t = p.trim();
    if (t.isEmpty) return;
    final l = _recentPlaces()..removeWhere((x) => x.toLowerCase() == t.toLowerCase());
    l.insert(0, t);
    AppDb.instance.setSetting('gym_places', jsonEncode(l.take(12).toList()));
  }

  // ---------- the draft (survives closing the app) ----------

  Map<String, dynamic> _toDraft() => {
        'start': _start.millisecondsSinceEpoch,
        'title': _title.text,
        'notes': _notes.text,
        'place': _place.text,
        'feel': _feel,
        'effort': _effort,
        'feedback': _feedback,
        'ex': [
          for (final e in _ex)
            {
              'name': e.name,
              'kind': e.kind,
              'ss': e.ss,
              'note': e.note,
              'mach': e.machine,
              'cfg': settingsToJson(e.cfg),
              'sets': [
                for (final s in e.sets)
                  {
                    't': s.type,
                    'kg': s.kg.text,
                    'reps': s.reps.text,
                    'rpe': s.rpe.text,
                    'sec': s.sec.text,
                    'km': s.km.text,
                    'done': s.done
                  }
              ],
            }
        ],
      };

  void _scheduleSave() {
    if (_editing) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () {
      AppDb.instance.setSetting('gym_draft', jsonEncode(_toDraft()));
    });
  }

  bool _restoreDraft() {
    try {
      final d = jsonDecode(AppDb.instance.getSetting('gym_draft') ?? '') as Map;
      _start = DateTime.fromMillisecondsSinceEpoch((d['start'] as num).toInt());
      _title.text = (d['title'] ?? '').toString();
      _notes.text = (d['notes'] ?? '').toString();
      _place.text = (d['place'] ?? '').toString();
      _feel = (d['feel'] as num?)?.toInt();
      _effort = (d['effort'] as num?)?.toInt();
      _feedback = (d['feedback'] ?? '').toString();
      for (final e in (d['ex'] as List)) {
        final m = (e as Map).cast<String, dynamic>();
        final sets = <_GSet>[
          for (final s in (m['sets'] as List))
            _GSet(
              type: ((s as Map)['t'] ?? 'normal').toString(),
              kg: (s['kg'] ?? '').toString(),
              reps: (s['reps'] ?? '').toString(),
              rpe: (s['rpe'] ?? '').toString(),
              sec: (s['sec'] ?? '').toString(),
              km: (s['km'] ?? '').toString(),
              done: s['done'] == true,
            )
        ];
        _ex.add(_GEx((m['name'] ?? '').toString(), sets.isEmpty ? [_GSet()] : sets)
          ..kind = (m['kind'] ?? 'wr').toString()
          ..ss = m['ss']?.toString()
          ..note = (m['note'] ?? '').toString()
          ..machine = (m['mach'] ?? '').toString()
          ..cfg = settingsFromJson(m['cfg']));
      }
      return true;
    } catch (_) {
      _ex.clear();
      return false;
    }
  }

  void _clearDraft() => AppDb.instance.setSetting('gym_draft', '');

  // ---------- helpers ----------

  void _snack(String msg) {
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  /// The same set number in your last session of this exercise.
  LiftSet? _prevSet(_GEx e, int workingIndex) {
    if (!_usesReps(e.kind)) return null;
    final hist = _history[e.name.trim().toLowerCase()];
    if (hist == null || hist.isEmpty) return null;
    final sets = hist.last.sets;
    return workingIndex < sets.length ? sets[workingIndex] : null;
  }

  String _prevText(_GEx e, LiftSet s) {
    final hist = _history[e.name.trim().toLowerCase()]!;
    return hist.last.setText(s);
  }

  int _restFor(_GEx e) => _restByEx[e.name.trim().toLowerCase()] ?? _restSeconds;

  /// Choose the rest time of one exercise. It is remembered for next time.
  Future<void> _pickRest(_GEx e) async {
    final key = e.name.trim().toLowerCase();
    final own = _restByEx[key];
    final choice = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Rest timer: ${e.name}'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('Saved for this exercise and used every time you log it.',
                style: TextStyle(fontSize: 12)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final s in _restChoices)
                  ChoiceChip(
                    label: Text(s == 0 ? 'Off' : _mmss(s)),
                    selected: own == s,
                    onSelected: (_) => Navigator.pop(context, s),
                  ),
              ],
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, -1),
            child: Text('Use the default (${_mmss(_restSeconds)})'),
          ),
        ],
      ),
    );
    if (choice == null) return;
    setState(() {
      if (choice < 0) {
        _restByEx.remove(key);
      } else {
        _restByEx[key] = choice;
      }
    });
    AppDb.instance.setSetting('gym_rest', jsonEncode(_restByEx));
  }

  /// Suggestion for working set number [workingIndex] of [e], from the same
  /// set in the last session (the last set if there were fewer).
  SetHint? _hint(_GEx e, int workingIndex) {
    if (_editing || !_usesReps(e.kind)) return null;
    final hist = _history[e.name.trim().toLowerCase()];
    if (hist == null || hist.isEmpty) return null;
    final sets = hist.last.sets;
    if (sets.isEmpty) return null;
    final p = workingIndex < sets.length ? sets[workingIndex] : sets.last;
    return progressionHint(p.kg, p.reps, p.rpe);
  }

  /// Fills the empty weight and reps boxes of the open sets with the hints.
  void _useHints(_GEx e) {
    setState(() {
      var w = 0;
      for (final s in e.sets) {
        if (s.type == 'warmup') continue;
        final h = _hint(e, w);
        w++;
        if (h == null || s.done || s.type == 'dropset') continue;
        if (s.kg.text.trim().isEmpty && h.kg > 0) s.kg.text = rawNum(h.kg);
        if (s.reps.text.trim().isEmpty) s.reps.text = rawNum(h.reps);
      }
    });
    _scheduleSave();
  }

  Widget _hintLine(_GEx e) {
    final h = _hint(e, 0);
    if (h == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text('Hint: ${h.why}. The grey numbers are suggestions.',
                style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
          ),
          TextButton(onPressed: () => _useHints(e), child: const Text('Use hints')),
        ],
      ),
    );
  }

  void _toggleDone(_GEx e, _GSet s, int workingIndex, bool v) {
    if (v) {
      if (identical(_watchSet, s)) _stopWatch(); // the time is filled in
      final prev = s.type == 'warmup' ? null : _prevSet(e, workingIndex);
      if (s.reps.text.trim().isEmpty && prev != null) {
        s.reps.text = rawNum(prev.reps);
        if (s.kg.text.trim().isEmpty && prev.kg > 0) s.kg.text = rawNum(prev.kg);
      }
      if (!_hasValue(e, s)) {
        _snack(_missingText(e.kind));
        return;
      }
      if (!_editing) {
        // In a superset the rest starts after the last exercise of the round.
        final group = e.ss == null ? [e] : _ex.where((x) => x.ss == e.ss).toList();
        if (identical(group.last, e)) {
          _rest.value = group.map(_restFor).reduce((a, b) => a > b ? a : b);
        } else {
          _rest.value = 0;
        }
      }
    }
    setState(() => s.done = v);
    _scheduleSave();
  }

  Future<void> _addExercise() async {
    final name = await pickExercise(context, _history);
    if (name == null || name.trim().isEmpty) return;
    final g = _GEx(name.trim(), [_GSet()]);
    g.kind = findExercise(g.name)?.kind ?? 'wr';
    final saved = loadExerciseSetup(g.name);
    g.machine = saved.machine;
    g.cfg = saved.settings;
    setState(() => _ex.add(g));
    _scheduleSave();
  }

  /// Machine and settings of one exercise (also remembered for next time).
  Future<void> _editSetup(_GEx e) async {
    final r = await editExerciseSetupDialog(context, e.name,
        current: ExerciseSetup(e.machine, e.cfg));
    if (r == null || !mounted) return;
    setState(() {
      e.machine = r.machine;
      e.cfg = r.settings;
    });
    _scheduleSave();
  }

  /// At the end: the gym, how it felt and a few words about the workout.
  /// Returns true to save the workout.
  Future<bool> _finishDialog() async {
    final r = await _askFinishDetails(context,
        editing: _editing, place: _place, feel: _feel, effort: _effort, feedback: _feedback);
    _feel = r.feel;
    _effort = r.effort;
    _feedback = r.feedback;
    return r.ok;
  }

  Future<void> _discard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_editing ? 'Leave without saving?' : 'Discard this workout?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(_editing ? 'Leave' : 'Discard')),
        ],
      ),
    );
    if (ok != true) return;
    _finished = true;
    if (!_editing) _clearDraft();
    if (mounted) Navigator.pop(context, false);
  }

  List<String> _records(List<Map<String, dynamic>> exs) => _newRecordsOf(exs, _history);

  Future<void> _finish() async {
    final exs = <Map<String, dynamic>>[];
    for (final e in _ex) {
      final sets = <Map<String, dynamic>>[];
      for (final s in e.sets) {
        if (!s.done || !_hasValue(e, s)) continue;
        final rpe = parseNum(s.rpe.text);
        final kgBox = parseNum(s.kg.text) ?? 0.0;
        final reps = parseNum(s.reps.text) ?? 0.0;
        final sec = _parseSeconds(s.sec.text) ?? 0.0;
        final km = parseNum(s.km.text) ?? 0.0;
        sets.add({
          'type': s.type,
          // the help of an assisted set is not a weight that was lifted
          'kg': e.kind == 'ab' ? 0.0 : kgBox,
          if (e.kind == 'ab' && kgBox > 0) 'assist': kgBox,
          if (reps > 0) 'reps': reps,
          if (sec > 0) 'sec': sec,
          if (km > 0) 'km': km,
          if (rpe != null && rpe >= 1 && rpe <= 10) 'rpe': rpe,
        });
      }
      if (sets.isNotEmpty) {
        exs.add({
          'name': e.name.trim(),
          if (e.kind != 'wr') 'kind': e.kind,
          'sets': sets,
          if (e.ss != null) 'ss': e.ss,
          if (e.note.trim().isNotEmpty) 'note': e.note.trim(),
          if (e.machine.trim().isNotEmpty) 'mach': e.machine.trim(),
          if (e.cfg.isNotEmpty) 'cfg': settingsToJson(e.cfg),
        });
      }
    }
    if (exs.isEmpty) {
      _snack('Tick the sets you completed first.');
      return;
    }
    if (!await _finishDialog() || !mounted) return;
    var end = _editing
        ? DateTime.fromMillisecondsSinceEpoch(widget.editing!.endMs)
        : DateTime.now();
    if (!end.isAfter(_start)) end = _start.add(const Duration(minutes: 1));
    final metrics = strengthMetrics(exs);
    final userNote = _notes.text.trim();
    final place = _place.text.trim().replaceAll('\n', ' ');
    _rememberPlace(place);
    final notes = [
      strengthNotes(exs),
      if (place.isNotEmpty) 'Place: $place',
      if (_feel != null) 'Feel: $_feel/5',
      if (_effort != null) 'Effort: $_effort/10',
      if (_feedback.isNotEmpty) 'Feedback: $_feedback',
      if (userNote.isNotEmpty) 'Note: $userNote',
    ].join('\n');
    final title = _title.text.trim().isEmpty ? 'Gym workout' : _title.text.trim();
    final prs = _records(exs);

    final Workout w = _editing
        ? widget.editing!.copyWith(
            title: title,
            notes: notes,
            metrics: {...(Map<String, double>.from(widget.editing!.metrics)..remove('rpe')), ...metrics},
            exercises: exs,
            source: 'manual',
          )
        : Workout(
            id: newId(),
            day: dayKey(_start),
            startMs: _start.millisecondsSinceEpoch,
            endMs: end.millisecondsSinceEpoch,
            type: 'STRENGTH_TRAINING',
            title: title,
            source: 'app',
            notes: notes,
            metrics: metrics,
            exercises: exs,
          );
    AppDb.instance.saveWorkout(w);
    // a watch session of the same time (Garmin) imported earlier joins this one
    if (!_editing) AppDb.instance.absorbWatchTwin(w);
    _finished = true;
    _timer?.cancel();
    _saveTimer?.cancel();
    if (!_editing) _clearDraft();
    if (!mounted) return;
    await showWorkoutSummary(context, w,
        records: prs, title: _editing ? 'Workout updated' : 'Workout saved');
    if (!_editing && mounted) await _offerRoutineUpdate(exs);
    if (mounted) Navigator.pop(context, true);
  }

  /// After a workout that was started from a routine: use today's weights
  /// and reps the next time.
  Future<void> _offerRoutineUpdate(List<Map<String, dynamic>> done) =>
      _routineUpdateOffer(context, widget.routineId, done);

  // ---------- supersets, warm-ups, drop sets, notes ----------

  /// Dragging an exercise to a new place.
  void _reorder(int oldIndex, int newIndex) {
    if (newIndex == oldIndex) return;
    setState(() {
      final e = _ex.removeAt(oldIndex);
      _ex.insert(newIndex, e);
    });
    _scheduleSave();
  }

  /// One place up (-1) or down (+1); also works when the list is long.
  void _move(int i, int delta) {
    final j = i + delta;
    if (j < 0 || j >= _ex.length) return;
    setState(() {
      final e = _ex.removeAt(i);
      _ex.insert(j, e);
    });
    _scheduleSave();
  }

  /// Puts exercise [i] and the next one in a superset.
  void _superset(int i) {
    if (i >= _ex.length - 1) return;
    setState(() {
      final a = _ex[i], b = _ex[i + 1];
      if (a.ss != null) {
        b.ss = a.ss;
      } else if (b.ss != null) {
        a.ss = b.ss;
      } else {
        final id = 's${DateTime.now().millisecondsSinceEpoch}';
        a.ss = id;
        b.ss = id;
      }
    });
    _scheduleSave();
  }

  void _leaveSuperset(_GEx e) {
    setState(() {
      final id = e.ss;
      e.ss = null;
      // a group of one is no group
      final rest = _ex.where((x) => x.ss == id).toList();
      if (id != null && rest.length == 1) rest.first.ss = null;
    });
    _scheduleSave();
  }

  void _addWarmups(_GEx e) {
    final base = _firstKg(e) ?? _hint(e, 0)?.kg ?? _prevSet(e, 0)?.kg;
    if (base == null || base <= 0) {
      _snack('Enter the working weight first.');
      return;
    }
    final w = warmupScheme(base);
    if (w.isEmpty) {
      _snack('${rawNum(base)} kg is light enough to start without a warm-up.');
      return;
    }
    setState(() {
      final firstWork = e.sets.indexWhere((s) => s.type != 'warmup');
      final at = firstWork < 0 ? e.sets.length : firstWork;
      e.sets.insertAll(at, [
        for (final x in w) _GSet(type: 'warmup', kg: rawNum(x.kg), reps: '${x.reps}')
      ]);
    });
    _scheduleSave();
  }

  /// A drop set: about 20 % lighter than the last set.
  void _addDropSet(_GEx e) {
    double? last;
    for (final s in e.sets) {
      final k = parseNum(s.kg.text);
      if (s.type != 'warmup' && k != null && k > 0) last = k;
    }
    var kg = '';
    if (last != null) {
      var d = ((last * 0.8) / 2.5).round() * 2.5;
      if (d >= last) d = last - 2.5;
      if (d > 0) kg = rawNum(d);
    }
    setState(() => e.sets.add(_GSet(type: 'dropset', kg: kg)));
    _scheduleSave();
  }

  Future<void> _editNote(_GEx e) async {
    final c = TextEditingController(text: e.note);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Note: ${e.name}'),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Seat height, grip, tempo, how it felt...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => e.note = c.text.trim());
    _scheduleSave();
  }

  Future<void> _saveAsRoutine() async {
    final exs = <Map<String, dynamic>>[
      for (final e in _ex)
        {
          'name': e.name.trim(),
          if (e.ss != null) 'ss': e.ss,
          'note': e.note,
          'sets': <Map<String, dynamic>>[
            for (final s in e.sets)
              {
                'type': s.type,
                'kg': parseNum(s.kg.text) ?? 0.0,
                'reps': parseNum(s.reps.text) ?? 0.0,
              }
          ],
        }
    ];
    final id = await saveRoutineDialog(context, suggestedName: _title.text.trim(), exercises: exs);
    if (id != null) _snack('Routine saved.');
  }

  /// The weight of the first set that has one (for the plate calculator).
  double? _firstKg(_GEx e) {
    for (final s in e.sets) {
      final k = parseNum(s.kg.text);
      if (k != null && k > 0) return k;
    }
    return null;
  }

  /// The set with the highest estimated 1RM (for the 1RM calculator).
  LiftSet? _bestSet(_GEx e) {
    LiftSet? best;
    double? bestV;
    for (final s in e.sets) {
      final kg = parseNum(s.kg.text) ?? 0, reps = parseNum(s.reps.text) ?? 0;
      final v = e1rm(kg, reps);
      if (v != null && (bestV == null || v > bestV)) {
        best = LiftSet(kg, reps);
        bestV = v;
      }
    }
    return best;
  }

  Widget _e1rmLine(_GEx e) {
    double? today;
    for (final s in e.sets) {
      if (!s.done || s.type == 'warmup') continue;
      final v = e1rm(parseNum(s.kg.text) ?? 0, parseNum(s.reps.text) ?? 0);
      if (v != null && (today == null || v > today)) today = v;
    }
    double? before;
    for (final sess in (_history[e.name.trim().toLowerCase()] ?? const <LiftSession>[])) {
      for (final s in sess.sets) {
        final v = e1rm(s.kg, s.reps);
        if (v != null && (before == null || v > before)) before = v;
      }
    }
    if (today == null && before == null) return const SizedBox.shrink();
    final up = today != null && before != null && today > before + 0.05;
    final text = [
      if (today != null) 'Est. 1RM today ${fmt(today)} kg',
      if (before != null) 'best before ${fmt(before)} kg',
    ].join('  |  ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(up ? '$text  (new best)' : text,
          style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).hintColor,
              fontWeight: up ? FontWeight.w700 : FontWeight.normal)),
    );
  }

  // ---------- display ----------

  Widget _numBox(TextEditingController c, {String? hint}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: TextField(
          controller: c,
          textAlign: TextAlign.center,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            hintText: hint,
            contentPadding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
          ),
          onChanged: (_) => _scheduleSave(),
        ),
      );

  // ---------- exercise types and the stopwatch ----------

  /// Is there something to save in this set, for the type of the exercise?
  bool _hasValue(_GEx e, _GSet s) {
    final sec = _parseSeconds(s.sec.text) ?? 0;
    final km = parseNum(s.km.text) ?? 0;
    return switch (e.kind) {
      'du' || 'dw' => sec > 0,
      'dd' => sec > 0 || km > 0,
      'wd' => km > 0,
      _ => (parseNum(s.reps.text) ?? 0) > 0,
    };
  }

  String _missingText(String kind) => switch (kind) {
        'du' || 'dw' => 'Enter the time first.',
        'dd' => 'Enter the time or the distance first.',
        'wd' => 'Enter the distance first.',
        _ => 'Enter the repetitions first.',
      };

  /// Choose the type of an exercise (weight and reps, duration, ...). It is
  /// remembered for this exercise in the exercise library.
  Future<void> _pickKind(_GEx e) async {
    final k = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Type of ${e.name}'),
        children: [
          for (final x in exerciseKinds.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, x.key),
              child: Text(x.value,
                  style: TextStyle(
                      fontWeight: e.kind == x.key ? FontWeight.w700 : FontWeight.normal)),
            ),
        ],
      ),
    );
    if (k == null || k == e.kind || !mounted) return;
    setState(() => e.kind = k);
    final lib = findExercise(e.name);
    saveCustomExercise(LibExercise(
      e.name.trim(),
      lib?.equipment ?? 'other',
      k,
      lib?.muscles ?? muscleProfileOf(e.name, loadMuscleOverrides()),
      custom: true,
      id: (lib != null && lib.custom) ? lib.id : '',
    ));
    _scheduleSave();
  }

  /// One stopwatch at a time: it fills the time box of a set.
  void _toggleWatch(_GSet s) {
    if (identical(_watchSet, s)) {
      _stopWatch();
      return;
    }
    _stopWatch();
    _watchSet = s;
    _watchStart = DateTime.now();
    _watchTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final st = _watchStart;
      final ws = _watchSet;
      if (st == null || ws == null) return;
      ws.sec.text = _hhmmss(DateTime.now().difference(st).inSeconds);
    });
    setState(() {});
  }

  void _stopWatch() {
    _watchTimer?.cancel();
    _watchTimer = null;
    final s = _watchSet;
    final st = _watchStart;
    _watchSet = null;
    _watchStart = null;
    if (s != null && st != null) {
      s.sec.text = _hhmmss(DateTime.now().difference(st).inSeconds);
    }
    if (mounted) setState(() {});
    _scheduleSave();
  }

  Widget _timeBox(_GSet s) {
    final running = identical(_watchSet, s);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: TextField(
        controller: s.sec,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9:.,]'))],
        decoration: InputDecoration(
          isDense: true,
          border: const OutlineInputBorder(),
          hintText: 'm:ss',
          contentPadding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
          suffixIcon: IconButton(
            tooltip: running ? 'Stop the stopwatch' : 'Start the stopwatch',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(running ? Icons.stop_circle_outlined : Icons.play_circle_outline,
                size: 20),
            onPressed: () => _toggleWatch(s),
          ),
        ),
        onChanged: (_) => _scheduleSave(),
      ),
    );
  }

  Widget _fieldBox(_GSet s, String field, SetHint? hint) {
    switch (field) {
      case 'kg':
        return _numBox(s.kg, hint: (hint != null && hint.kg > 0) ? rawNum(hint.kg) : null);
      case 'reps':
        return _numBox(s.reps, hint: hint == null ? null : rawNum(hint.reps));
      case 'km':
        return _numBox(s.km);
      default:
        return _timeBox(s);
    }
  }

  Widget _setRow(_GEx e, int j) {
    final s = e.sets[j];
    final workingIndex = e.sets.take(j).where((x) => x.type != 'warmup').length;
    final label = switch (s.type) {
      'warmup' => 'W',
      'dropset' => 'D',
      'failure' => 'F',
      _ => '${workingIndex + 1}',
    };
    final prev = s.type == 'warmup' ? null : _prevSet(e, workingIndex);
    final hint = (s.type == 'warmup' || s.type == 'dropset') ? null : _hint(e, workingIndex);
    final cs = Theme.of(context).colorScheme;
    final record = s.done && s.type != 'warmup' && _isRecordSet(e, s);
    Widget row = Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(
        color: s.done ? cs.primaryContainer.withValues(alpha: 0.45) : null,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: PopupMenuButton<String>(
              tooltip: 'Set type',
              onSelected: (v) {
                setState(() {
                  if (v == 'delete') {
                    _graveyard.add(e.sets.removeAt(j));
                  } else {
                    s.type = v;
                  }
                });
                _scheduleSave();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'normal', child: Text('Normal set')),
                PopupMenuItem(value: 'warmup', child: Text('Warm-up set')),
                PopupMenuItem(value: 'dropset', child: Text('Drop set')),
                PopupMenuItem(value: 'failure', child: Text('Failure set')),
                PopupMenuItem(value: 'delete', child: Text('Delete this set')),
              ],
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
          ),
          SizedBox(
            width: 84,
            child: InkWell(
              onTap: prev == null
                  ? null
                  : () {
                      setState(() {
                        s.kg.text = prev.kg > 0 ? rawNum(prev.kg) : '';
                        s.reps.text = rawNum(prev.reps);
                      });
                      _scheduleSave();
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(prev == null ? '-' : _prevText(e, prev),
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
              ),
            ),
          ),
          for (final f in _fieldsOf(e.kind)) Expanded(child: _fieldBox(s, f, hint)),
          SizedBox(width: 56, child: _numBox(s.rpe)),
          SizedBox(
            width: 72,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (record)
                  const Tooltip(
                    message: 'New best',
                    child: Icon(Icons.emoji_events, color: Colors.amber, size: 20),
                  ),
                Transform.scale(
                  scale: 1.15,
                  child: Checkbox(
                    value: s.done,
                    onChanged: (v) => _toggleDone(e, s, workingIndex, v ?? false),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    // on a phone a set can also be swiped away
    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.android || platform == TargetPlatform.iOS) {
      row = Dismissible(
        key: ObjectKey(s),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 16),
          decoration: BoxDecoration(
            color: cs.errorContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(Icons.delete_outline, color: cs.onErrorContainer),
        ),
        onDismissed: (_) {
          setState(() => _graveyard.add(e.sets.removeAt(j)));
          _scheduleSave();
        },
        child: row,
      );
    }
    return row;
  }

  /// Is this set better than everything of the earlier workouts (estimated 1RM)?
  bool _isRecordSet(_GEx e, _GSet s) {
    if (_editing || !_usesReps(e.kind)) return false;
    final v = e1rm(parseNum(s.kg.text) ?? 0, parseNum(s.reps.text) ?? 0);
    if (v == null) return false;
    double? before;
    for (final sess in (_history[e.name.trim().toLowerCase()] ?? const <LiftSession>[])) {
      for (final x in sess.sets) {
        final w = e1rm(x.kg, x.reps);
        if (w != null && (before == null || w > before)) before = w;
      }
    }
    return before != null && v > before + 0.05;
  }

  /// The machine and settings of an exercise in one line; tap to change.
  Widget _setupLine(_GEx e) {
    final summary = ExerciseSetup(e.machine, e.cfg).summary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        onTap: () => _editSetup(e),
        child: Row(
          children: [
            const Icon(Icons.tune, size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                summary.isEmpty ? 'Machine and settings' : summary,
                style: TextStyle(
                    fontSize: 12,
                    color: summary.isEmpty ? Theme.of(context).hintColor : null),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _exerciseCard(int i) {
    final e = _ex[i];
    const head = TextStyle(fontSize: 11, fontWeight: FontWeight.w600);
    // exercises of one superset share a coloured stripe
    Color? stripe;
    if (e.ss != null) {
      final ids = <String>[];
      for (final x in _ex) {
        if (x.ss != null && !ids.contains(x.ss)) ids.add(x.ss!);
      }
      const colors = [Colors.orange, Colors.teal, Colors.purple, Colors.pink];
      stripe = colors[ids.indexOf(e.ss!) % colors.length];
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: stripe == null
            ? null
            : BoxDecoration(border: Border(left: BorderSide(color: stripe, width: 5))),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ReorderableDragStartListener(
                  index: i,
                  child: const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Tooltip(message: 'Drag to reorder', child: Icon(Icons.drag_handle)),
                  ),
                ),
                Expanded(
                  child: Text(e.name,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                ),
                TextButton.icon(
                  onPressed: () => _pickRest(e),
                  icon: const Icon(Icons.timer_outlined, size: 18),
                  label: Text(_restFor(e) == 0 ? 'Off' : _mmss(_restFor(e)),
                      style: TextStyle(
                          fontWeight: _restByEx.containsKey(e.name.trim().toLowerCase())
                              ? FontWeight.w700
                              : FontWeight.normal)),
                ),
                PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'plates') showPlateCalculator(context, kg: _firstKg(e));
                    if (v == 'onerm') {
                      final b = _bestSet(e);
                      showOneRmCalculator(context, kg: b?.kg, reps: b?.reps);
                    }
                    if (v == 'moveup') _move(i, -1);
                    if (v == 'movedown') _move(i, 1);
                    if (v == 'superset') _superset(i);
                    if (v == 'unsuperset') _leaveSuperset(e);
                    if (v == 'warmups') _addWarmups(e);
                    if (v == 'drop') _addDropSet(e);
                    if (v == 'note') _editNote(e);
                    if (v == 'setup') _editSetup(e);
                    if (v == 'kind') _pickKind(e);
                    if (v == 'remove') {
                      setState(() {
                        _graveyard.addAll(_ex.removeAt(i).sets);
                      });
                      _scheduleSave();
                    }
                  },
                  itemBuilder: (_) => [
                    if (i > 0) const PopupMenuItem(value: 'moveup', child: Text('Move up')),
                    if (i < _ex.length - 1)
                      const PopupMenuItem(value: 'movedown', child: Text('Move down')),
                    const PopupMenuItem(value: 'warmups', child: Text('Add warm-up sets')),
                    const PopupMenuItem(value: 'drop', child: Text('Add a drop set')),
                    if (e.ss == null && i < _ex.length - 1)
                      const PopupMenuItem(
                          value: 'superset', child: Text('Superset with the next exercise')),
                    if (e.ss != null && i < _ex.length - 1 && _ex[i + 1].ss != e.ss)
                      const PopupMenuItem(
                          value: 'superset', child: Text('Add the next exercise to the superset')),
                    if (e.ss != null)
                      const PopupMenuItem(
                          value: 'unsuperset', child: Text('Remove from the superset')),
                    const PopupMenuItem(
                        value: 'setup', child: Text('Machine and settings...')),
                    const PopupMenuItem(value: 'kind', child: Text('Exercise type...')),
                    PopupMenuItem(
                        value: 'note',
                        child: Text(e.note.isEmpty ? 'Add a note' : 'Edit the note')),
                    const PopupMenuItem(value: 'plates', child: Text('Plate calculator')),
                    const PopupMenuItem(value: 'onerm', child: Text('1RM calculator')),
                    const PopupMenuItem(value: 'remove', child: Text('Remove exercise')),
                  ],
                ),
              ],
            ),
            if (e.ss != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'Superset with ${_ex.where((x) => x.ss == e.ss && !identical(x, e)).map((x) => x.name).join(', ')}',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.primary),
                ),
              ),
            _setupLine(e),
            if (e.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(e.note,
                    style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
              ),
            _hintLine(e),
            _e1rmLine(e),
            Row(
              children: [
                const SizedBox(width: 40, child: Center(child: Text('SET', style: head))),
                const SizedBox(width: 84, child: Center(child: Text('PREVIOUS', style: head))),
                for (final f in _fieldsOf(e.kind))
                  Expanded(child: Center(child: Text(_labelOf(e.kind, f), style: head))),
                const SizedBox(width: 56, child: Center(child: Text('RPE', style: head))),
                const SizedBox(width: 72),
              ],
            ),
            for (var j = 0; j < e.sets.length; j++) _setRow(e, j),
            TextButton.icon(
              onPressed: () {
                setState(() {
                  final last = e.sets.isEmpty ? null : e.sets.last;
                  e.sets.add(_GSet(
                    kg: last?.kg.text ?? '',
                    reps: last?.reps.text ?? '',
                    km: last?.km.text ?? '',
                  ));
                });
                _scheduleSave();
              },
              icon: const Icon(Icons.add),
              label: const Text('Add set'),
            ),
          ],
        ),
      ),
    );
  }

  /// The rest timer stays at the bottom of the screen while you scroll.
  Widget _restBar() {
    if (_editing) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: _rest,
      builder: (context, left, _) => left <= 0
          ? const SizedBox.shrink()
          : Material(
              elevation: 8,
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Row(
                    children: [
                      const Icon(Icons.timer_outlined),
                      const SizedBox(width: 8),
                      Text('Rest  ${_mmss(left)}',
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                      const Spacer(),
                      TextButton(
                          onPressed: () => _rest.value = left > 15 ? left - 15 : 1,
                          child: const Text('-15 s')),
                      TextButton(
                          onPressed: () => _rest.value = left + 15,
                          child: const Text('+15 s')),
                      IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: 'Skip',
                          onPressed: () => _rest.value = 0),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: _editing ? 'Leave' : 'Discard',
          onPressed: _discard,
        ),
        title: _editing
            ? const Text('Edit workout')
            : ValueListenableBuilder<int>(
                valueListenable: _elapsed,
                builder: (context, s, _) => Text('Workout  ${_hhmmss(s)}'),
              ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (v) {
              if (v == 'routine') _saveAsRoutine();
              if (v == 'plates') showPlateCalculator(context);
              if (v == 'onerm') showOneRmCalculator(context);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'routine', child: Text('Save as routine...')),
              PopupMenuItem(value: 'plates', child: Text('Plate calculator')),
              PopupMenuItem(value: 'onerm', child: Text('1RM calculator')),
            ],
          ),
          TextButton(
            onPressed: _finish,
            child: Text(_editing ? 'Save' : 'Finish'),
          ),
        ],
      ),
      bottomNavigationBar: _restBar(),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          TextField(
            controller: _title,
            decoration: const InputDecoration(
              labelText: 'Workout name',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => _scheduleSave(),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _place,
            decoration: InputDecoration(
              labelText: 'Gym (name, city)',
              prefixIcon: const Icon(Icons.place_outlined),
              border: const OutlineInputBorder(),
              suffixIcon: PopupMenuButton<String>(
                icon: const Icon(Icons.arrow_drop_down),
                tooltip: 'Your gyms',
                onSelected: (v) {
                  setState(() => _place.text = v);
                  _scheduleSave();
                },
                itemBuilder: (_) {
                  final places = _recentPlaces();
                  if (places.isEmpty) {
                    return const [
                      PopupMenuItem<String>(
                          enabled: false, value: '', child: Text('No gyms saved yet')),
                    ];
                  }
                  return [
                    for (final p in places) PopupMenuItem<String>(value: p, child: Text(p)),
                  ];
                },
              ),
            ),
            onChanged: (_) => _scheduleSave(),
          ),
          const SizedBox(height: 8),
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: _reorder,
            children: [
              for (var i = 0; i < _ex.length; i++)
                KeyedSubtree(key: _ex[i].key, child: _exerciseCard(i)),
            ],
          ),
          FilledButton.icon(
            onPressed: _addExercise,
            icon: const Icon(Icons.add),
            label: const Text('Add exercise'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'Notes',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => _scheduleSave(),
          ),
          if (!_editing)
            Row(
              children: [
                const Flexible(
                    child: Text('Default rest (exercises without their own):  ')),
                DropdownButton<int>(
                  value: _restSeconds,
                  items: [
                    for (final s in _defaultChoices)
                      DropdownMenuItem(value: s, child: Text(_mmss(s))),
                  ],
                  onChanged: (v) {
                    setState(() => _restSeconds = v ?? _restSeconds);
                    AppDb.instance.setSetting('gym_rest_default', '$_restSeconds');
                  },
                ),
              ],
            ),
          const SizedBox(height: 16),
          if (!_editing)
            OutlinedButton(
              onPressed: _discard,
              child: const Text('Discard workout'),
            ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}
