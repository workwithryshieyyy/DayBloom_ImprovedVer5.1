import 'package:flutter/material.dart';
import '../db.dart';
import '../logic.dart';
import '../theme.dart';
import '../undo.dart';
import '../notifications.dart';
import '../validators.dart';
import '../widgets.dart';
import 'activity_form_screen.dart';
import 'rescue_screen.dart';
import 'routines_screen.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key, required this.userId});
  final int userId;
  @override
  State<CalendarScreen> createState() => CalendarScreenState();
}

/// Wake-up / sleep markers drawn on every day of the timeline. They come from
/// the Profile times (not stored as activities) so they never affect progress,
/// reminders or Rescue My Day.
class _DayMark {
  const _DayMark(this.label, this.start, this.end, this.icon, {this.adjusted = false});
  final String label;
  final int start;
  final int end;
  final IconData icon;
  final bool adjusted;
}

class CalendarScreenState extends State<CalendarScreen> {
  DateTime _day = DateTime.now();
  List<Activity> _items = [];
  Map<int, Map<String, Object?>> _checkins = {};
  bool _wakeupAdjusted = false;
  List<_DayMark> _marks = [];
  bool _timelineView = true;
  int _wakeMin = 6 * 60;
  int _sleepMin = 22 * 60;
  final ScrollController _timelineController = ScrollController();
  final ScrollController _pageController = ScrollController();
  bool _shouldPositionTimeline = true;

  @override
  void initState() {
    super.initState();
    dataChanged.addListener(_load);
    _pageController.addListener(_tryPositionTimeline);
    _load();
  }

  @override
  void dispose() {
    dataChanged.removeListener(_load);
    _pageController.removeListener(_tryPositionTimeline);
    _pageController.dispose();
    _timelineController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final day = _day;
    final date = dateKey(day);
    final items = await AppDb.instance.activitiesOn(widget.userId, date);
    final checkins = await AppDb.instance.checkinsOn(widget.userId, date);
    final wakeupAdjusted = await AppDb.instance.dailyAdjustmentExists(widget.userId, date, 'wake_up_adjustment');
    final actualWake = wakeupAdjusted
        ? await AppDb.instance.dailyAdjustmentMinute(widget.userId, date, 'wake_up_adjustment')
        : null;
    final profile = await AppDb.instance.user(widget.userId);
    int toMin(String v) {
      final p = v.split(':');
      return int.parse(p[0]) * 60 + int.parse(p[1]);
    }
    final wakeMin = toMin(profile['wake_time'] as String);
    final sleepMin = toMin(profile['sleep_time'] as String);
    if (!mounted || dateKey(day) != dateKey(_day)) return;
    setState(() {
      _wakeMin = wakeMin;
      _sleepMin = sleepMin;
      _items = items;
      _checkins = checkins;
      _wakeupAdjusted = wakeupAdjusted;
      _marks = _buildMarks(wakeMin, sleepMin, actualWake);
      _shouldPositionTimeline = true;
    });
    _positionTimelineAfterLayout();
  }

  List<_DayMark> _buildMarks(int wake, int sleep, int? actualWake) {
    final marks = <_DayMark>[];
    final wakeStart = (actualWake != null && actualWake > wake) ? actualWake : wake;
    marks.add(_DayMark('Wake up', wakeStart,
        wakeStart + 30 > 1439 ? 1439 : wakeStart + 30, Icons.wb_sunny_rounded,
        adjusted: wakeStart != wake));
    if (sleep > wake) {
      if (sleep < 1439) marks.add(_DayMark('Sleep', sleep, 1439, Icons.bedtime_rounded));
    } else if (sleep > 0) {
      // Sleep time after midnight: the night's sleep shows at the top of the day.
      marks.add(_DayMark('Sleep', 0, sleep, Icons.bedtime_rounded));
    }
    return marks;
  }

  /// Called by the shared + button when the Calendar tab is open: Calendar
  /// only adds time blocks.
  Future<void> addTimeBlock() {
    var start = _wakeMin;
    if (_isToday) {
      final now = DateTime.now();
      final rounded = ((now.hour * 60 + now.minute + 14) ~/ 15) * 15;
      if (rounded > start) start = rounded;
    }
    if (start > 1380) start = 1380;
    return _quickCreate(start);
  }

