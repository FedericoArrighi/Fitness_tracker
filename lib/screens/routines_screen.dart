import 'package:flutter/material.dart';
import '../db.dart';
import '../routines.dart';
import '../widgets.dart' show EmptyState;
import 'gym_workout_screen.dart';

/// Starts a routine in the gym logger. Returns true if a workout was saved.
Future<bool> startRoutine(BuildContext context, UserItem r) async {
  if ((AppDb.instance.getSetting('gym_draft') ?? '').isNotEmpty) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start this routine?'),
        content: const Text(
            'A workout is in progress. Starting a routine replaces it. '
            '(To keep it, go back and resume it first.)'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Replace')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return false;
  }
  final saved = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      builder: (_) => GymWorkoutScreen(template: routineToWorkout(r), routineId: r.id),
    ),
  );
  return saved == true;
}

/// Your saved routines: start, rename or delete.
class RoutinesScreen extends StatefulWidget {
  const RoutinesScreen({super.key});

  @override
  State<RoutinesScreen> createState() => _RoutinesScreenState();
}

class _RoutinesScreenState extends State<RoutinesScreen> {
  List<UserItem> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => setState(() => _items = AppDb.instance.loadItems('gym_template'));

  Future<void> _rename(UserItem r) async {
    final c = TextEditingController(text: (r.data['name'] ?? '').toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename routine'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );
    final name = c.text.trim();
    if (ok != true || name.isEmpty) return;
    AppDb.instance.saveItem('gym_template', r.id, {...r.data, 'name': name});
    _load();
  }

  Future<void> _delete(UserItem r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this routine?'),
        content: Text('"${r.data['name']}" will be removed. Workouts you did with it stay.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    AppDb.instance.deleteItem(r.id);
    _load();
  }

  /// Puts a routine into a folder (or takes it out of one).
  Future<void> _moveToFolder(UserItem r) async {
    final folders = <String>{
      for (final i in _items)
        if (routineFolder(i).isNotEmpty) routineFolder(i)
    }.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final current = routineFolder(r);
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Move to folder'),
        children: [
          for (final f in folders)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'f:$f'),
              child: Row(
                children: [
                  Icon(f == current ? Icons.folder : Icons.folder_outlined, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(f)),
                ],
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'new'),
            child: const Row(
              children: [
                Icon(Icons.create_new_folder_outlined, size: 20),
                SizedBox(width: 10),
                Text('New folder...'),
              ],
            ),
          ),
          if (current.isNotEmpty)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'none'),
              child: const Row(
                children: [
                  Icon(Icons.folder_off_outlined, size: 20),
                  SizedBox(width: 10),
                  Text('No folder'),
                ],
              ),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    String folder;
    if (choice == 'new') {
      final c = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('New folder'),
          content: TextField(
            controller: c,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Folder name',
              hintText: 'Push / Pull / Legs, Upper / Lower, ...',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Create')),
          ],
        ),
      );
      folder = c.text.trim();
      if (ok != true || folder.isEmpty) return;
    } else if (choice == 'none') {
      folder = '';
    } else {
      folder = choice.substring(2);
    }
    final data = <String, dynamic>{...r.data};
    if (folder.isEmpty) {
      data.remove('folder');
    } else {
      data['folder'] = folder;
    }
    AppDb.instance.saveItem('gym_template', r.id, data);
    _load();
  }

  Widget _card(UserItem r) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.playlist_play),
        title: Text((r.data['name'] ?? '').toString()),
        subtitle: Text(_summary(r)),
        onTap: () async {
          if (await startRoutine(context, r) && mounted) _load();
        },
        trailing: PopupMenuButton<String>(
          onSelected: (v) {
            if (v == 'rename') _rename(r);
            if (v == 'folder') _moveToFolder(r);
            if (v == 'delete') _delete(r);
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'rename', child: Text('Rename')),
            PopupMenuItem(value: 'folder', child: Text('Move to folder')),
            PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final folders = <String>{
      for (final r in _items)
        if (routineFolder(r).isNotEmpty) routineFolder(r)
    }.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final loose = [
      for (final r in _items)
        if (routineFolder(r).isEmpty) r
    ];
    final children = <Widget>[];
    for (final f in folders) {
      final inside = [
        for (final r in _items)
          if (routineFolder(r) == f) r
      ];
      children.add(
        Card(
          child: ExpansionTile(
            key: ValueKey('folder:$f'),
            initiallyExpanded: true,
            leading: const Icon(Icons.folder_outlined),
            title: Text('$f  (${inside.length})'),
            childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            children: [for (final r in inside) _card(r)],
          ),
        ),
      );
    }
    if (folders.isNotEmpty && loose.isNotEmpty) {
      children.add(const Padding(
        padding: EdgeInsets.fromLTRB(4, 12, 4, 4),
        child: Text('Other routines', style: TextStyle(fontWeight: FontWeight.w600)),
      ));
    }
    for (final r in loose) {
      children.add(_card(r));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Routines')),
      body: _items.isEmpty
          ? const EmptyState(
              icon: Icons.playlist_add_check,
              title: 'No routines yet',
              hint: 'In the gym logger, tap the menu at the top and choose '
                  '"Save as routine", or open a finished workout and tap the routine button.',
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: children,
            ),
    );
  }

  String _summary(UserItem r) {
    final exs = routineExercisesOf(r);
    var sets = 0;
    for (final e in exs) {
      for (final s in ((e['sets'] as List?) ?? const [])) {
        if ((s as Map)['type'] != 'warmup') sets++;
      }
    }
    final names = exs.map((e) => e['name']).take(3).join(', ');
    return '${exs.length} exercises, $sets sets\n$names${exs.length > 3 ? ', ...' : ''}';
  }
}
