import 'package:flutter/material.dart';
import '../db.dart';
import '../logic.dart';
import '../theme.dart';
import '../undo.dart';
import '../notifications.dart';
import '../validators.dart';
import '../widgets.dart';
import 'task_form_screen.dart';

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key, required this.userId, this.onTaskSaved, this.onSelectedListChanged});
  final int userId;
  final ValueChanged<String>? onTaskSaved;
  final ValueChanged<int?>? onSelectedListChanged;
  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  List<Map<String, Object?>> _tasks = [];
  List<Map<String, Object?>> _lists = [];
  int? _selectedListId;
  String _status = 'Pending';
  String _query = '';

  @override
  void initState() {
    super.initState();
    dataChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    dataChanged.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final results = await Future.wait([
      AppDb.instance.tasks(widget.userId, includeAll: true),
      AppDb.instance.taskLists(widget.userId),
    ]);
    if (!mounted) return;
    final loadedTasks = results[0] as List<Map<String, Object?>>;
    final loadedLists = results[1] as List<Map<String, Object?>>;
    final selectionExists = loadedLists.any((list) => list['id'] == _selectedListId);
    final nextSelectedId = selectionExists
        ? _selectedListId
        : (loadedLists.isNotEmpty ? loadedLists.first['id'] as int : null);
    setState(() {
      _tasks = loadedTasks;
      _lists = loadedLists;
      _selectedListId = nextSelectedId;
    });
    widget.onSelectedListChanged?.call(nextSelectedId);
  }

  Future<void> _open([Map<String, Object?>? task]) async {
    final result = await Navigator.of(context).push<String>(MaterialPageRoute(
      builder: (_) => TaskFormScreen(
        userId: widget.userId,
        task: task,
        initialListId: task == null ? _selectedListId : null,
      ),
    ));
    if (!mounted) return;
    _load();
    if (result != null) widget.onTaskSaved?.call(result);
  }

  bool _isOverdue(Map<String, Object?> t) {
    final deadline = t['deadline'] as String?;
    return t['done'] == 0 &&
        deadline != null &&
        deadline.compareTo(dateKey(DateTime.now())) < 0;
  }

  bool _matches(Map<String, Object?> t) {
    if (_selectedListId != null && t['list_id'] != _selectedListId) return false;
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty && !(t['title'] as String).toLowerCase().contains(q)) return false;
    if (_status == 'Pending') {
      final recurring = (t['repeat'] as String? ?? 'none') != 'none';
      return t['done'] == 0 &&
          (!recurring || taskOccursOn(t, dateKey(DateTime.now())));
    }
    if (_status == 'Overdue') return _isOverdue(t);
    if (_status == 'Done') return t['done'] == 1;
    return true;
  }

  String _durationLabel(int minutes) {
    final hours = minutes ~/ 60;
    final remainder = minutes % 60;
    if (hours == 0) return '$remainder min';
    if (remainder == 0) return '${hours}h';
    return '${hours}h ${remainder}m';
  }

  Future<void> _findTime(Map<String, Object?> t) async {
    final messenger = ScaffoldMessenger.of(context);
    final slot = await AppDb.instance.firstFreeSlot(widget.userId, t);
    if (slot == null) {
      messenger.showSnackBar(const SnackBar(content: Text('No free time found in the next 7 days.')));
      return;
    }
    await AppDb.instance.setTaskSchedule(t, slot.date, slot.start);
    final linked = await AppDb.instance.activitiesForTask(t['id'] as int);
    for (final activity in linked) {
      if (activity['reminder_enabled'] == 1) {
        await DayBloomNotifications.instance.scheduleBlock(
          id: activity['id'] as int, title: activity['title'] as String,
          date: activity['date'] as String, startMinute: activity['start_min'] as int,
          minutesBefore: activity['reminder_min'] as int? ?? 10,
          repeat: activity['repeat'] as String? ?? 'none',
          repeatDays: activity['repeat_days'] as String? ?? '');
      }
    }
    notifyDataChanged();
    final profile = await AppDb.instance.user(widget.userId);
    int toMinutes(String value) { final parts = value.split(':'); return int.parse(parts[0]) * 60 + int.parse(parts[1]); }
    final dayEnd = toMinutes(profile['sleep_time'] as String);
    final dayStart = toMinutes(profile['wake_time'] as String);
    if (isDayOverloaded(await AppDb.instance.activitiesOn(widget.userId, slot.date),
        dayStart, dayEnd > dayStart ? dayEnd : 1439) && mounted) {
      messenger.showSnackBar(const SnackBar(content: Text('Your day is looking quite full. You can still adjust your plan anytime.')));
    }
    final end = slot.start + (t['duration'] as int);
    showUndo(
      messenger,
      'Scheduled “${t['title']}” on ${slot.date}, ${clock(slot.start)} - ${clock(end > 1439 ? 1439 : end)}',
      () async {
        await AppDb.instance.setTaskSchedule(t, null, null);
        for (final activity in linked) {
          await DayBloomNotifications.instance.cancelBlock(activity['id'] as int);
        }
        notifyDataChanged();
      },
    );
  }

  Future<void> _addList() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Create a list'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 32,
          decoration: const InputDecoration(labelText: 'List name', hintText: 'e.g. University'),
          onSubmitted: (value) => Navigator.pop(c, value.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, controller.text.trim()), child: const Text('Create')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty) return;
    try {
      final id = await AppDb.instance.createTaskList(widget.userId, name);
      await _load();
      if (mounted) {
        setState(() => _selectedListId = id);
        widget.onSelectedListChanged?.call(id);
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('A list with that name already exists.')));
    }
  }

  Color _listColor(String? name, ColorScheme cs) {
    switch (name) {
      case 'lavender': return const Color(0xFFE9E2F7);
      case 'peach': return const Color(0xFFF9E2D8);
      case 'sage': return const Color(0xFFE1EDE4);
      case 'blue': return const Color(0xFFE0EAF5);
      case 'rose': return cs.secondaryContainer;
      default: return cs.secondaryContainer;
    }
  }

  IconData _listIcon(String? name) {
    switch (name) {
      case 'school': return Icons.school_outlined;
      case 'work': return Icons.work_outline_rounded;
      case 'heart': return Icons.favorite_border_rounded;
      case 'fitness': return Icons.fitness_center_rounded;
      case 'shopping': return Icons.shopping_bag_outlined;
      case 'checklist': return Icons.checklist_rounded;
      default: return Icons.checklist_rounded;
    }
  }

  Future<void> _editListAppearance(Map<String, Object?> list) async {
    const colors = ['rose', 'lavender', 'peach', 'sage', 'blue'];
    const icons = ['checklist', 'school', 'work', 'heart', 'fitness', 'shopping'];
    var color = (list['color'] as String?) ?? 'rose';
    var icon = (list['icon'] as String?) ?? 'checklist';
    final saved = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const Text('List appearance'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Color'),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [for (final value in colors)
            ChoiceChip(label: Text(value[0].toUpperCase() + value.substring(1)), selected: color == value,
              onSelected: (_) => setDialogState(() => color = value))]),
          const SizedBox(height: 14),
          const Text('Icon'),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [for (final value in icons)
            ChoiceChip(avatar: Icon(_listIcon(value), size: 17), label: Text(value), selected: icon == value,
              onSelected: (_) => setDialogState(() => icon = value))]),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save'))],
      ),
    ));
    if (saved == true) {
      await AppDb.instance.updateTaskList(list['id'] as int, {'color': color, 'icon': icon});
      await _load();
    }
  }

  Future<void> _moveList(Map<String, Object?> list, int direction) async {
    final ordered = List<Map<String, Object?>>.from(_lists);
    final index = ordered.indexWhere((item) => item['id'] == list['id']);
    final target = index + direction;
    if (index < 0 || target < 0 || target >= ordered.length) return;
    final item = ordered.removeAt(index);
    ordered.insert(target, item);
    await AppDb.instance.reorderTaskLists(widget.userId,
      ordered.map((item) => item['id'] as int).toList());
    await _load();
  }

  Future<void> _manageList(Map<String, Object?> list) async {
    final id = list['id'] as int;
    final currentName = list['name'] as String;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.palette_outlined), title: const Text('Change color and icon'), onTap: () => Navigator.pop(c, 'appearance')),
          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Rename list'), onTap: () => Navigator.pop(c, 'rename')),
          ListTile(leading: const Icon(Icons.arrow_upward_rounded), title: const Text('Move up'), onTap: () => Navigator.pop(c, 'up')),
          ListTile(leading: const Icon(Icons.arrow_downward_rounded), title: const Text('Move down'), onTap: () => Navigator.pop(c, 'down')),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Delete list'), subtitle: const Text('Choose where its tasks go'), onTap: () => Navigator.pop(c, 'delete')),
        ]),
      ),
    );
    if (choice == 'appearance') {
      await _editListAppearance(list);
    } else if (choice == 'up') {
      await _moveList(list, -1);
    } else if (choice == 'down') {
      await _moveList(list, 1);
    } else if (choice == 'rename') {
      final controller = TextEditingController(text: currentName);
      final name = await showDialog<String>(context: context, builder: (c) => AlertDialog(
        title: const Text('Rename list'),
        content: TextField(controller: controller, autofocus: true, maxLength: 32),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, controller.text.trim()), child: const Text('Save'))],
      ));
      controller.dispose();
      if (name != null && name.trim().isNotEmpty) {
        try { await AppDb.instance.renameTaskList(id, name); } catch (_) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('A list with that name already exists.')));
        }
      }
    } else if (choice == 'delete') {
      final destinations = _lists.where((item) => item['id'] != id).toList();
      if (destinations.isEmpty) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Create another list before deleting this one.')));
      } else {
        int destinationId = destinations.first['id'] as int;
        final confirm = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Delete this list?'),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Your tasks will be moved to the list you choose.'),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: destinationId,
                decoration: const InputDecoration(labelText: 'Move tasks to'),
                items: [for (final item in destinations) DropdownMenuItem(
                  value: item['id'] as int, child: Text(item['name'] as String))],
                onChanged: (value) { if (value != null) setDialogState(() => destinationId = value); },
              ),
            ]),
            actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete list'))],
          ),
        ));
        if (confirm == true) {
          final trashId = await AppDb.instance.deleteTaskList(widget.userId, id, destinationId);
          if (trashId != null) {
            showUndo(ScaffoldMessenger.of(context), 'Deleted list “$currentName”',
              () => AppDb.instance.restoreTrash(trashId));
          }
          if (_selectedListId == id) {
            _selectedListId = destinations.first['id'] as int;
            widget.onSelectedListChanged?.call(_selectedListId);
          }
        }
      }
    }
    await _load();
  }

  Widget _card(Map<String, Object?> t) {
    final cs = context.cs;
    final overdue = _isOverdue(t);
    final done = t['done'] == 1;
    final recurring = (t['repeat'] as String? ?? 'none') != 'none';
    final dueToday = !recurring || taskOccursOn(t, dateKey(DateTime.now()));
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(t),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(10)),
                child: Text(t['list_name'] as String? ?? 'No list', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: cs.onSecondaryContainer)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t['title'] as String,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: done ? cs.onSurfaceVariant : cs.onSurface,
                            decoration: done ? TextDecoration.lineThrough : null)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Tag(t['priority'] as String,
                            icon: priorityIcon(t['priority'] as String),
                            color: priorityColor(t['priority'] as String)),
                        Tag(_durationLabel(t['duration'] as int),
                            icon: Icons.timer_outlined, color: cs.onSurfaceVariant),
                        if ((t['tag'] as String?)?.isNotEmpty == true)
                          Tag(t['tag'] as String, icon: Icons.sell_outlined, color: cs.secondary),
                        if (recurring)
                          Tag((t['repeat'] == 'daily') ? 'Daily' : 'Weekly', icon: Icons.repeat_rounded, color: cs.secondary),
                        if (recurring && !dueToday)
                          const Tag('Not today', icon: Icons.event_busy_rounded),
                        if (t['deadline'] != null)
                          Tag(overdue ? 'Overdue ${t['deadline']}' : 'Due ${t['deadline']}',
                              icon: overdue
                                  ? Icons.error_outline_rounded
                                  : Icons.event_rounded,
                              color: overdue ? cs.error : cs.secondary),
                        if ((t['scheduled_count'] as int? ?? 0) > 0)
                          const Tag('Time blocked', icon: Icons.link_rounded),
                      ],
                    ),
                  ],
                ),
              ),
              if (!done && !recurring && (t['scheduled_count'] as int? ?? 0) == 0)
                IconButton(
                  tooltip: 'Find me a time',
                  icon: const Icon(Icons.event_available_rounded),
                  onPressed: () => _findTime(t),
                ),
              Checkbox(
                shape: const CircleBorder(),
                value: done,
                onChanged: dueToday ? (v) async {
                  final messenger = ScaffoldMessenger.of(context);
                  final id = t['id'] as int;
                  final nowDone = v ?? false;
                  await AppDb.instance.setTaskDone(id, nowDone);
                  _load();
                  showUndo(
                    messenger,
                    nowDone ? 'Marked “${t['title']}” as done' : 'Marked “${t['title']}” as not done',
                    () => AppDb.instance.setTaskDone(id, !nowDone),
                  );
                } : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _listSelector(Map<String, Object?> list) {
    final cs = context.cs;
    final selected = _selectedListId == list['id'];
    final color = _listColor(list['color'] as String?, cs);

    return GestureDetector(
      onLongPress: () => _manageList(list),
      child: Material(
        color: selected ? color : cs.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            final id = list['id'] as int;
            setState(() => _selectedListId = id);
            widget.onSelectedListChanged?.call(id);
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 54, maxWidth: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? cs.primary : cs.outlineVariant,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: selected ? cs.surface.withValues(alpha: 0.72) : color,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(_listIcon(list['icon'] as String?), size: 17, color: cs.onSurface),
              ),
              const SizedBox(width: 9),
              Flexible(
                child: Text(
                  list['name'] as String,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 5),
                Icon(Icons.check_rounded, size: 16, color: cs.onSurface),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _statusFilters() {
    final cs = context.cs;
    const options = [
      ('Pending', Icons.radio_button_unchecked_rounded),
      ('Overdue', Icons.warning_amber_rounded),
      ('Done', Icons.check_circle_outline_rounded),
      ('All', Icons.list_alt_rounded),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'TASK STATUS',
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w900,
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(children: [
            for (final option in options)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Material(
                    color: _status == option.$1 ? cs.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => setState(() => _status = option.$1),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(option.$2, size: 17,
                            color: _status == option.$1 ? cs.onPrimary : cs.onSurfaceVariant),
                          const SizedBox(height: 3),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(option.$1, style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: _status == option.$1 ? cs.onPrimary : cs.onSurfaceVariant,
                            )),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _groupHeader(String g, bool byPriority) {
    final cs = context.cs;
    if (byPriority) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 2),
        child: Row(
          children: [
            Icon(priorityIcon(g), size: 20, color: priorityColor(g)),
            const SizedBox(width: 8),
            Text('$g priority',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ],
        ),
      );
    }
    final style = categoryStyle[g]!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 2),
      child: Row(
        children: [
          Icon(style.icon, size: 20, color: context.isDark ? cs.primary : style.fg),
          const SizedBox(width: 8),
          Text(g, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = _tasks.where(_matches).toList();
    const byPriority = true;
    final groups = priorities;
    const key = 'priority';
    return Scaffold(
      appBar: AppBar(title: const Text('Tasks')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: 'Search tasks',
                prefixIcon: Icon(Icons.search_rounded),
                contentPadding: EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
            child: Row(
              children: [
                const Expanded(child: Text('My Lists', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                TextButton.icon(onPressed: _addList, icon: const Icon(Icons.add_rounded), label: const Text('New list')),
              ],
            ),
          ),
          SizedBox(
            height: 62,
            child: _lists.isEmpty
                ? const Center(child: Text('Create a list to get started.'))
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _lists.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 9),
                    itemBuilder: (context, index) => _listSelector(_lists[index]),
                  ),
          ),
          const SizedBox(height: 14),
          _statusFilters(),
          Expanded(
            child: shown.isEmpty
                ? const Center(child: EmptyState('No tasks here.', icon: Icons.inbox_rounded))
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                    children: [
                      for (final g in groups)
                        if (shown.any((t) => t[key] == g)) ...[
                          _groupHeader(g, byPriority),
                          for (final t in shown.where((t) => t[key] == g)) _card(t),
                        ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