  void _tryPositionTimeline() {
    if (_shouldPositionTimeline) _positionTimelineAfterLayout();
  }

  void _positionTimelineAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_timelineController.hasClients || !_shouldPositionTimeline) return;
      _shouldPositionTimeline = false;
      if (!_isToday) {
        _timelineController.jumpTo(0);
        return;
      }
      var first = _wakeMin ~/ 60;
      for (final activity in _items) {
        if (activity.start ~/ 60 < first) first = activity.start ~/ 60;
      }
      final now = DateTime.now();
      const hourHeight = 64.0;
      final nowOffset = 16 + ((now.hour * 60 + now.minute) - first * 60) / 60 * hourHeight;
      final target = (nowOffset - 2 * hourHeight - 16)
          .clamp(0.0, _timelineController.position.maxScrollExtent)
          .toDouble();
      _timelineController.animateTo(
        target,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    });
  }

  bool get _isToday => dateKey(_day) == dateKey(DateTime.now());

  Future<void> _toggleLinkedTask(Activity activity, bool currentlyDone) async {
    final taskId = activity.taskId;
    if (taskId == null) return;
    final messenger = ScaffoldMessenger.of(context);
    await AppDb.instance.setTaskDone(taskId, !currentlyDone);
    await _load();
    showUndo(
      messenger,
      currentlyDone ? 'Marked “${activity.title}” as not done' : 'Marked “${activity.title}” as done',
      () => AppDb.instance.setTaskDone(taskId, currentlyDone),
    );
  }

  Future<void> _markDone(Activity activity) async {
    var markTaskToo = false;
    final taskId = activity.taskId;
    if (taskId != null) {
      final tasks = await AppDb.instance.tasks(widget.userId, includeAll: true);
      final linked = tasks.where((task) => task['id'] == taskId).toList();
      if (linked.isNotEmpty && linked.first['done'] != 1 && mounted) {
        markTaskToo = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Finish this time block?'),
                content: Text('Also mark “${linked.first['title']}” as done?'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Block only')),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Mark both done')),
                ],
              ),
            ) ??
            false;
      }
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final date = dateKey(_day);
    await AppDb.instance.markActivityDone(activity.id, date);
    if (markTaskToo && taskId != null) await AppDb.instance.setTaskDone(taskId, true);
    _load();
    showUndo(messenger, 'Marked “${activity.title}” as done', () async {
      await AppDb.instance.unmarkActivityDone(activity.id, date);
      if (markTaskToo && taskId != null) await AppDb.instance.setTaskDone(taskId, false);
    });
  }

  Future<void> _wakeUpAndAdjust() async {
    final now = DateTime.now();
    final today = dateKey(now);
    if (today != dateKey(_day)) return;
    final user = await AppDb.instance.user(widget.userId);
    final wakeParts = (user['wake_time'] as String).split(':');
    final planned = int.parse(wakeParts[0]) * 60 + int.parse(wakeParts[1]);
    final actual = now.hour * 60 + now.minute;
    final delay = actual - planned;
    if (delay <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You are up on time. Your schedule can stay as planned!')),
      );
      return;
    }
    if (_wakeupAdjusted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You have already adjusted today’s schedule.')),
      );
      return;
    }

    final checkins = await AppDb.instance.checkinsOn(widget.userId, today);
    final items = await AppDb.instance.activitiesOn(widget.userId, today);
    if (!mounted) return;
    final candidates = items.where((activity) {
      if (activity.fixed || checkins[activity.id]?['status'] == 'done') return false;
      if (activity.start < planned) return false;
      return activity.start + delay < 1439 && activity.end + delay <= 1439;
    }).toList();

    // The Wake up marker always moves to the time you actually woke up.
    // Flexible blocks only shift if you choose them below.
    final selectedIds = candidates.map((activity) => activity.id).toSet();
    final Set<int>? selected = candidates.isEmpty ? <int>{} : await showDialog<Set<int>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Preview your adjusted day'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 380),
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(
                  'You woke ${delay ~/ 60 > 0 ? '${delay ~/ 60}h ' : ''}${delay % 60}m later than planned. Choose which flexible blocks to shift. Nothing changes until you apply the selected changes.',
                ),
                const SizedBox(height: 12),
                for (final activity in candidates)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: selectedIds.contains(activity.id),
                    onChanged: (checked) {
                      setDialogState(() {
                        if (checked == true) {
                          selectedIds.add(activity.id);
                        } else {
                          selectedIds.remove(activity.id);
                        }
                      });
                    },
                    title: Text(activity.title),
                    subtitle: Text(
                      '${clock(activity.start)} – ${clock(activity.end)}  →  ${clock(activity.start + delay)} – ${clock(activity.end + delay)}',
                    ),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: selectedIds.isEmpty
                  ? null
                  : () => Navigator.pop(dialogContext, Set<int>.from(selectedIds)),
              child: const Text('Apply selected changes'),
            ),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final daySnap = await AppDb.instance.daySnapshot(widget.userId, today);
    for (final activity in candidates) {
      if (!selected.contains(activity.id)) continue;
      await AppDb.instance.changeForDay(
        activity.id,
        today,
        title: activity.title,
        category: activity.category,
        start: activity.start + delay,
        end: activity.end + delay,
        fixed: activity.fixed,
        essential: activity.essential,
        alternative: activity.alternative,
      );
    }
    final adjustmentId = await AppDb.instance.recordDailyAdjustment(
      widget.userId,
      today,
      null,
      'wake_up_adjustment',
    );
    await _load();
    showUndo(
        messenger,
        selected.isEmpty
            ? 'Your wake-up time was updated for today'
            : 'Your wake-up time and selected blocks were updated for today',
        () async {
      await AppDb.instance.restoreDaySnapshot(widget.userId, today, daySnap);
      await AppDb.instance.removeAdjustment(adjustmentId);
      await _load();
    });
  }

  void _select(DateTime day) {
    setState(() => _day = DateTime(day.year, day.month, day.day));
    _load();
  }

  DateTime _shift(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

  Future<void> _open([Activity? activity, int? start, int? length,
      String? initialTitle, String? initialCategory]) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => ActivityFormScreen(
            userId: widget.userId,
            date: dateKey(_day),
            activity: activity,
            initialStart: start,
            initialLength: length,
            initialTitle: initialTitle,
            initialCategory: initialCategory)));
    await _load();
    if (saved == true && mounted && isDayOverloaded(_items, _wakeMin, _sleepMin)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Your day is looking quite full. You can still adjust your plan anytime.'),
      ));
    }
  }

  Future<void> _quickCreate(int start) async {
    final title = TextEditingController();
    const category = 'Personal';
    var duration = 60;
    var moreOptions = false;
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(builder: (context, setSheetState) =>
        Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Add a time block', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(controller: title, autofocus: true, textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setSheetState(() {}),
              decoration: const InputDecoration(labelText: 'What are you doing?', hintText: 'e.g. Study for databases')),
            const SizedBox(height: 10),
            const Text('Duration', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [for (final item in [15, 30, 45, 60, 120])
              ChoiceChip(label: Text(item == 60 ? '1h' : item == 120 ? '2h' : '${item}m'),
                selected: duration == item, onSelected: (_) => setSheetState(() => duration = item))]),
            const SizedBox(height: 12),
            Text('Starts at ${clock(start)}', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: () { moreOptions = true; Navigator.pop(sheetContext, true); }, child: const Text('More options')),
            FilledButton(onPressed: title.text.trim().isEmpty ? null : () => Navigator.pop(sheetContext, false),
              child: const Text('Add block')),
          ]),
        )),
    );
    final name = title.text.trim();
    title.dispose();
    if (result == null || !mounted || name.isEmpty) return;
    final effectiveStart = findFreeSlot(_items, start, duration,
      _sleepMin > _wakeMin ? _sleepMin : 1439);
    if (effectiveStart == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('There is no free space for that block today.')));
      return;
    }
    if (result == true || moreOptions) {
      await _open(null, effectiveStart, duration, name, category);
      return;
    }
    final end = (effectiveStart + duration).clamp(1, 1439);
    final newId = await AppDb.instance.saveActivity(null, {
      'user_id': widget.userId,
      'title': name,
      'category': category,
      'date': dateKey(_day),
      'start_min': effectiveStart,
      'end_min': end,
      'fixed': 0,
      'essential': 1,
      'alternative': '',
      'repeat': 'none',
      'repeat_days': '',
      'reminder_min': 10,
      'reminder_enabled': 1,
    });
    final messenger = ScaffoldMessenger.of(context);
    final granted = await DayBloomNotifications.instance.requestPermission();
    if (granted) {
      await DayBloomNotifications.instance.scheduleBlock(
        id: newId, title: name, date: dateKey(_day), startMinute: effectiveStart,
        minutesBefore: 10);
    }
    await _load();
    showUndo(messenger, 'Time block added', () async {
      await AppDb.instance.deleteActivity(newId);
      await DayBloomNotifications.instance.cancelBlock(newId);
      await _load();
    });
    if (isDayOverloaded(_items, _wakeMin, _sleepMin)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Your day is looking quite full. You can still adjust your plan anytime.')));
    }
  }

  Future<void> _toggleBlockDone(Activity activity, bool done) async {
    if (activity.taskId != null) {
      if (_isToday) await _toggleLinkedTask(activity, done);
      return;
    }
    if (!done) {
      await _markDone(activity);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final date = dateKey(_day);
    await AppDb.instance.unmarkActivityDone(activity.id, date);
    await _load();
    showUndo(messenger, 'Marked “${activity.title}” as not done',
        () => AppDb.instance.markActivityDone(activity.id, date));
  }

  Widget _timelineGrid() {
    final cs = context.cs;
    const hourH = 64.0;
    const labelW = 68.0;
    var first = _wakeMin ~/ 60;
    var last = (_sleepMin + 59) ~/ 60;
    for (final a in _items) {
      if (a.start ~/ 60 < first) first = a.start ~/ 60;
      final e = (a.end + 59) ~/ 60;
      if (e > last) last = e;
    }
    for (final m in _marks) {
      if (m.start ~/ 60 < first) first = m.start ~/ 60;
      final e = (m.end + 59) ~/ 60;
      if (e > last) last = e;
    }
    if (last > 24) last = 24;
    if (last <= first) last = first + 1;
    final gridHeight = (last - first) * hourH;
    // Extra breathing room keeps the first and final hour labels fully visible.
    const edgePad = 16.0;
    final height = gridHeight + edgePad * 2 + hourH;
    double topOf(int minute) => edgePad + (minute - first * 60) / 60 * hourH;

    final placements = timelineLayout(_items);

    final now = DateTime.now();
    final nowMinute = now.hour * 60 + now.minute;
    final date = dateKey(_day);

    return SizedBox(
      height: 440,
      child: LayoutBuilder(builder: (context, constraints) {
        final blocksWidth = (constraints.maxWidth - labelW)
            .clamp(0.0, double.infinity)
            .toDouble();
        return SingleChildScrollView(
          controller: _timelineController,
          physics: const ClampingScrollPhysics(),
          child: SizedBox(
            height: height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The time labels have a fixed column width and share the
                // timeline's vertical scroll position without being covered
                // by event cards.
                SizedBox(
                  width: labelW,
                  height: height,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (var hour = first; hour <= last; hour++)
                        Positioned(
                          top: hour == first ? 3 : edgePad + (hour - first) * hourH - 8,
                          left: 0,
                          right: 4,
                          child: Text(
                            clock(hour * 60),
                            maxLines: 1,
                            overflow: TextOverflow.clip,
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: SizedBox(
                    height: height,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (var hour = first; hour <= last; hour++)
                          Positioned(
                            top: edgePad + (hour - first) * hourH,
                            left: 0,
                            right: 0,
                            child: Divider(
                              height: 1,
                              color: cs.outlineVariant,
                            ),
                          ),
                        Positioned(
                          top: edgePad,
                          bottom: edgePad,
                          left: 0,
                          right: 0,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (details) {
                              var minute = first * 60 +
                                  ((details.localPosition.dy / hourH) * 60).round();
                              minute = (minute ~/ 15) * 15;
                              if (minute > 1380) minute = 1380;
                              if (minute < 0) minute = 0;
                              _quickCreate(minute);
                            },
                          ),
                        ),
                        // Wake up / sleep markers (drawn under real blocks).
                        for (final mark in _marks)
                          Positioned(
                            top: topOf(mark.start) + 1,
                            left: 1,
                            right: 1,
                            height: ((mark.end - mark.start) / 60 * hourH - 2)
                                .clamp(26.0, double.infinity)
                                .toDouble(),
                            child: IgnorePointer(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: cs.surfaceContainerHighest.withOpacity(0.7),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: cs.outlineVariant),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(mark.icon, size: 16, color: cs.onSurfaceVariant),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        mark.start == 0
                                            ? '${mark.label} until ${clock(mark.end)}'
                                            : '${mark.label} · ${clock(mark.start)}${mark.adjusted ? ' (adjusted)' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        for (var i = 0; i < _items.length; i++)
                          Builder(builder: (context) {
                            final activity = _items[i];
                            final checkin = _checkins[activity.id];
                            final status = blockStatus(activity, date, now, checkin);
                            final done = checkin?['status'] == 'done' || status == 'Done';
                            late final Color background;
                            late final Color foreground;
                            if (status == 'Happening now') {
                              background = cs.primary;
                              foreground = cs.onPrimary;
                            } else if (status == 'Done') {
                              background = cs.surfaceContainerHighest;
                              foreground = cs.onSurfaceVariant;
                            } else if (status == 'Missed') {
                              background = cs.errorContainer;
                              foreground = cs.onErrorContainer;
                            } else {
                              background = cs.secondaryContainer;
                              foreground = cs.onSecondaryContainer;
                            }
                            final placement = placements[i];
                            final columnWidth = blocksWidth / placement.span;
                            final compact = columnWidth < 112;
                            final blockHeight = ((activity.end - activity.start) /
                                        60 * hourH -
                                    2)
                                .clamp(26.0, double.infinity)
                                .toDouble();
                            return Positioned(
                              top: topOf(activity.start) + 1,
                              left: columnWidth * placement.column + 1,
                              width: (columnWidth - 3).clamp(1.0, double.infinity).toDouble(),
                              height: blockHeight,
                              child: Material(
                                color: background,
                                borderRadius: BorderRadius.circular(12),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => _open(activity),
                                  child: Padding(
                                    padding: EdgeInsets.fromLTRB(
                                        compact ? 4 : 7, 4, 2, 4),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                activity.title,
                                                maxLines: compact ? 2 : 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: compact ? 11 : 13,
                                                  fontWeight: FontWeight.w800,
                                                  color: foreground,
                                                  decoration: done
                                                      ? TextDecoration.lineThrough
                                                      : null,
                                                ),
                                              ),
                                              if (blockHeight >= 44 && !compact)
                                                Text(
                                                  '${clock(activity.start)} - ${clock(activity.end)}',
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                      fontSize: 11,
                                                      color: foreground),
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (!compact &&
                                            placement.span <= 2 &&
                                            (activity.taskId == null || _isToday))
                                          InkResponse(
                                            onTap: () =>
                                                _toggleBlockDone(activity, done),
                                            radius: 18,
                                            child: Padding(
                                              padding: const EdgeInsets.all(2),
                                              child: Icon(
                                                done
                                                    ? Icons.check_circle_rounded
                                                    : Icons.radio_button_unchecked_rounded,
                                                size: 20,
                                                color: foreground,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        if (_isToday &&
                            nowMinute >= first * 60 &&
                            nowMinute <= last * 60)
                          Positioned(
                            top: topOf(nowMinute),
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              child: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: cs.error,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  Expanded(
                                    child: Container(height: 2, color: cs.error),
                                  ),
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
          ),
        );
      }),
    );
  }

  List<Widget> _timeline() {
    final widgets = <Widget>[];
    int? busyUntil;
    for (final activity in _items) {
      final from = busyUntil;
      if (from != null && activity.start - from >= 30) {
        final length = activity.start - from > 60 ? 60 : activity.start - from;
        widgets.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: OutlinedButton.icon(
            onPressed: () => _open(null, from, length),
            icon: const Icon(Icons.add_rounded),
            label: Text('Free ${clock(from)} - ${clock(activity.start)}'),
          ),
        ));
      }
      final date = dateKey(_day);
      final checkin = _checkins[activity.id];
      final status = blockStatus(activity, date, DateTime.now(), checkin);
      final minute = DateTime.now().hour * 60 + DateTime.now().minute;
      final active = status == 'Happening now';
      widgets.add(ActivityCard(
        activity,
        onTap: () => _open(activity),
        status: status,
        onDone: activity.taskId != null
            ? (_isToday ? () => _toggleLinkedTask(activity, checkin?['status'] == 'done') : null)
            : (active ? () => _markDone(activity) : null),
        isDone: checkin?['status'] == 'done',
        onReschedule: status == 'Missed'
            ? () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ActivityFormScreen(
                    userId: widget.userId,
                    date: nextDay(dateKey(_day)),
                    copyFrom: activity))).then((_) => _load())
            : null,
      ));
      if (from == null || activity.end > from) busyUntil = activity.end;
    }
    return widgets;
  }

  void _move(int direction) {
    _select(_shift(_day, direction));
  }

  Widget _dayCell(DateTime date, String label) {
    final cs = context.cs;
    final selected = dateKey(date) == dateKey(_day);
    final isToday = dateKey(date) == dateKey(DateTime.now());
    return Semantics(
      button: true,
      label: MaterialLocalizations.of(context).formatFullDate(date),
      selected: selected,
      child: GestureDetector(
        onTap: () => _select(date),
        child: Container(
          margin: const EdgeInsets.all(2),
          constraints: const BoxConstraints(minHeight: 54),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? cs.primary : cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isToday && !selected ? cs.secondary : Colors.transparent,
              width: 2,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? cs.onPrimary : cs.onSurface,
              fontWeight: isToday || selected ? FontWeight.w900 : FontWeight.w600,
              height: 1.2,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }

  Widget _dateGrid() {
    const names = ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];
    final sunday = _shift(_day, -(_day.weekday % 7));
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: _dayCell(
              _shift(sunday, i),
              '${names[i]}\n${_shift(sunday, i).day}',
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final texts = MaterialLocalizations.of(context);
    final isToday = _isToday;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Calendar'),
        actions: [
          TextButton.icon(
            onPressed: isToday ? null : () => _select(DateTime.now()),
            icon: const Icon(Icons.today_rounded),
            label: const Text('Today'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragEnd: (details) {
          final velocity = details.primaryVelocity ?? 0;
          if (velocity.abs() < 250) return;
          _move(velocity < 0 ? 1 : -1);
        },
        child: ListView(
        controller: _pageController,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
            decoration: BoxDecoration(
              color: context.cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: context.cs.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous day',
                      onPressed: () => _move(-1),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            texts.formatFullDate(_day),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            'Swipe left or right to change day',
                            style: TextStyle(
                              color: context.cs.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next day',
                      onPressed: () => _move(1),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                _dateGrid(),
              ],
            ),
          ),
          if (isToday)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: OutlinedButton.icon(
                onPressed: _wakeupAdjusted ? null : _wakeUpAndAdjust,
                icon: const Icon(Icons.wb_sunny_rounded),
                label: Text(_wakeupAdjusted ? 'Today’s schedule adjusted' : 'I’m awake — adjust my day'),
              ),
            ),
          const SizedBox(height: 8),
          
Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    SectionTitle(
      'Your schedule',
      icon: Icons.event_note_rounded,
    ),
    const SizedBox(height: 14),
    Align(
      alignment: Alignment.centerLeft,
      child: FilledButton.tonalIcon(
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => RoutinesScreen(
                userId: widget.userId,
              ),
            ),
          );
        },
        icon: const Icon(Icons.repeat_rounded, size: 19),
        label: const Text(
          'Manage routines',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13,
          ),
        ),
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 13,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
        ),
      ),
    ),
  ],
),
          const SizedBox(height: 16),
          if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Center(
                child: Text(
                  'Nothing scheduled for this day. Tap + to add a time block.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.cs.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          _timelineGrid(),
          const SizedBox(height: 24),
        ],
        ),
      ),
    );
  }
}
