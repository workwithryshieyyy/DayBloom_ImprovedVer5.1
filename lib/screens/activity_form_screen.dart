import 'package:flutter/material.dart';
import '../db.dart';
import '../logic.dart';
import '../undo.dart';
import '../notifications.dart';
import '../validators.dart';

class ActivityFormScreen extends StatefulWidget {
  const ActivityFormScreen(
      {super.key,
      required this.userId,
      required this.date,
      this.activity,
      this.copyFrom,
      this.initialTitle,
      this.initialCategory,
      this.initialStart,
      this.initialLength,
      this.linkedTaskId});
  final int userId;
  final String date;
  final Activity? activity;
  final Activity? copyFrom;
  final String? initialTitle;
  final String? initialCategory;
  final int? initialStart;
  final int? initialLength;
  final int? linkedTaskId;
  @override
  State<ActivityFormScreen> createState() => _ActivityFormScreenState();
}

class _ActivityFormScreenState extends State<ActivityFormScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _alternative = TextEditingController();
  late String _date = widget.date;
  bool _saving = false;
  String _repeat = 'none';
  Set<int> _repeatDays = {};
  static const _weekdayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  int _start = 9 * 60;
  int _end = 10 * 60;
  bool _fixed = false;
  bool _essential = true;
  int? _taskId;
  bool _saveAsRoutine = false;
  bool _reminderEnabled = true;
  int _reminderMinutes = 10;

  String get _storedCategory =>
      widget.activity?.category ?? widget.copyFrom?.category ?? widget.initialCategory ?? 'Personal';

  @override
  void initState() {
    super.initState();
    final a = widget.activity ?? widget.copyFrom;
    _taskId = widget.linkedTaskId ?? a?.taskId;
    if (a == null) {
      _title.text = widget.initialTitle ?? '';
      _start = widget.initialStart ?? _start;
      final end = _start + (widget.initialLength ?? 60);
      _end = end > 23 * 60 + 59 ? 23 * 60 + 59 : end;
      if (widget.initialStart == null && widget.copyFrom == null) _smartDefault();
      return;
    }
    _title.text = a.title;
    _alternative.text = a.alternative;
    _date = widget.activity != null ? widget.date : (a.row['date'] as String);
    _repeat = a.repeat;
    _repeatDays = a.repeatDays;
    if (widget.copyFrom != null) {
      _date = widget.date;
      _repeat = 'none';
      _repeatDays = {};
    }
    _start = a.start;
    _end = a.end;
    _fixed = a.fixed;
    _essential = a.essential;
    _reminderEnabled = (a.row['reminder_enabled'] as int? ?? 1) == 1;
    _reminderMinutes = (a.row['reminder_min'] as int?) ?? 10;
  }

  @override
  void dispose() {
    _title.dispose();
    _alternative.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_date),
      firstDate: DateTime(2025),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) setState(() => _date = dateKey(picked));
  }

  Future<void> _smartDefault() async {
    final user = await AppDb.instance.user(widget.userId);
    final parts = (user['wake_time'] as String).split(':');
    var earliest = int.parse(parts[0]) * 60 + int.parse(parts[1]);
    final now = DateTime.now();
    if (_date == dateKey(now)) {
      final rounded = ((now.hour * 60 + now.minute + 4) ~/ 5) * 5;
      if (rounded > earliest) earliest = rounded;
    }
    final items = await AppDb.instance.activitiesOn(widget.userId, _date);
    final slot = findFreeSlot(items, earliest, 60, 1439);
    if (slot == null || !mounted) return;
    setState(() {
      _start = slot;
      _end = slot + 60 > 1439 ? 1439 : slot + 60;
    });
  }

  Future<void> _pickTime(bool isStart) async {
    final value = isStart ? _start : _end;
    final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: value ~/ 60, minute: value % 60));
    if (picked == null || !mounted) return;
    final minutes = picked.hour * 60 + picked.minute;
    setState(() {
      if (isStart) {
        _start = minutes;
      } else {
        _end = minutes;
      }
    });
  }

  Future<bool> _confirm(String title, String message, String yes) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_form.currentState!.validate()) return;
    if (_end <= _start) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('End time must be after start time.')),
      );
      return;
    }

    setState(() => _saving = true);

    try {
      final day = await AppDb.instance.activitiesOn(widget.userId, _date);
      final clashes = overlapping(day, _start, _end, widget.activity?.id);
      if (!mounted) return;

      if (clashes.isNotEmpty) {
        final go = await _confirm(
          'This overlaps with another activity.',
          clashes.map((a) => '${a.title} (${a.timeRange})').join('\n'),
          'Save anyway',
        );
        if (!go) {
          if (mounted) setState(() => _saving = false);
          return;
        }
      }

      final existing = widget.activity;
      var editEntireSeries = false;

      if (existing != null && existing.repeat != 'none') {
        final days = existing.repeatDays.toList()..sort();
        const dayNames = [
          'Monday',
          'Tuesday',
          'Wednesday',
          'Thursday',
          'Friday',
          'Saturday',
          'Sunday'
        ];
        final cadence = existing.repeat == 'daily'
            ? 'every day'
            : days.map((day) => dayNames[day - 1]).join(', ');

        editEntireSeries = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Apply your changes to'),
                content: Text(
                  'Only this day: ${widget.date}.\n\n'
                  'Entire series: every $cadence from ${existing.row['date']}. '
                  'This updates the saved repeating block on all matching dates.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Only this day'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Entire series'),
                  ),
                ],
              ),
            ) ??
            false;
      }

      if (!mounted) return;

      final messenger = ScaffoldMessenger.of(context);
      final isOneOccurrence =
          existing != null && existing.repeat != 'none' && !editEntireSeries;

      if (isOneOccurrence) {
        final daySnap =
            await AppDb.instance.daySnapshot(widget.userId, widget.date);
        await AppDb.instance.changeForDay(
          existing!.id,
          widget.date,
          title: _title.text.trim(),
          category: _storedCategory,
          start: _start,
          end: _end,
          fixed: _fixed,
          essential: _essential,
          alternative: _alternative.text.trim(),
        );
        showUndo(
          messenger,
          'Time block updated successfully',
          () => AppDb.instance.restoreDaySnapshot(
            widget.userId,
            widget.date,
            daySnap,
          ),
        );
      } else {
        final before = existing == null
            ? null
            : await AppDb.instance.activitySnapshot(existing.id);

        final savedId = await AppDb.instance.saveActivity(widget.activity?.id, {
          'user_id': widget.userId,
          'title': _title.text.trim(),
          'category': _storedCategory,
          'date': _date,
          'start_min': _start,
          'end_min': _end,
          'fixed': _fixed ? 1 : 0,
          'essential': _essential ? 1 : 0,
          'alternative': _alternative.text.trim(),
          'repeat': _repeat,
          'repeat_days': _repeat == 'weekly'
              ? (_repeatDays.isEmpty
                  ? DateTime.parse(_date).weekday.toString()
                  : (_repeatDays.toList()..sort()).join(','))
              : '',
          'task_id': _taskId,
          'reminder_enabled': _reminderEnabled ? 1 : 0,
          'reminder_min': _reminderMinutes,
        });

        if (_saveAsRoutine) {
          try {
            await AppDb.instance.saveRoutineTemplate(
              widget.userId,
              _title.text.trim(),
              _storedCategory,
              _end - _start,
              fixed: _fixed,
              essential: _essential,
            );
          } catch (_) {}
        }

        // Notification failures should not prevent a successfully saved block
        // from closing the form.
        try {
          if (_reminderEnabled) {
            final granted =
                await DayBloomNotifications.instance.requestPermission();
            if (granted) {
              await DayBloomNotifications.instance.scheduleBlock(
                id: savedId,
                title: _title.text.trim(),
                date: _date,
                startMinute: _start,
                minutesBefore: _reminderMinutes,
                repeat: _repeat,
                repeatDays: (_repeatDays.toList()..sort()).join(','),
              );
            }
          } else {
            await DayBloomNotifications.instance.cancelBlock(savedId);
          }
        } catch (_) {}

        if (before == null) {
          showUndo(messenger, 'Time block saved successfully', () async {
            await AppDb.instance.deleteActivity(savedId);
            await DayBloomNotifications.instance.cancelBlock(savedId);
          });
        } else {
          showUndo(
            messenger,
            existing!.repeat != 'none'
                ? 'Time block series updated successfully'
                : 'Time block updated successfully',
            () async {
              await AppDb.instance.restoreActivitySnapshot(savedId, before);
              final oldRow = before['row'] as Map<String, Object?>?;
              if (oldRow != null &&
                  (oldRow['reminder_enabled'] as int? ?? 1) == 1) {
                await DayBloomNotifications.instance.scheduleBlock(
                  id: savedId,
                  title: oldRow['title'] as String,
                  date: oldRow['date'] as String,
                  startMinute: oldRow['start_min'] as int,
                  minutesBefore: oldRow['reminder_min'] as int? ?? 10,
                  repeat: oldRow['repeat'] as String? ?? 'none',
                  repeatDays: oldRow['repeat_days'] as String? ?? '',
                );
              } else {
                await DayBloomNotifications.instance.cancelBlock(savedId);
              }
            },
          );
        }
      }

      notifyDataChanged();

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save time block: $error'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final ok = await _confirm('Delete this activity?',
        'Repeating activities are removed from all days. You can restore it from Recently deleted for 30 days.',
        'Delete');
    if (!ok) return;
    final messenger = ScaffoldMessenger.of(context);
    final title = widget.activity!.title;
    final deleted = widget.activity!;
    final trashId = await AppDb.instance.trashActivity(deleted.id);
    await DayBloomNotifications.instance.cancelBlock(deleted.id);
    notifyDataChanged();
    if (mounted) Navigator.pop(context);
    showUndo(messenger, 'Deleted “$title”', () async {
      await AppDb.instance.restoreTrash(trashId);
      if ((deleted.row['reminder_enabled'] as int? ?? 1) == 1) {
        await DayBloomNotifications.instance.scheduleBlock(
          id: deleted.id, title: deleted.row['title'] as String,
          date: deleted.row['date'] as String,
          startMinute: deleted.row['start_min'] as int,
          minutesBefore: deleted.row['reminder_min'] as int? ?? 10,
          repeat: deleted.repeat, repeatDays: deleted.row['repeat_days'] as String? ?? '');
      }
    });
  }

  Future<void> _skip() async {
    final messenger = ScaffoldMessenger.of(context);
    final daySnap = await AppDb.instance.daySnapshot(widget.userId, widget.date);
    await AppDb.instance.changeForDay(widget.activity!.id, widget.date, skipped: true);
    notifyDataChanged();
    if (mounted) Navigator.pop(context);
    showUndo(messenger, 'Skipped ${widget.date}',
        () => AppDb.instance.restoreDaySnapshot(widget.userId, widget.date, daySnap));
  }

  Future<void> _duplicate() async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ActivityFormScreen(
            userId: widget.userId, date: widget.date, copyFrom: widget.activity)));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    final editing = widget.activity != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit activity' : 'New activity'),
        actions: [
          if (editing)
            IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                  controller: _title,
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Activity title is required.'
                      : null,
                  decoration: const InputDecoration(labelText: 'Title')),
              gap,
              OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.event),
                  label: Text('Date: $_date')),
              gap,
              Row(
                children: [
                  Expanded(
                      child: OutlinedButton(
                          onPressed: () => _pickTime(true),
                          child: Text('Start ${clock(_start)}'))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: OutlinedButton(
                          onPressed: () => _pickTime(false),
                          child: Text('End ${clock(_end)}'))),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Remind me before this block'),
                subtitle: const Text('Default is 10 minutes before.'),
                value: _reminderEnabled,
                onChanged: (value) => setState(() => _reminderEnabled = value),
              ),
              if (_reminderEnabled)
                DropdownButtonFormField<int>(
                  initialValue: _reminderMinutes,
                  decoration: const InputDecoration(labelText: 'Reminder'),
                  items: const [5, 10, 15, 30, 60].map((value) => DropdownMenuItem(
                    value: value, child: Text('$value minutes before'))).toList(),
                  onChanged: (value) => setState(() => _reminderMinutes = value ?? 10),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final entry in const [(15, '15 min'), (30, '30 min'), (45, '45 min'), (60, '1 hr'), (120, '2 hr')])
                    ActionChip(
                      label: Text(entry.$2),
                      onPressed: () => setState(() {
                        final end = _start + entry.$1;
                        _end = end > 1439 ? 1439 : end;
                      }),
                    ),
                ],
              ),
              gap,
              DropdownButtonFormField<String>(
                initialValue: _repeat,
                decoration: const InputDecoration(labelText: 'Repeat'),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('Does not repeat')),
                  DropdownMenuItem(value: 'daily', child: Text('Daily')),
                  DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                ],
                onChanged: (v) => setState(() {
                  _repeat = v!;
                  if (_repeat == 'weekly' && _repeatDays.isEmpty) {
                    _repeatDays = {DateTime.parse(_date).weekday};
                  }
                }),
              ),
              if (_repeat == 'weekly') ...[
                const SizedBox(height: 6),
                const Align(alignment: Alignment.centerLeft, child: Text('Repeat on', style: TextStyle(fontWeight: FontWeight.w800))),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (var i = 0; i < 7; i++)
                      FilterChip(
                        label: Text(_weekdayLabels[i]),
                        selected: _repeatDays.contains(i + 1),
                        onSelected: (selected) => setState(() {
                          if (selected) { _repeatDays.add(i + 1); }
                          else if (_repeatDays.length > 1) { _repeatDays.remove(i + 1); }
                        }),
                      ),
                  ],
                ),
                Text('Choose one or more days. At least one day must stay selected.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12)),
              ],
              SwitchListTile(
                  title: const Text('Fixed commitment'),
                  subtitle: const Text('Adjusting your day will not move it'),
                  value: _fixed,
                  onChanged: (v) => setState(() => _fixed = v)),
              SwitchListTile(
                  title: const Text('Essential'),
                  subtitle: const Text('Turn off to allow Low-Energy changes'),
                  value: _essential,
                  onChanged: (v) => setState(() => _essential = v)),
              TextFormField(
                  controller: _alternative,
                  decoration: const InputDecoration(
                      labelText: 'Easier alternative (optional)', hintText: 'Short walk')),
              if (_taskId != null) ...[
                gap,
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.link_rounded),
                  title: Text('Linked to a task'),
                  subtitle: Text('Finishing this time block can also complete its task.'),
                ),
              ],
              gap,
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _saveAsRoutine,
                onChanged: (value) => setState(() => _saveAsRoutine = value ?? false),
                title: const Text('Save as a routine template'),
                subtitle: const Text('Add this routine to another day in one tap.'),
              ),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save time block'),
              ),
              if (editing) ...[
                gap,
                OutlinedButton.icon(
                    onPressed: _duplicate,
                    icon: const Icon(Icons.copy),
                    label: const Text('Duplicate time block')),
              ],
              if (editing && widget.activity!.repeat != 'none') ...[
                gap,
                OutlinedButton(onPressed: _skip, child: Text('Skip only on ${widget.date}')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
