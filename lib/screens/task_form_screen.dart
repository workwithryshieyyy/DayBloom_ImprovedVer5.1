
import 'package:flutter/material.dart';
import '../db.dart';
import '../theme.dart';
import '../undo.dart';
import '../notifications.dart';
import '../logic.dart';
import '../validators.dart';

const categories = ['School', 'Work', 'Personal', 'Fitness', 'Self-care', 'Other'];
const priorities = ['High', 'Medium', 'Low'];

class TaskFormScreen extends StatefulWidget {
  const TaskFormScreen({super.key, required this.userId, this.task});
  final int userId;
  final Map<String, Object?>? task;
  @override
  State<TaskFormScreen> createState() => _TaskFormScreenState();
}

class _TaskFormScreenState extends State<TaskFormScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _durationHours = TextEditingController(text: '0');
  final _durationMinutes = TextEditingController(text: '30');
  final _step = TextEditingController();
  bool _saving = false;
  int? _id;
  String _category = categories.first;
  String _priority = 'Medium';
  String _repeat = 'none';
  Set<int> _repeatDays = {};
  static const _weekdayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  String? _deadline;
  String? _scheduledDate;
  int? _scheduledStart;
  List<Map<String, Object?>> _steps = [];
  List<Map<String, Object?>> _lists = [];
  int? _listId;
  bool _deadlineReminder = false;
  int _reminderDaysBefore = 0;
  TimeOfDay _deadlineReminderTime = const TimeOfDay(hour: 9, minute: 0);

  @override
  void initState() {
    super.initState();
    _loadLists();
    final t = widget.task;
    if (t == null) return;
    _id = t['id'] as int;
    _title.text = t['title'] as String;
    _description.text = (t['description'] as String?) ?? '';
    _deadlineReminder = t['reminder_enabled'] == 1;
    _reminderDaysBefore = (t['reminder_days_before'] as int?) ?? 0;
    final reminderParts = ((t['reminder_time'] as String?) ?? '09:00').split(':');
    _deadlineReminderTime = TimeOfDay(hour: int.parse(reminderParts[0]), minute: int.parse(reminderParts[1]));
    final duration = t['duration'] as int;
    _durationHours.text = '${duration ~/ 60}';
    _durationMinutes.text = '${duration % 60}';
    _category = t['category'] as String;
    _listId = t['list_id'] as int?;
    _priority = t['priority'] as String;
    _deadline = t['deadline'] as String?;
    _scheduledDate = t['scheduled_date'] as String?;
    _scheduledStart = t['scheduled_start'] as int?;
    _repeat = (t['repeat'] as String?) ?? 'none';
    final rawDays = (t['repeat_days'] as String?) ?? '';
    _repeatDays = rawDays.isEmpty
        ? (_repeat == 'weekly' ? {DateTime.tryParse((t['repeat_start'] as String?) ?? '')?.weekday ?? DateTime.now().weekday} : {})
        : rawDays.split(',').map(int.parse).toSet();
    _loadSteps();
  }

  Future<void> _loadLists() async {
    final lists = await AppDb.instance.taskLists(widget.userId);
    if (!mounted) return;
    setState(() {
      _lists = lists;
      _listId ??= lists.isNotEmpty ? lists.first['id'] as int : null;
    });
  }

  @override
  void dispose() {
    for (final c in [_title, _description, _durationHours, _durationMinutes, _step]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadSteps() async {
    final steps = await AppDb.instance.subtasks(_id!);
    if (mounted) setState(() => _steps = steps);
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _pickDeadline() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = _deadline == null ? today : DateTime.parse(_deadline!);
    final picked = await showDatePicker(
      context: context,
      initialDate: current.isBefore(today) ? today : current,
      firstDate: today,
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null && mounted) setState(() => _deadline = dateKey(picked));
  }

  Future<void> _pickScheduledDate() async {
    final now = DateTime.now();
    final initial = _scheduledDate == null ? now : DateTime.parse(_scheduledDate!);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(DateTime(now.year, now.month, now.day))
          ? DateTime(now.year, now.month, now.day) : initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null && mounted) setState(() => _scheduledDate = dateKey(picked));
  }

  Future<void> _pickScheduledTime() async {
    final current = _scheduledStart ?? (9 * 60);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (picked != null && mounted) {
      setState(() => _scheduledStart = picked.hour * 60 + picked.minute);
    }
  }

  String _clock(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  Future<void> _save() async {
    if (_saving) return;

    if (_lists.isEmpty) {
      _lists = await AppDb.instance.taskLists(widget.userId);
    }
    if (_listId == null && _lists.isNotEmpty) {
      _listId = _lists.first['id'] as int;
    }
    if (_listId == null) {
      _message('Create a list before adding a task.');
      return;
    }
    if (!_form.currentState!.validate()) return;
    if (_scheduledDate != null && _scheduledStart == null) {
      _message('Choose a start time or remove the calendar date.');
      return;
    }

    final hours = int.tryParse(_durationHours.text.trim()) ?? 0;
    final minutes = int.tryParse(_durationMinutes.text.trim()) ?? 0;
    final durationMinutes = hours * 60 + minutes;
    if (hours < 0 || minutes < 0 || durationMinutes <= 0 || minutes > 59) {
      _message('Enter a valid duration (hours and 0–59 minutes).');
      return;
    }
    if (_scheduledStart != null && _scheduledStart! + durationMinutes > 1439) {
      _message('This duration would run past midnight. Choose an earlier start time or shorter duration.');
      return;
    }

    setState(() => _saving = true);
    final isNew = _id == null;
    try {
      final linkedBefore = _id == null
          ? <Map<String, Object?>>[]
          : await AppDb.instance.activitiesForTask(_id!);
      final selectedList = _lists.firstWhere(
        (list) => list['id'] == _listId,
        orElse: () => {'name': _category},
      );

      final id = await AppDb.instance.saveTask(_id, {
        'user_id': widget.userId,
        'title': _title.text.trim(),
        'description': _description.text.trim(),
        'category': selectedList['name'] as String,
        'list_id': _listId,
        'priority': _priority,
        'deadline': _deadline,
        'duration': durationMinutes,
        'repeat': _repeat,
        'repeat_days': _repeat == 'weekly'
            ? (_repeatDays.isEmpty
                ? DateTime.now().weekday.toString()
                : (_repeatDays.toList()..sort()).join(','))
            : '',
        'repeat_start': _id == null
            ? (_scheduledDate ?? dateKey(DateTime.now()))
            : (widget.task?['repeat_start'] as String? ??
                (_scheduledDate ?? dateKey(DateTime.now()))),
        'scheduled_date': _scheduledDate,
        'scheduled_start': _scheduledDate == null ? null : _scheduledStart,
        'tag': null,
        'reminder_enabled': _deadlineReminder && _deadline != null ? 1 : 0,
        'reminder_days_before': _reminderDaysBefore,
        'reminder_time': '${_deadlineReminderTime.hour.toString().padLeft(2, '0')}:${_deadlineReminderTime.minute.toString().padLeft(2, '0')}',
      });

      if (!mounted) return;

      try {
        var notificationsAllowed = false;
        if (_deadlineReminder && _deadline != null) {
          notificationsAllowed = await DayBloomNotifications.instance.requestPermission();
          if (notificationsAllowed) {
            await DayBloomNotifications.instance.scheduleDeadline(
              id: id,
              title: _title.text.trim(),
              deadline: _deadline!,
              time: '${_deadlineReminderTime.hour.toString().padLeft(2, '0')}:${_deadlineReminderTime.minute.toString().padLeft(2, '0')}',
              daysBefore: _reminderDaysBefore,
            );
          }
        } else {
          await DayBloomNotifications.instance.cancelTask(id);
        }

        final linkedActivities = await AppDb.instance.activitiesForTask(id);
        final linkedIds = linkedActivities
            .map((activity) => activity['id'] as int)
            .toSet();
        for (final previous in linkedBefore) {
          final previousId = previous['id'] as int;
          if (!linkedIds.contains(previousId)) {
            await DayBloomNotifications.instance.cancelBlock(previousId);
          }
        }
        if (!notificationsAllowed &&
            linkedActivities.any((activity) => activity['reminder_enabled'] == 1)) {
          notificationsAllowed = await DayBloomNotifications.instance.requestPermission();
        }
        for (final activity in linkedActivities) {
          final blockId = activity['id'] as int;
          if (activity['reminder_enabled'] == 1 && notificationsAllowed) {
            await DayBloomNotifications.instance.scheduleBlock(
              id: blockId,
              title: activity['title'] as String,
              date: activity['date'] as String,
              startMinute: activity['start_min'] as int,
              minutesBefore: activity['reminder_min'] as int? ?? 10,
              repeat: activity['repeat'] as String? ?? 'none',
              repeatDays: activity['repeat_days'] as String? ?? '',
            );
          } else {
            await DayBloomNotifications.instance.cancelBlock(blockId);
          }
        }
      } catch (_) {
        // Saving the task must not depend on notification scheduling.
      }

      if (_scheduledDate != null) {
        try {
          final profile = await AppDb.instance.user(widget.userId);
          int toMinutes(String value) {
            final parts = value.split(':');
            return int.parse(parts[0]) * 60 + int.parse(parts[1]);
          }
          final dayStart = toMinutes(profile['wake_time'] as String);
          final dayEnd = toMinutes(profile['sleep_time'] as String);
          final planned = await AppDb.instance.activitiesOn(widget.userId, _scheduledDate!);
          if (isDayOverloaded(planned, dayStart, dayEnd > dayStart ? dayEnd : 1439) && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Your day is looking quite full. You can still adjust your plan anytime.')),
            );
          }
        } catch (_) {
          // Overload guidance must not block a saved task.
        }
      }

      if (!mounted) return;
      notifyDataChanged();
      Navigator.of(context).pop(isNew ? 'created' : 'updated');
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _message('Could not save your task. Please try again.');
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this task?'),
        content: const Text('You can restore it from Recently deleted for 30 days.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    final messenger = ScaffoldMessenger.of(context);
    final title = _title.text.trim();
    final taskId = _id!;
    final linkedActivities = await AppDb.instance.activitiesForTask(taskId);
    final taskReminder = widget.task == null
        ? <String, Object?>{
            'deadline': _deadline,
            'reminder_enabled': _deadlineReminder ? 1 : 0,
            'reminder_time': '${_deadlineReminderTime.hour.toString().padLeft(2, '0')}:${_deadlineReminderTime.minute.toString().padLeft(2, '0')}',
            'reminder_days_before': _reminderDaysBefore,
          }
        : Map<String, Object?>.from(widget.task!);
    final trashId = await AppDb.instance.trashTask(taskId);
    await DayBloomNotifications.instance.cancelTask(taskId);
    for (final activity in linkedActivities) {
      await DayBloomNotifications.instance.cancelBlock(activity['id'] as int);
    }
    notifyDataChanged();
    if (mounted) Navigator.pop(context);
    showUndo(messenger, 'Deleted “$title”', () async {
      await AppDb.instance.restoreTrash(trashId);
      if (taskReminder['deadline'] != null && taskReminder['reminder_enabled'] == 1) {
        await DayBloomNotifications.instance.scheduleDeadline(
          id: taskId, title: title, deadline: taskReminder['deadline'] as String,
          time: taskReminder['reminder_time'] as String? ?? '09:00',
          daysBefore: taskReminder['reminder_days_before'] as int? ?? 0);
      }
      for (final activity in linkedActivities) {
        if (activity['reminder_enabled'] == 1) {
          await DayBloomNotifications.instance.scheduleBlock(
            id: activity['id'] as int, title: activity['title'] as String,
            date: activity['date'] as String, startMinute: activity['start_min'] as int,
            minutesBefore: activity['reminder_min'] as int? ?? 10,
            repeat: activity['repeat'] as String? ?? 'none',
            repeatDays: activity['repeat_days'] as String? ?? '');
        }
      }
    });
  }

  Future<void> _addStep() async {
    final text = _step.text.trim();
    if (text.isEmpty) {
      _message('Step name is required.');
      return;
    }
    await AppDb.instance.addSubtask(_id!, text);
    _step.clear();
    _loadSteps();
  }

  Future<void> _addStarterSteps() async {
    for (final text in ['Prepare what I need', 'Work on it for 25 minutes', 'Check and finish']) {
      await AppDb.instance.addSubtask(_id!, text);
    }
    _loadSteps();
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 20);
    return Scaffold(
      appBar: AppBar(
        title: Text(_id == null ? 'New task' : 'Task details'),
        actions: [
          if (_id != null)
            IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: Form(
        key: _form,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            18,
            22,
            18,
            MediaQuery.of(context).viewInsets.bottom + 36,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _title,
                validator: validateTitle,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              gap,
              TextFormField(
                controller: _description,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Description (optional)'),
              ),
              gap,
              DropdownButtonFormField<int>(
                key: ValueKey(_listId),
                initialValue: _lists.any((list) => list['id'] == _listId) ? _listId : null,
                decoration: const InputDecoration(labelText: 'List'),
                items: [
                  for (final list in _lists)
                    DropdownMenuItem<int>(
                      value: list['id'] as int,
                      child: Text(list['name'] as String),
                    ),
                ],
                onChanged: (value) => setState(() => _listId = value),
              ),
              gap,
              DropdownButtonFormField<String>(
                initialValue: _priority,
                decoration: const InputDecoration(labelText: 'Priority'),
                items: [
                  for (final p in priorities)
                    DropdownMenuItem(value: p, child: Text(p)),
                ],
                onChanged: (v) => setState(() => _priority = v!),
              ),
              gap,
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _durationHours,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Hours', suffixText: 'hr'),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: TextFormField(
                      controller: _durationMinutes,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Minutes', suffixText: 'min'),
                    ),
                  ),
                ],
              ),
              gap,
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Add to Calendar',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Choose a date and start time. DayBloom will create and keep the time block in sync automatically.',
                        style: TextStyle(
                          color: context.cs.onSurfaceVariant,
                          fontSize: 13,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _pickScheduledDate,
                              icon: const Icon(Icons.calendar_month_rounded),
                              label: Text(_scheduledDate ?? 'Choose date'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _scheduledDate == null ? null : _pickScheduledTime,
                              icon: const Icon(Icons.schedule_rounded),
                              label: Text(
                                _scheduledStart == null ? 'Choose time' : _clock(_scheduledStart!),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_scheduledDate != null) ...[
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () => setState(() {
                              _scheduledDate = null;
                              _scheduledStart = null;
                            }),
                            icon: const Icon(Icons.close_rounded, size: 16),
                            label: const Text('Remove schedule'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              gap,
              DropdownButtonFormField<String>(
                initialValue: _repeat,
                decoration: const InputDecoration(labelText: 'Repeat task'),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('Does not repeat')),
                  DropdownMenuItem(value: 'daily', child: Text('Every day')),
                  DropdownMenuItem(value: 'weekly', child: Text('Choose days of the week')),
                ],
                onChanged: (v) => setState(() {
                  _repeat = v!;
                  if (_repeat == 'weekly' && _repeatDays.isEmpty) {
                    _repeatDays = {DateTime.now().weekday};
                  }
                }),
              ),
              if (_repeat == 'weekly') ...[
                const SizedBox(height: 18),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Repeat on', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 9,
                  runSpacing: 10,
                  children: [
                    for (var i = 0; i < 7; i++)
                      FilterChip(
                        label: Text(_weekdayLabels[i]),
                        selected: _repeatDays.contains(i + 1),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            _repeatDays.add(i + 1);
                          } else if (_repeatDays.length > 1) {
                            _repeatDays.remove(i + 1);
                          }
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Select one or more weekdays.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              gap,
              OutlinedButton.icon(
                onPressed: _pickDeadline,
                icon: const Icon(Icons.event),
                label: Text(_deadline == null ? 'Set deadline (optional)' : 'Due $_deadline'),
              ),
              if (_deadline != null) ...[
                const SizedBox(height: 12),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Remind me about this deadline'),
                  subtitle: const Text('Default reminder time is 9:00 AM.'),
                  value: _deadlineReminder,
                  onChanged: (value) => setState(() => _deadlineReminder = value),
                ),
                if (_deadlineReminder) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: _reminderDaysBefore,
                    decoration: const InputDecoration(labelText: 'When should I remind you?'),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('On the deadline day')),
                      DropdownMenuItem(value: 1, child: Text('The day before')),
                    ],
                    onChanged: (value) => setState(() => _reminderDaysBefore = value ?? 0),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: _deadlineReminderTime,
                        );
                        if (picked != null && mounted) {
                          setState(() => _deadlineReminderTime = picked);
                        }
                      },
                      icon: const Icon(Icons.schedule_rounded),
                      label: Text('Reminder at ${_deadlineReminderTime.format(context)}'),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 30),
              SizedBox(
                height: 58,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(_id == null ? 'Save task' : 'Save changes'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
