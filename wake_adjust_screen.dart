import 'package:flutter/material.dart';
import '../db.dart';
import '../logic.dart';
import '../widgets.dart';
import '../theme.dart';
import '../undo.dart';
import '../validators.dart';

/// Opened by the Calendar's "I'm awake" button. Shows the adjusted schedule
/// first; every change can be unticked or edited. Nothing is saved until
/// "Confirm adjusted day" is tapped.
class _PlanRow {
  _PlanRow(this.activity, this.start, this.end, this.action) : apply = action != 'keep';
  final Activity activity;
  int start;
  int end;
  String action; // keep | move | shorten | postpone
  bool apply;
  bool edited = false;
}

class WakeAdjustScreen extends StatefulWidget {
  const WakeAdjustScreen({super.key, required this.userId, required this.delay});
  final int userId;

  /// Minutes later than the planned wake-up time.
  final int delay;

  @override
  State<WakeAdjustScreen> createState() => _WakeAdjustScreenState();
}

class _WakeAdjustScreenState extends State<WakeAdjustScreen> {
  List<_PlanRow>? _rows;
  bool _lowEnergy = false;
  bool _saving = false;
  final String _today = dateKey(DateTime.now());

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    final day = await AppDb.instance.activitiesOn(widget.userId, _today);
    final user = await AppDb.instance.user(widget.userId);
    final checkins = await AppDb.instance.checkinsOn(widget.userId, _today);
    final energy = await AppDb.instance.energy(widget.userId, _today);
    int toMin(String v) {
      final p = v.split(':');
      return int.parse(p[0]) * 60 + int.parse(p[1]);
    }

    final dayStart = toMin(user['wake_time'] as String);
    var dayEnd = toMin(user['sleep_time'] as String);
    if (dayEnd <= dayStart) dayEnd = 24 * 60;
    final plan = rescue(
      day,
      nowMin,
      0,
      dayEnd,
      protectedActivityIds: checkins.keys.toSet(),
      lowEnergy: energy == 'Low',
      dayStart: dayStart,
      protectUnderway: false,
    );
    if (!mounted) return;
    setState(() {
      _lowEnergy = energy == 'Low';
      _rows = [for (final s in plan) _PlanRow(s.activity, s.start, s.end, s.action)];
    });
  }

  String _delayText() {
    final h = widget.delay ~/ 60;
    final m = widget.delay % 60;
    return '${h > 0 ? '${h}h ' : ''}${m}m';
  }

  Future<void> _editTime(_PlanRow row) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: row.start ~/ 60, minute: row.start % 60),
    );
    if (picked == null || !mounted) return;
    final length = row.end - row.start;
    final newStart = picked.hour * 60 + picked.minute;
    if (newStart + length > 1439) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('That start time would run past midnight.')),
      );
      return;
    }
    setState(() {
      row.start = newStart;
      row.end = newStart + length;
      row.action = 'move';
      row.apply = true;
      row.edited = true;
    });
  }

  String? _overlapWarning(_PlanRow row) {
    if (!row.apply || row.action == 'postpone') return null;
    for (final other in _rows!) {
      if (identical(other, row) || other.action == 'postpone') continue;
      if (!other.apply && other.action != 'keep') continue;
      final otherStart = other.apply ? other.start : other.activity.start;
      final otherEnd = other.apply ? other.end : other.activity.end;
      if (row.start < otherEnd && row.end > otherStart) {
        return 'Overlaps with “${other.activity.title}”';
      }
    }
    return null;
  }

  Future<void> _confirm() async {
    if (_saving) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final daySnap = await AppDb.instance.daySnapshot(widget.userId, _today);
    for (final row in _rows!) {
      if (!row.apply || row.action == 'keep') continue;
      if (row.action == 'postpone') {
        await AppDb.instance.postpone(row.activity, _today);
      } else {
        await AppDb.instance.changeForDay(
          row.activity.id,
          _today,
          title: row.activity.title,
          start: row.start,
          end: row.end,
        );
      }
    }
    // Recorded "now" = the time you woke up; the Calendar uses it to move the
    // Wake up marker for today.
    final adjustmentId = await AppDb.instance
        .recordDailyAdjustment(widget.userId, _today, null, 'wake_up_adjustment');
    final rescueId = await AppDb.instance.recordRescue(widget.userId, _today, widget.delay);
    int? lowEnergyId;
    if (_lowEnergy) {
      lowEnergyId = await AppDb.instance
          .recordDailyAdjustment(widget.userId, _today, null, 'low_energy_rescue');
    }
    notifyDataChanged();
    showUndo(messenger, 'Your day was adjusted. You adjusted, not abandoned.', () async {
      await AppDb.instance.restoreDaySnapshot(widget.userId, _today, daySnap);
      await AppDb.instance.removeAdjustment(adjustmentId);
      await AppDb.instance.removeRescue(rescueId);
      if (lowEnergyId != null) await AppDb.instance.removeAdjustment(lowEnergyId);
      notifyDataChanged();
    });
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  String _describe(_PlanRow row) {
    final a = row.activity;
    switch (row.action) {
      case 'postpone':
        return 'No room left today: postpone to tomorrow';
      case 'shorten':
        return 'Shorten: ${a.timeRange}\nto ${clock(row.start)} - ${clock(row.end)}';
      default:
        return 'Move: ${a.timeRange}\nto ${clock(row.start)} - ${clock(row.end)}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final cs = context.cs;
    final changes = rows?.where((r) => r.action != 'keep').toList() ?? [];
    final unchanged = rows?.where((r) => r.action == 'keep').toList() ?? [];
    return Scaffold(
      appBar: AppBar(title: const Text('Adjust my day')),
      body: rows == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  color: cs.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.wb_sunny_rounded, color: cs.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'You woke ${_delayText()} later than planned. Here is a gentler plan for the rest of your day. '
                            'Untick anything you want to leave alone, or tap the clock to pick a different time. '
                            'Nothing changes until you confirm.',
                            style: TextStyle(color: cs.onPrimaryContainer),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (changes.isEmpty)
                  const EmptyState('Your blocks can stay exactly as planned.',
                      icon: Icons.wb_sunny_rounded),
                for (final row in changes)
                  Card(
                    child: ListTile(
                      leading: Checkbox(
                        value: row.apply,
                        onChanged: (v) => setState(() => row.apply = v ?? false),
                      ),
                      title: Text(row.activity.title,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(row.apply
                              ? _describe(row)
                              : 'Staying at ${row.activity.timeRange}'),
                          if (_overlapWarning(row) != null)
                            Text(_overlapWarning(row)!,
                                style: TextStyle(color: cs.error, fontWeight: FontWeight.w700)),
                        ],
                      ),
                      trailing: row.action == 'postpone'
                          ? null
                          : IconButton(
                              tooltip: 'Change time',
                              icon: const Icon(Icons.edit_calendar_rounded),
                              onPressed: () => _editTime(row),
                            ),
                    ),
                  ),
                if (unchanged.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Staying as planned',
                      style: TextStyle(fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
                  for (final row in unchanged)
                    ListTile(
                      dense: true,
                      leading: CategoryBadge(row.activity.category, size: 34),
                      title: Text(row.activity.title),
                      subtitle: Text(row.activity.timeRange),
                    ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _saving ? null : _confirm,
                  child: const Text('Confirm adjusted day'),
                ),
                TextButton(
                  onPressed: _saving ? null : () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
              ],
            ),
    );
  }
}
