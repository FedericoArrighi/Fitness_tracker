import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'backup_service.dart';
import 'db.dart';
import 'gym_data.dart';
import 'workout_types.dart';

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
  'September', 'October', 'November', 'December'
];

/// The built-in PDF fonts only know Latin-1: other characters become "?".
String _s(String t) => String.fromCharCodes(t.runes.map((c) => c > 255 ? 63 : c));

String _n(double v, [int digits = 0]) => v.toStringAsFixed(digits);

double _avg(List<double> v) => v.isEmpty ? 0 : v.fold(0.0, (a, b) => a + b) / v.length;

/// Writes a PDF with the training, food and body numbers of one month into
/// the "reports" folder next to the backups and returns its path.
Future<String> makeMonthlyReport(int year, int month) async {
  final db = AppDb.instance;
  final first = DateTime(year, month, 1);
  final last = DateTime(year, month + 1, 0);
  final from = dayKey(first), to = dayKey(last);
  final nDays = last.day;

  // ---- training ----
  final ws = [
    for (final w in db.loadAllWorkouts(withEx: true))
      if (!w.deleted && w.day.compareTo(from) >= 0 && w.day.compareTo(to) <= 0) w
  ]..sort((a, b) => a.startMs.compareTo(b.startMs));
  var totalMin = 0.0, runKm = 0.0, rideKm = 0.0, gymSessions = 0, gymSets = 0.0, gymVolume = 0.0;
  final minutesPerDay = List<double>.filled(nDays, 0);
  for (final w in ws) {
    totalMin += w.minutes;
    final di = int.parse(w.day.substring(8, 10)) - 1;
    if (di >= 0 && di < nDays) minutesPerDay[di] += w.minutes;
    final cat = categoryOf(w.type);
    if (cat == Cat.run) runKm += (w.distanceM ?? 0) / 1000;
    if (cat == Cat.cycle) rideKm += (w.distanceM ?? 0) / 1000;
    if (cat == Cat.strength) {
      gymSessions++;
      final m = strengthMetrics(w.exercises);
      gymSets += m['sets'] ?? 0;
      gymVolume += m['volume_kg'] ?? 0;
    }
  }

  // ---- food ----
  final food = db.dailyTotals(from, to);
  final targets = db.loadTargets();
  final kcalPerDay = List<double>.filled(nDays, 0);
  final kcals = <double>[], prot = <double>[], carbs = <double>[], fat = <double>[];
  food.forEach((day, t) {
    final k = t.totals['calories'];
    if (k != null) {
      kcals.add(k);
      final di = int.parse(day.substring(8, 10)) - 1;
      if (di >= 0 && di < nDays) kcalPerDay[di] = k;
    }
    if (t.totals['protein'] != null) prot.add(t.totals['protein']!);
    if (t.totals['carbs'] != null) carbs.add(t.totals['carbs']!);
    if (t.totals['fat'] != null) fat.add(t.totals['fat']!);
  });

  // ---- body ----
  final weights = [for (final w in db.loadWeights(from)) if (w.day.compareTo(to) <= 0) w];
  final daily = db.loadDailyMetrics(from, to);
  final sleep = <double>[], steps = <double>[], rhr = <double>[];
  for (final m in daily.values) {
    if (m['sleep_total'] != null) sleep.add(m['sleep_total']!);
    if (m['steps'] != null) steps.add(m['steps']!);
    if (m['resting_hr'] != null) rhr.add(m['resting_hr']!);
  }

  // ---- the document ----
  const green = PdfColor.fromInt(0xFF3FA68A);
  const orange = PdfColor.fromInt(0xFFD9822B);
  final doc = pw.Document();

  pw.Widget heading(String t) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14, bottom: 5),
        child: pw.Text(_s(t), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
      );

  pw.Widget kv(String k, String v) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
        child: pw.Row(children: [
          pw.SizedBox(width: 170, child: pw.Text(_s(k), style: const pw.TextStyle(fontSize: 10))),
          pw.Text(_s(v), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
        ]),
      );

  pw.Widget bars(List<double> vs, PdfColor color, String unit) {
    var mx = 0.0;
    for (final v in vs) {
      if (v > mx) mx = v;
    }
    const h = 64.0;
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.SizedBox(
        height: h,
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            for (final v in vs)
              pw.Expanded(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 0.6),
                  child: pw.Container(height: mx <= 0 ? 0.5 : (h * v / mx).clamp(0.5, h).toDouble(), color: color),
                ),
              ),
          ],
        ),
      ),
      pw.SizedBox(height: 2),
      pw.Text(_s('Day 1 to $nDays. Highest: ${_n(mx)} $unit'), style: const pw.TextStyle(fontSize: 8)),
    ]);
  }

  String targetText(String key, String unit) =>
      targets[key] == null ? '' : '   (target ${_n(targets[key]!)} $unit)';

  final rows = <pw.TableRow>[
    pw.TableRow(
      decoration: const pw.BoxDecoration(color: PdfColors.grey300),
      children: [
        for (final h in ['Date', 'Type', 'Workout', 'Time', 'Distance'])
          pw.Padding(
            padding: const pw.EdgeInsets.all(3),
            child: pw.Text(h, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
          ),
      ],
    ),
  ];
  for (final w in ws.take(70)) {
    final cat = categoryOf(w.type);
    final cells = [
      '${w.day.substring(8, 10)}.${w.day.substring(5, 7)}.',
      catLabel(cat),
      w.title.isEmpty ? '-' : w.title,
      fmtDur(w.minutes),
      (w.distanceM ?? 0) > 0 ? '${_n((w.distanceM ?? 0) / 1000, 1)} km' : '-',
    ];
    rows.add(pw.TableRow(children: [
      for (final c in cells)
        pw.Padding(padding: const pw.EdgeInsets.all(3), child: pw.Text(_s(c), style: const pw.TextStyle(fontSize: 9))),
    ]));
  }

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(34),
      build: (context) => [
        pw.Text('Monthly report',
            style: pw.TextStyle(fontSize: 11, color: PdfColors.grey700)),
        pw.Text('${_monthNames[month - 1]} $year',
            style: pw.TextStyle(fontSize: 26, fontWeight: pw.FontWeight.bold)),
        heading('Training'),
        kv('Workouts', '${ws.length}'),
        kv('Total time', fmtDur(totalMin)),
        if (runKm > 0) kv('Running', '${_n(runKm, 1)} km'),
        if (rideKm > 0) kv('Cycling', '${_n(rideKm, 1)} km'),
        if (gymSessions > 0)
          kv('Gym', '$gymSessions sessions, ${_n(gymSets)} sets, ${_n(gymVolume / 1000, 1)} t volume'),
        pw.SizedBox(height: 6),
        pw.Text('Training minutes per day', style: const pw.TextStyle(fontSize: 9)),
        bars(minutesPerDay, green, 'min'),
        heading('Food'),
        if (kcals.isEmpty)
          pw.Text('No food logged this month.', style: const pw.TextStyle(fontSize: 10))
        else ...[
          kv('Days logged', '${food.length} of $nDays'),
          kv('Calories per day (average)', '${_n(_avg(kcals))} kcal${targetText('calories', 'kcal')}'),
          if (prot.isNotEmpty) kv('Protein per day', '${_n(_avg(prot))} g${targetText('protein', 'g')}'),
          if (carbs.isNotEmpty) kv('Carbs per day', '${_n(_avg(carbs))} g${targetText('carbs', 'g')}'),
          if (fat.isNotEmpty) kv('Fat per day', '${_n(_avg(fat))} g${targetText('fat', 'g')}'),
          pw.SizedBox(height: 6),
          pw.Text('Calories per day', style: const pw.TextStyle(fontSize: 9)),
          bars(kcalPerDay, orange, 'kcal'),
        ],
        heading('Body'),
        if (weights.isEmpty)
          pw.Text('No weigh-ins this month.', style: const pw.TextStyle(fontSize: 10))
        else ...[
          kv('First weigh-in', '${_n(weights.first.kg, 1)} kg (${weights.first.day})'),
          kv('Last weigh-in', '${_n(weights.last.kg, 1)} kg (${weights.last.day})'),
          kv('Change', '${weights.last.kg - weights.first.kg >= 0 ? '+' : ''}${_n(weights.last.kg - weights.first.kg, 1)} kg'),
        ],
        if (sleep.isNotEmpty)
          kv('Sleep (average)', '${_n(_avg(sleep) ~/ 60 * 1.0)} h ${(_avg(sleep) % 60).round().toString().padLeft(2, '0')} min'),
        if (steps.isNotEmpty) kv('Steps per day (average)', _n(_avg(steps))),
        if (rhr.isNotEmpty) kv('Resting heart rate (average)', '${_n(_avg(rhr))} bpm'),
        heading('Workouts'),
        if (ws.isEmpty)
          pw.Text('No workouts this month.', style: const pw.TextStyle(fontSize: 10))
        else
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            columnWidths: {
              0: const pw.FixedColumnWidth(42),
              1: const pw.FixedColumnWidth(70),
              2: const pw.FlexColumnWidth(),
              3: const pw.FixedColumnWidth(55),
              4: const pw.FixedColumnWidth(60),
            },
            children: rows,
          ),
        if (ws.length > 70)
          pw.Text('Only the first 70 workouts are listed.', style: const pw.TextStyle(fontSize: 8)),
      ],
      footer: (context) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Macro Tracker   |   page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
      ),
    ),
  );

  final bytes = await doc.save();
  final dir = await BackupService.folder();
  final out = Directory(p.join(dir.path, 'reports'));
  if (!out.existsSync()) out.createSync(recursive: true);
  final path = p.join(out.path, 'report_$year-${month.toString().padLeft(2, '0')}.pdf');
  await File(path).writeAsBytes(bytes);
  return path;
}
