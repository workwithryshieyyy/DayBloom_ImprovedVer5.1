import 'package:flutter/material.dart';
import '../db.dart';
import '../logic.dart';
import '../theme.dart';
import '../undo.dart';
import '../validators.dart';
import '../widgets.dart';
import 'energy_screen.dart';
import 'task_form_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen(
      {super.key, required this.userId, this.onOpenProgress, this.onOpenCalendar, this.onOpenTasks, this.onOpenReview, this.onTaskSaved});
  final int userId;
  final VoidCallback? onOpenProgress;
  final VoidCallback? onOpenCalendar;
  final VoidCallback? onOpenTasks;
  final VoidCallback? onOpenReview;
  final ValueChanged<String>? onTaskSaved;
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  String _name = '';
  List<Map<String, Object?>> _tasks = [];
  String? _energy;
  int _streak = 0;
  TodayPlanProgress _plan = const TodayPlanProgress(0, 0);
  List<Activity> _blocks = [];
  Map<int, Map<String, Object?>> _checkins = {};
  List<int> _focusIds = [];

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
    final today = dateKey(DateTime.now());
    final user = await AppDb.instance.user(widget.userId);
    final tasks = await AppDb.instance.tasks(widget.userId);
    final day = await AppDb.instance.activitiesOn(widget.userId, today);
    final checkins = await AppDb.instance.checkinsOn(widget.userId, today);
    final energy = await AppDb.instance.energy(widget.userId, today);
    final historyStart = dateKey(DateTime.now().subtract(const Duration(days: 365)));
    final completedActivities = await AppDb.instance.completedActivitiesBetween(
        widget.userId, historyStart, today);
    final taskCompletions = await AppDb.instance.taskCompletionsBetween(
        widget.userId, historyStart, today);
    final adjustedLowDays = await AppDb.instance.lowEnergyAdjustedDates(
        widget.userId, historyStart, today);
    final rescueDates = await AppDb.instance.rescueDatesBetween(
        widget.userId, historyStart, today);
    final focus = await AppDb.instance.dailyFocus(widget.userId, today);
    if (!mounted) return;

    final winDates = <String>{
      for (final task in taskCompletions) task['date'] as String,
      for (final activity in completedActivities) activity['date'] as String,
      ...adjustedLowDays,
      ...rescueDates,
    };
    final plan = todayPlanProgress(
        date: today,
        tasks: tasks,
        activities: day,
        checkins: checkins);

    setState(() {
      _name = user['name'] as String;
      _tasks = tasks;
      _energy = energy;
      _streak = streak(winDates, DateTime.now());
      _plan = plan;
      _blocks = day;
      _checkins = checkins;
      _focusIds = [for (final f in focus) f['id'] as int];
    });
  }

  Future<void> _open([Map<String, Object?>? task]) async {
    final result = await Navigator.of(context).push<String>(MaterialPageRoute(
      builder: (_) => TaskFormScreen(
        userId: widget.userId,
        task: task,
      ),
    ));
    if (!mounted) return;
    _load();
    if (result != null) widget.onTaskSaved?.call(result);
  }

  Future<void> _go(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    _load();
  }

  Widget _row(IconData icon, String label, String value, Color color) => Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
                color: color.withAlpha(38), borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: color, size: 23),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: context.cs.onSurfaceVariant)),
                Text(value,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ],
      );

  Future<void> _toggleFocusDone(Map<String, Object?> task) async {
    final id = task['id'] as int;
    final wasDone = task['done'] == 1;
    final messenger = ScaffoldMessenger.of(context);
    await AppDb.instance.setTaskDone(id, !wasDone);
    notifyDataChanged();
    showUndo(
      messenger,
      wasDone ? 'Marked “${task['title']}” as not done' : 'Nice, “${task['title']}” is done.',
      () => AppDb.instance.setTaskDone(id, wasDone),
    );
  }

  Future<void> _chooseFocus() async {
    final today = dateKey(DateTime.now());
    final cs = context.cs;
    // Pending tasks for today, plus anything already chosen (even if done).
    final candidates =
        _tasks.where((t) => t['done'] == 0 || _focusIds.contains(t['id'])).toList();
    final selected = <int>[
      for (final id in _focusIds)
        if (candidates.any((t) => t['id'] == id)) id
    ];
    final result = await showModalBottomSheet<List<int>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Choose today’s focus',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text('Pick up to three. ${selected.length}/3 chosen.',
                    style: TextStyle(color: cs.onSurfaceVariant)),
                const SizedBox(height: 8),
                if (candidates.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text('You have no tasks for today yet. Add one with the + button first.',
                        style: TextStyle(color: cs.onSurfaceVariant)),
                  )
                else
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final t in candidates)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: selected.contains(t['id']),
                            onChanged: (selected.length >= 3 && !selected.contains(t['id']))
                                ? null
                                : (checked) => setSheetState(() {
                                      final id = t['id'] as int;
                                      if (checked == true) {
                                        if (selected.length < 3) selected.add(id);
                                      } else {
                                        selected.remove(id);
                                      }
                                    }),
                            title: Text(t['title'] as String,
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text('${t['list_name']} · ${t['priority']} priority'),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () => Navigator.pop(sheetContext, List<int>.from(selected)),
                  child: const Text('Save focus'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    await AppDb.instance.saveDailyFocus(widget.userId, today, result);
    notifyDataChanged();
  }

  Widget _focusCard() {
    final cs = context.cs;
    final focus = [
      for (final id in _focusIds) ..._tasks.where((t) => t['id'] == id)
    ];
    final doneCount = focus.where((t) => t['done'] == 1).length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.flag_rounded, color: cs.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Today’s focus',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                ),
                TextButton(
                  onPressed: _chooseFocus,
                  child: Text(focus.isEmpty ? 'Choose' : 'Edit'),
                ),
              ],
            ),
            if (focus.isEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 4),
                child: Text(
                  'Pick up to three things that matter most today. Everything else is a bonus.',
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              )
            else ...[
              for (final t in focus)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: t['done'] == 1,
                  onChanged: (_) => _toggleFocusDone(t),
                  title: Text(
                    t['title'] as String,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      decoration: t['done'] == 1 ? TextDecoration.lineThrough : null,
                      color: t['done'] == 1 ? cs.onSurfaceVariant : cs.onSurface,
                    ),
                  ),
                ),
              if (doneCount == focus.length)
                Padding(
                  padding: const EdgeInsets.only(top: 4, right: 8, bottom: 2),
                  child: Text('You did what mattered most today. That is enough.',
                      style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _nextCard() {
    final cs = context.cs;
    final now = DateTime.now();
    final today = dateKey(now);
    Activity? current;
    Activity? upcoming;
    for (final a in _blocks) {
      final status = blockStatus(a, today, now, _checkins[a.id]);
      if (status == 'Happening now' && current == null) current = a;
      if (status == 'Upcoming' && upcoming == null) upcoming = a;
    }
    final block = current ?? upcoming;
    final pending = _tasks.where((t) => t['done'] == 0).toList();
    String label;
    String title;
    String detail;
    IconData icon;
    VoidCallback? onTap;
    if (block != null) {
      label = current != null ? 'Happening now' : 'Up next';
      title = block.title;
      detail = block.timeRange;
      icon = current != null ? Icons.play_circle_rounded : Icons.schedule_rounded;
      onTap = widget.onOpenCalendar;
    } else if (pending.isNotEmpty) {
      final t = pending.first;
      label = 'Next task';
      title = t['title'] as String;
      detail = '${t['priority']} priority';
      icon = Icons.task_alt_rounded;
      onTap = () => _open(t);
    } else {
      label = 'What next?';
      title = 'You are all caught up';
      detail = 'Enjoy some rest, or add something new with the + button.';
      icon = Icons.celebration_rounded;
      onTap = null;
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: Icon(icon, color: cs.primary, size: 32),
        title: Text(label,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
        subtitle: Text('$title\n$detail',
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w800, color: cs.onSurface)),
        isThreeLine: true,
        trailing: onTap == null ? null : const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final today = dateKey(DateTime.now());
    final pending = _tasks.where((t) => t['done'] == 0).toList();
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 18
            ? 'Good afternoon'
            : 'Good evening';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [cs.primaryContainer, cs.secondaryContainer],
            ),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: cs.outlineVariant.withAlpha(150)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$greeting,',
                        style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w700)),
                    Text(_name,
                        style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: cs.onSurface)),
                    Text(MaterialLocalizations.of(context).formatFullDate(DateTime.now()),
                        style: TextStyle(color: cs.onSurfaceVariant)),
                    const SizedBox(height: 10),
                    Tag(_streak == 1 ? '1 day streak' : '$_streak day streak',
                        icon: Icons.local_fire_department_rounded,
                        color: _streak > 0 ? cs.primary : cs.onSurfaceVariant),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: cs.surface.withAlpha(175),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.local_florist_rounded, color: cs.primary, size: 34),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        GestureDetector(
          onTap: widget.onOpenProgress,
          child: BloomCard(done: _plan.done, pending: _plan.pending),
        ),
        _nextCard(),
        _focusCard(),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: widget.onOpenReview,
            icon: const Icon(Icons.nightlight_round),
            label: const Text('Review my day'),
          ),
        ),
        const SizedBox(height: 4),
        Card(
          color: cs.secondaryContainer,
          child: ListTile(
            leading: Icon(Icons.battery_charging_full_rounded, color: cs.secondary),
            title: Text(
              _energy == null ? 'How is your energy today?' : 'Today’s energy: $_energy',
              style: TextStyle(fontWeight: FontWeight.w900, color: cs.onSecondaryContainer),
            ),
            subtitle: Text(
              _energy == null ? 'A quick check-in helps shape a realistic day.' : 'Tap to update your check-in.',
              style: TextStyle(color: cs.onSecondaryContainer),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _go(EnergyScreen(userId: widget.userId)),
          ),
        ),
        const SizedBox(height: 8),
        const SectionTitle('Tasks to do', icon: Icons.checklist_rounded),
        if (pending.isEmpty)
          const EmptyState('Nothing pending. Enjoy your day!', icon: Icons.celebration_rounded),
        for (final t in pending.take(3))
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              leading: CategoryBadge(t['category'] as String),
              title: Text(t['title'] as String,
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(t['next_step'] != null
                  ? 'Start with: ${t['next_step']}'
                  : '${t['priority']} priority'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _open(t),
            ),
          ),
        if (pending.length > 3 && widget.onOpenTasks != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: widget.onOpenTasks,
              child: Text('See all ${pending.length} tasks'),
            ),
          ),
      ],
    );
  }
}
