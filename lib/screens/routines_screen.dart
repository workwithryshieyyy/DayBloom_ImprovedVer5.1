
import 'package:flutter/material.dart';
import '../db.dart';
import '../logic.dart';
import '../notifications.dart';
import '../theme.dart';
import '../undo.dart';
import '../validators.dart';

class RoutinesScreen extends StatefulWidget {
  const RoutinesScreen({
    super.key,
    required this.userId,
  });

  final int userId;

  @override
  State<RoutinesScreen> createState() =>
      _RoutinesScreenState();
}

class _RoutinesScreenState extends State<RoutinesScreen> {
  List<Map<String, Object?>> _templates = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await AppDb.instance.routineTemplates(
      widget.userId,
    );

    if (mounted) {
      setState(() => _templates = rows);
    }
  }

  String _duration(int minutes) => minutes >= 60
      ? '${minutes ~/ 60}h${minutes % 60 == 0 ? '' : ' ${minutes % 60}m'}'
      : '${minutes}m';

  Future<void> _add(Map<String, Object?> template) async {
    final messenger = ScaffoldMessenger.of(context);

    final user = await AppDb.instance.user(widget.userId);

    int toMinutes(String value) {
      final parts = value.split(':');
      return int.parse(parts[0]) * 60 +
          int.parse(parts[1]);
    }

    final today = dateKey(DateTime.now());

    final wake = toMinutes(
      user['wake_time'] as String,
    );

    final sleep = toMinutes(
      user['sleep_time'] as String,
    );

    final day = await AppDb.instance.activitiesOn(
      widget.userId,
      today,
    );

    final now = DateTime.now();

    final earliest =
        now.hour * 60 + now.minute > wake
            ? ((now.hour * 60 + now.minute + 4) ~/ 5) * 5
            : wake;

    final dayEnd = sleep > wake ? sleep : 1439;

    final start = findFreeSlot(
      day,
      earliest,
      template['duration'] as int,
      dayEnd,
    );

    if (start == null) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'There is no room for this routine today.',
          ),
        ),
      );
      return;
    }

    final end = start + (template['duration'] as int);

    final id = await AppDb.instance.saveActivity(null, {
      'user_id': widget.userId,
      'title': template['title'],
      'category': template['category'],
      'date': today,
      'start_min': start,
      'end_min': end,
      'fixed': template['fixed'],
      'essential': template['essential'],
      'alternative': '',
      'repeat': 'none',
      'repeat_days': '',
      'reminder_min': 10,
      'reminder_enabled': 1,
    });

    final granted =
        await DayBloomNotifications.instance.requestPermission();

    if (granted) {
      await DayBloomNotifications.instance.scheduleBlock(
        id: id,
        title: template['title'] as String,
        date: today,
        startMinute: start,
      );
    }

    notifyDataChanged();

    showUndo(
      messenger,
      'Added ${template['title']} at ${clock(start)}',
      () async {
        await AppDb.instance.deleteActivity(id);
        await DayBloomNotifications.instance.cancelBlock(id);
      },
    );

    if (isDayOverloaded(
      [
        ...day,
        Activity({
          'id': id,
          'title': template['title'],
          'category': template['category'],
          'start_min': start,
          'end_min': end,
          'fixed': template['fixed'],
          'essential': template['essential'],
          'repeat': 'none',
          'task_id': null,
        }),
      ],
      wake,
      dayEnd,
    ) && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Your day is looking quite full. '
            'You can still adjust your plan anytime.',
          ),
        ),
      );
    }
  }

  Future<void> _delete(
    Map<String, Object?> template,
  ) async {
    await AppDb.instance.deleteRoutineTemplate(
      template['id'] as int,
    );

    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Routine templates'),
      ),
      body: _templates.isEmpty
          ? const Center(
              child: Text(
                'No templates yet. Save a time block as a '
                'routine to add it here.',
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Add a saved routine to your day in one tap. '
                  'DayBloom will find the next free time.',
                  style: TextStyle(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),

                for (final item in _templates)
                  Card(
                    child: ListTile(
                      leading: Icon(
                        Icons.repeat_rounded,
                        color: cs.primary,
                      ),
                      title: Text(
                        item['title'] as String,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      subtitle: Text(
                        '${item['category']} · '
                        '${_duration(item['duration'] as int)}',
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) {
                          if (value == 'add') {
                            _add(item);
                          }

                          if (value == 'delete') {
                            _delete(item);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'add',
                            child: Text('Add to today'),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text('Delete template'),
                          ),
                        ],
                      ),
                      onTap: () => _add(item),
                    ),
                  ),
              ],
            ),
    );
  }
}
