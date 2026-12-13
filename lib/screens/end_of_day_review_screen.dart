
import 'package:flutter/material.dart';
import '../db.dart';
import '../logic.dart';
import '../notifications.dart';
import '../theme.dart';
import '../undo.dart';
import '../validators.dart';

class EndOfDayReviewScreen extends StatefulWidget {
  const EndOfDayReviewScreen({super.key, required this.userId});
  final int userId;

  @override
  State<EndOfDayReviewScreen> createState() =>
      _EndOfDayReviewScreenState();
}

class _EndOfDayReviewScreenState
    extends State<EndOfDayReviewScreen> {
  bool _loading = true;
  final Set<String> _selected = {};
  final Map<String, String> _actions = {};
  final Map<String, String> _dates = {};
  final List<Map<String, Object?>> _items = [];

  String get _today => dateKey(DateTime.now());

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final tasks = await AppDb.instance.tasks(
      widget.userId,
      includeAll: true,
    );

    final blocks = await AppDb.instance.activitiesOn(
      widget.userId,
      _today,
    );

    final checkins = await AppDb.instance.checkinsOn(
      widget.userId,
      _today,
    );

    _items.clear();

    for (final task in tasks) {
      if (!eligibleForEndOfDayTask(task, _today)) continue;

      final key = 'task:${task['id']}';

      _items.add({
        'key': key,
        'type': 'task',
        'title': task['title'],
        'data': task,
      });

      _selected.add(key);
      _actions[key] = 'tomorrow';
    }

    for (final block in blocks) {
      if (!eligibleForEndOfDayBlock(
        block,
        _today,
        checkins[block.id],
      )) continue;

      final key = 'block:${block.id}';

      _items.add({
        'key': key,
        'type': 'block',
        'title': block.title,
        'data': block.row,
      });

      _selected.add(key);
      _actions[key] = 'tomorrow';
    }

    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _pickDate(String key) async {
    final initial = DateTime.tryParse(_dates[key] ?? '') ??
        DateTime.now().add(const Duration(days: 1));

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now(),
      lastDate: DateTime(2035),
    );

    if (picked != null) {
      setState(() => _dates[key] = dateKey(picked));
    }
  }

  Future<void> _apply() async {
    for (final item in _items) {
      final key = item['key'] as String;

      if (_selected.contains(key) &&
          _actions[key] == 'date' &&
          _dates[key] == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Choose a date for each item you want to move.',
            ),
          ),
        );
        return;
      }
    }

    final snapshots = <Map<String, Object?>>[];

    for (final item in _items) {
      final key = item['key'] as String;

      if (!_selected.contains(key)) continue;

      final action = _actions[key] ?? 'leave';

      if (action == 'leave') continue;

      final destination = action == 'tomorrow'
          ? nextDay(_today)
          : (_dates[key] ?? nextDay(_today));

      if (item['type'] == 'task') {
        final task = Map<String, Object?>.from(
          item['data'] as Map,
        );

        snapshots.add({
          'type': 'task',
          'data': task,
        });

        await AppDb.instance.setTaskSchedule(
          task,
          destination,
          task['scheduled_start'] as int?,
        );

        final linked = await AppDb.instance.activitiesForTask(
          task['id'] as int,
        );

        for (final activity in linked) {
          if (activity['reminder_enabled'] == 1) {
            await DayBloomNotifications.instance.scheduleBlock(
              id: activity['id'] as int,
              title: activity['title'] as String,
              date: activity['date'] as String,
              startMinute: activity['start_min'] as int,
              minutesBefore:
                  activity['reminder_min'] as int? ?? 10,
              repeat: activity['repeat'] as String? ?? 'none',
              repeatDays:
                  activity['repeat_days'] as String? ?? '',
            );
          }
        }
      } else {
        final row = Map<String, Object?>.from(
          item['data'] as Map,
        );

        snapshots.add({
          'type': 'block',
          'data': row,
        });

        final id = row['id'] as int;

        await AppDb.instance.saveActivity(
          id,
          {...row, 'date': destination},
        );

        if ((row['reminder_enabled'] as int? ?? 1) == 1) {
          await DayBloomNotifications.instance.scheduleBlock(
            id: id,
            title: row['title'] as String,
            date: destination,
            startMinute: row['start_min'] as int,
            minutesBefore:
                row['reminder_min'] as int? ?? 10,
            repeat: 'none',
          );
        }
      }
    }

    notifyDataChanged();

    if (!mounted) return;

    final messenger = ScaffoldMessenger.of(context);

    Navigator.pop(context);

    if (snapshots.isNotEmpty) {
      showUndo(
        messenger,
        'Your selected items were moved',
        () async {
          for (final snapshot in snapshots) {
            final row = Map<String, Object?>.from(
              snapshot['data'] as Map,
            );

            if (snapshot['type'] == 'task') {
              await AppDb.instance.setTaskSchedule(
                row,
                row['scheduled_date'] as String?,
                row['scheduled_start'] as int?,
              );

              final linked =
                  await AppDb.instance.activitiesForTask(
                row['id'] as int,
              );

              for (final activity in linked) {
                if (activity['reminder_enabled'] == 1) {
                  await DayBloomNotifications.instance.scheduleBlock(
                    id: activity['id'] as int,
                    title: activity['title'] as String,
                    date: activity['date'] as String,
                    startMinute: activity['start_min'] as int,
                    minutesBefore:
                        activity['reminder_min'] as int? ?? 10,
                    repeat:
                        activity['repeat'] as String? ?? 'none',
                    repeatDays:
                        activity['repeat_days'] as String? ?? '',
                  );
                }
              }
            } else {
              final id = row['id'] as int;

              await AppDb.instance.saveActivity(id, row);

              if ((row['reminder_enabled'] as int? ?? 1) == 1) {
                await DayBloomNotifications.instance.scheduleBlock(
                  id: id,
                  title: row['title'] as String,
                  date: row['date'] as String,
                  startMinute: row['start_min'] as int,
                  minutesBefore:
                      row['reminder_min'] as int? ?? 10,
                  repeat: 'none',
                );
              }
            }
          }

          notifyDataChanged();
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;

    return Scaffold(
      appBar: AppBar(
        title: const Text('End-of-day review'),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(),
            )
          : _items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'You have nothing unfinished to review. '
                      'Take your evening back.',
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(
                    16, 8, 16, 28,
                  ),
                  children: [
                    Text(
                      'A gentle check-in. Choose what you want '
                      'to carry into another day.',
                      style: TextStyle(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),

                    for (final item in _items) ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            children: [
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                value: _selected.contains(
                                  item['key'],
                                ),
                                onChanged: (value) {
                                  setState(() {
                                    if (value == true) {
                                      _selected.add(
                                        item['key'] as String,
                                      );
                                    } else {
                                      _selected.remove(
                                        item['key'] as String,
                                      );
                                    }
                                  });
                                },
                                title: Text(
                                  item['title'] as String,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                subtitle: Text(
                                  item['type'] == 'task'
                                      ? 'One-time task'
                                      : 'One-time time block',
                                ),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                              ),
                              DropdownButtonFormField<String>(
                                initialValue:
                                    _actions[item['key'] as String] ??
                                        'tomorrow',
                                decoration: const InputDecoration(
                                  labelText:
                                      'What would you like to do?',
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'tomorrow',
                                    child: Text('Move to tomorrow'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'date',
                                    child: Text('Pick a date'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'leave',
                                    child: Text('Leave it for now'),
                                  ),
                                ],
                                onChanged: (value) {
                                  setState(() {
                                    _actions[item['key'] as String] =
                                        value ?? 'leave';
                                  });
                                },
                              ),
                              if (_actions[item['key']] == 'date')
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed: () => _pickDate(
                                      item['key'] as String,
                                    ),
                                    icon: const Icon(
                                      Icons.calendar_month_rounded,
                                    ),
                                    label: Text(
                                      _dates[item['key']] ??
                                          'Choose date',
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 8),

                    FilledButton(
                      onPressed:
                          _selected.isEmpty ? null : _apply,
                      child: const Text(
                        'Apply selected changes',
                      ),
                    ),
                  ],
                ),
    );
  }
}
