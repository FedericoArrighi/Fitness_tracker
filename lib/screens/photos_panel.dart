import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../db.dart';
import '../photo_tools.dart';

const _poses = {'front': 'Front', 'side': 'Side', 'back': 'Back', 'other': 'Other'};

/// One progress photo: the details and the little preview. The picture itself
/// is loaded when you open it.
class _Photo {
  final String id;
  final String day; // YYYY-MM-DD
  final String pose;
  final String note;
  final Uint8List thumb;
  const _Photo(this.id, this.day, this.pose, this.note, this.thumb);
}

String _dmy(String day) {
  final p = day.split('-');
  return p.length == 3 ? '${p[2]}.${p[1]}.${p[0]}' : day;
}

/// The full picture of a photo (saved apart from the details, so the list
/// stays light).
Uint8List? _fullPicture(String id) {
  final item = AppDb.instance.loadItem('$id:img');
  final b64 = item?.data['img'];
  if (b64 is! String) return null;
  try {
    return base64Decode(b64);
  } catch (_) {
    return null;
  }
}

/// Progress photos: add, look at, compare. They are made smaller and kept in
/// the database, so they are in your backups and sync to your other devices.
class PhotosPanel extends StatefulWidget {
  final int reloadToken;
  const PhotosPanel({super.key, this.reloadToken = 0});

  @override
  State<PhotosPanel> createState() => _PhotosPanelState();
}

