part of 'gym_workout_screen.dart';

class _GSet {
  String type; // normal | warmup | dropset | failure
  final TextEditingController kg;
  final TextEditingController reps;
  final TextEditingController rpe; // effort 1-10, optional
  final TextEditingController sec; // time: "m:ss" or seconds
  final TextEditingController km; // distance
  bool done;
  _GSet(
      {this.type = 'normal',
      String kg = '',
      String reps = '',
      String rpe = '',
      String sec = '',
      String km = '',
      this.done = false})
      : kg = TextEditingController(text: kg),
        reps = TextEditingController(text: reps),
        rpe = TextEditingController(text: rpe),
        sec = TextEditingController(text: sec),
        km = TextEditingController(text: km);
  void dispose() {
    kg.dispose();
    reps.dispose();
    rpe.dispose();
    sec.dispose();
    km.dispose();
  }
}

class _GEx {
  String name;
  final List<_GSet> sets;
  String? ss; // exercises with the same value are a superset
  String note = '';
  String kind = 'wr'; // type of the exercise, a key of exerciseKinds
  String machine = ''; // brand and model of the machine
  List<List<String>> cfg = []; // [setting, value] pairs: seat height, pin, ...
  final Key key = UniqueKey(); // lets the list keep track of it while reordering
  _GEx(this.name, this.sets);
}

/// Which boxes a set shows for an exercise type.
List<String> _fieldsOf(String kind) => switch (kind) {
      'br' => ['reps'],
      'wb' || 'ab' => ['kg', 'reps'],
      'du' => ['sec'],
      'dw' => ['kg', 'sec'],
      'dd' => ['km', 'sec'],
      'wd' => ['kg', 'km'],
      _ => ['kg', 'reps'],
    };

bool _usesReps(String kind) => _fieldsOf(kind).contains('reps');

String _labelOf(String kind, String field) => switch (field) {
      'kg' => kind == 'wb' ? '+KG' : (kind == 'ab' ? '-KG' : 'KG'),
      'reps' => 'REPS',
      'km' => 'KM',
      _ => 'TIME',
    };

/// "1:30", "90" or "1:02:03" as seconds.
double? _parseSeconds(String text) {
  final t = text.trim().replaceAll(',', '.');
  if (t.isEmpty) return null;
  if (!t.contains(':')) return double.tryParse(t);
  final parts = t.split(':');
  if (parts.length > 3) return null;
  var total = 0.0;
  for (final p in parts) {
    final v = double.tryParse(p.isEmpty ? '0' : p);
    if (v == null) return null;
    total = total * 60 + v;
  }
  return total;
}

/// The type of an exercise that has no type saved: judged from its sets.
String _guessKind(List sets) {
  var time = false, dist = false, reps = false;
  for (final s in sets) {
    final m = (s as Map).cast<String, dynamic>();
    if (((m['reps'] as num?)?.toDouble() ?? 0) > 0) reps = true;
    if (((m['sec'] as num?)?.toDouble() ?? 0) > 0) time = true;
    if (((m['km'] as num?)?.toDouble() ?? 0) > 0) dist = true;
  }
  if (reps) return 'wr';
  if (dist) return 'dd';
  if (time) return 'du';
  return 'wr';
}

String _mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

String _hhmmss(int s) {
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  final mm = m.toString().padLeft(2, '0'), ss = sec.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$m:$ss';
}

