import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// All platform notification setup and scheduling lives here so plugin API
/// updates remain isolated from the planner screens and database.
class DayBloomNotifications {
  DayBloomNotifications._();
  static final DayBloomNotifications instance = DayBloomNotifications._();
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    tz_data.initializeTimeZones();
    try {
      final zoneName = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zoneName));
    } catch (_) {
      // Keep the timezone package default if the device does not expose a name.
    }
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    );
    await _plugin.initialize(settings);
    _initialized = true;
  }

  Future<bool> notificationsEnabled() async {
    await initialize();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.areNotificationsEnabled() ?? true;
  }

  Future<void> syncItems({required List<Map<String, Object?>> tasks,
      required List<Map<String, Object?>> blocks}) async {
    await initialize();
    for (final task in tasks) {
      if (task['reminder_enabled'] == 1 && task['deadline'] != null) {
        await scheduleDeadline(
          id: task['id'] as int, title: task['title'] as String,
          deadline: task['deadline'] as String,
          time: task['reminder_time'] as String? ?? '09:00',
          daysBefore: task['reminder_days_before'] as int? ?? 0);
      } else {
        await cancelTask(task['id'] as int);
      }
    }
    for (final block in blocks) {
      final id = block['id'] as int;
      if (block['reminder_enabled'] == 1) {
        await scheduleBlock(
          id: id, title: block['title'] as String, date: block['date'] as String,
          startMinute: block['start_min'] as int,
          minutesBefore: block['reminder_min'] as int? ?? 10,
          repeat: block['repeat'] as String? ?? 'none',
          repeatDays: block['repeat_days'] as String? ?? '');
      } else {
        await cancelBlock(id);
      }
    }
  }

  Future<bool> requestPermission() async {
    await initialize();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final granted = await android?.requestNotificationsPermission();
    return granted ?? true;
  }

  int _id(int kind, int itemId) => (kind * 1000000 + itemId) & 0x7fffffff;

  NotificationDetails get _details => const NotificationDetails(
    android: AndroidNotificationDetails(
      'daybloom_gentle_reminders',
      'DayBloom reminders',
      channelDescription: 'Gentle reminders for your plans and deadlines.',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    ),
    iOS: DarwinNotificationDetails(),
  );

  Future<void> scheduleBlock({required int id, required String title,
      required String date, required int startMinute, int minutesBefore = 10,
      String repeat = 'none', String repeatDays = ''}) async {
    await initialize();
    await cancelBlock(id);
    final baseDay = DateTime.parse(date);
    final minuteOfDay = startMinute - minutesBefore;
    final reminderHour = (minuteOfDay ~/ 60) % 24;
    final reminderMinute = minuteOfDay % 60;
    if (repeat == 'daily') {
      var first = DateTime(baseDay.year, baseDay.month, baseDay.day,
        reminderHour, reminderMinute);
      while (!first.isAfter(DateTime.now())) { first = first.add(const Duration(days: 1)); }
      await _plugin.zonedSchedule(
        _id(3, id), 'Your $title session starts soon',
        'Your $title session starts in $minutesBefore minutes.',
        tz.TZDateTime.from(first, tz.local), _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
      );
      return;
    }
    if (repeat == 'weekly') {
      final days = repeatDays.isEmpty ? <int>{baseDay.weekday} :
        repeatDays.split(',').where((v) => v.isNotEmpty).map(int.parse).toSet();
      for (final weekday in days) {
        var next = DateTime(baseDay.year, baseDay.month, baseDay.day,
          reminderHour, reminderMinute);
        while (next.weekday != weekday || !next.isAfter(DateTime.now())) {
          next = next.add(const Duration(days: 1));
        }
        await _plugin.zonedSchedule(
          _id(4, id * 10 + weekday), 'Your $title session starts soon',
          'Your $title session starts in $minutesBefore minutes.',
          tz.TZDateTime.from(next, tz.local), _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        );
      }
      return;
    }
    final reminder = DateTime(baseDay.year, baseDay.month, baseDay.day,
      startMinute ~/ 60, startMinute % 60).subtract(Duration(minutes: minutesBefore));
    if (!reminder.isAfter(DateTime.now())) return;
    await _plugin.zonedSchedule(
      _id(1, id), 'Your $title session starts soon',
      'Your $title session starts in $minutesBefore minutes.',
      tz.TZDateTime.from(reminder, tz.local), _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  Future<void> scheduleDeadline({required int id, required String title,
      required String deadline, required String time, int daysBefore = 0}) async {
    await initialize();
    await cancelTask(id);
    final date = DateTime.parse(deadline).subtract(Duration(days: daysBefore));
    final parts = time.split(':');
    final reminder = DateTime(date.year, date.month, date.day,
      int.parse(parts[0]), int.parse(parts[1]));
    if (!reminder.isAfter(DateTime.now())) return;
    await _plugin.zonedSchedule(
      _id(2, id), 'A gentle deadline reminder',
      '“$title” is due ${daysBefore == 1 ? 'tomorrow' : 'today'}.',
      tz.TZDateTime.from(reminder, tz.local), _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  Future<void> scheduleEveningReview(String time, {bool enabled = true}) async {
    await initialize();
    const id = 300000000;
    await _plugin.cancel(id);
    if (!enabled) return;
    final parts = time.split(':');
    final now = tz.TZDateTime.now(tz.local);
    var next = tz.TZDateTime(tz.local, now.year, now.month, now.day,
      int.parse(parts[0]), int.parse(parts[1]));
    if (!next.isAfter(now)) next = next.add(const Duration(days: 1));
    await _plugin.zonedSchedule(
      id, 'A little time to review your day',
      'Take a moment to move anything you still need to do.',
      next, _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  Future<void> cancelBlock(int id) async {
    await initialize();
    await _plugin.cancel(_id(1, id));
    await _plugin.cancel(_id(3, id));
    for (var day = 1; day <= 7; day++) { await _plugin.cancel(_id(4, id * 10 + day)); }
  }
  Future<void> cancelTask(int id) async { await initialize(); await _plugin.cancel(_id(2, id)); }
}