class _PhotosPanelState extends State<PhotosPanel> {
  List<_Photo> _photos = [];
  String? _filter; // a key of _poses, or null for all
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PhotosPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadToken != widget.reloadToken) _load();
  }

  void _load() {
    final out = <_Photo>[];
    for (final i in AppDb.instance.loadItems('progress_photo')) {
      final thumb = i.data['thumb'];
      if (thumb is! String) continue;
      try {
        out.add(_Photo(
          i.id,
          (i.data['day'] ?? '').toString(),
          (i.data['pose'] ?? 'other').toString(),
          (i.data['note'] ?? '').toString(),
          base64Decode(thumb),
        ));
      } catch (_) {}
    }
    out.sort((a, b) => b.day.compareTo(a.day));
    setState(() => _photos = out);
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Choose a picture, ask for date, view and note, make it smaller, save.
  Future<void> _add() async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty || !mounted) return;
    final bytes = await files.first.readAsBytes();
    if (!mounted) return;

    var day = DateTime.now();
    var pose = 'front';
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setS) => AlertDialog(
          title: const Text('New progress photo'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.calendar_today, size: 16),
                    label: Text(_dmy(dayKey(day))),
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: day,
                        firstDate: DateTime(2015),
                        lastDate: DateTime(2100),
                      );
                      if (d != null) setS(() => day = d);
                    },
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final e in _poses.entries)
                        ChoiceChip(
                          label: Text(e.value),
                          selected: pose == e.key,
                          onSelected: (_) => setS(() => pose = e.key),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: note,
                    decoration: const InputDecoration(
                      labelText: 'Note (optional)',
                      hintText: 'for example weight, week of the diet...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Save')),
          ],
        ),
      ),
    );
    final noteText = note.text.trim();
    Future.delayed(const Duration(seconds: 1), note.dispose);
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    final r = await resizePhoto(bytes);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r == null) {
      _snack('This picture could not be read. Use a JPEG or PNG file.');
      return;
    }
    final id = newId();
    // the picture first, the details last: a photo only shows when it is complete
    AppDb.instance.saveItem('progress_photo_img', '$id:img', {'img': base64Encode(r.full)});
    AppDb.instance.saveItem('progress_photo', id, {
      'day': dayKey(day),
      'pose': pose,
      'note': noteText,
      'thumb': base64Encode(r.thumb),
    });
    _load();
  }

  Future<void> _open(_Photo p) async {
    final removed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => _PhotoScreen(photo: p, all: _photos)),
    );
    if (!mounted) return;
    if (removed == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final p in _photos)
        if (_filter == null || p.pose == _filter) p
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Progress photos',
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                FilledButton.icon(
                  onPressed: _busy ? null : _add,
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: const Text('Add photo'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
                'Same light, same pose and the same time of day make the best '
                'comparison. Pictures are made smaller, kept in the app and '
                'synced with your other devices.',
                style: TextStyle(fontSize: 12)),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: LinearProgressIndicator(),
              ),
            if (_photos.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('All'),
                    selected: _filter == null,
                    onSelected: (_) => setState(() => _filter = null),
                  ),
                  for (final e in _poses.entries)
                    ChoiceChip(
                      label: Text(e.value),
                      selected: _filter == e.key,
                      onSelected: (v) => setState(() => _filter = v ? e.key : null),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in shown.take(60)) _tile(p),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tile(_Photo p) {
    return InkWell(
      onTap: () => _open(p),
      child: SizedBox(
        width: 110,
        child: Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 110,
                height: 146,
                child: Image.memory(p.thumb, fit: BoxFit.cover, gaplessPlayback: true),
              ),
            ),
            const SizedBox(height: 2),
            Text('${_dmy(p.day)}\n${_poses[p.pose] ?? p.pose}',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

/// One photo in full size, with delete and "compare with another photo".
class _PhotoScreen extends StatefulWidget {
  final _Photo photo;
  final List<_Photo> all;
  const _PhotoScreen({required this.photo, required this.all});

  @override
  State<_PhotoScreen> createState() => _PhotoScreenState();
}

class _PhotoScreenState extends State<_PhotoScreen> {
  late final Uint8List? _bytes = _fullPicture(widget.photo.id);

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this photo?'),
        content: Text('${_dmy(widget.photo.day)}, ${_poses[widget.photo.pose] ?? ''}'),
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
    AppDb.instance.deleteItem(widget.photo.id);
    AppDb.instance.deleteItem('${widget.photo.id}:img');
    Navigator.pop(context, true);
  }

  Future<void> _compare() async {
    // the photos of the same view first
    final others = [
      for (final p in widget.all)
        if (p.id != widget.photo.id) p
    ]..sort((a, b) {
        final sa = a.pose == widget.photo.pose ? 0 : 1;
        final sb = b.pose == widget.photo.pose ? 0 : 1;
        if (sa != sb) return sa.compareTo(sb);
        return b.day.compareTo(a.day);
      });
    if (others.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Add a second photo first.')));
      return;
    }
    final other = await showDialog<_Photo>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Compare with...'),
        children: [
          SizedBox(
            width: 380,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in others.take(40))
                    InkWell(
                      onTap: () => Navigator.pop(context, p),
                      child: SizedBox(
                        width: 80,
                        child: Column(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: SizedBox(
                                width: 80,
                                height: 106,
                                child: Image.memory(p.thumb, fit: BoxFit.cover),
                              ),
                            ),
                            Text('${_dmy(p.day)}\n${_poses[p.pose] ?? p.pose}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 10)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    if (other == null || !mounted) return;
    // the older one on the left
    final a = widget.photo.day.compareTo(other.day) <= 0 ? widget.photo : other;
    final b = identical(a, widget.photo) ? other : widget.photo;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _CompareScreen(left: a, right: b)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.photo;
    final bytes = _bytes;
    return Scaffold(
      appBar: AppBar(
        title: Text('${_dmy(p.day)}  ${_poses[p.pose] ?? ''}'),
        actions: [
          IconButton(
              tooltip: 'Compare with another photo',
              icon: const Icon(Icons.compare),
              onPressed: _compare),
          IconButton(
              tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: bytes == null
                ? const Center(child: Text('The picture is not on this device yet.\nSync first.'))
                : InteractiveViewer(child: Center(child: Image.memory(bytes))),
          ),
          if (p.note.isNotEmpty)
            Padding(padding: const EdgeInsets.all(12), child: Text(p.note)),
        ],
      ),
    );
  }
}

/// Two photos side by side, the older on the left.
class _CompareScreen extends StatelessWidget {
  final _Photo left;
  final _Photo right;
  const _CompareScreen({required this.left, required this.right});

  Widget _side(BuildContext context, _Photo p) {
    final bytes = _fullPicture(p.id);
    return Expanded(
      child: Column(
        children: [
          Expanded(
            child: bytes == null
                ? const Center(child: Text('Not on this device yet'))
                : InteractiveViewer(child: Center(child: Image.memory(bytes))),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text('${_dmy(p.day)}  ${_poses[p.pose] ?? ''}',
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = DateTime.tryParse(left.day);
    final b = DateTime.tryParse(right.day);
    final days = (a != null && b != null) ? b.difference(a).inDays : null;
    return Scaffold(
      appBar: AppBar(title: Text(days == null ? 'Compare' : 'Compare: $days days apart')),
      body: Row(
        children: [
          _side(context, left),
          const VerticalDivider(width: 1),
          _side(context, right),
        ],
      ),
    );
  }
}
