
import 'package:flutter/material.dart';
import '../db.dart';
import '../theme.dart';
import '../undo.dart';
import '../notifications.dart';
import '../validators.dart';
import 'activity_form_screen.dart';
import 'task_form_screen.dart';
import 'calendar_screen.dart';
import 'dashboard_screen.dart';
import 'progress_screen.dart';
import 'settings_screen.dart';
import 'tasks_screen.dart';
import 'end_of_day_review_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.userId});

  final int userId;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  bool _checkingOnboarding = true;

  @override
  void initState() {
    super.initState();
    _checkOnboarding();
    AppDb.instance.purgeOldTrash();
  }

  Future<void> _quickAdd() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.add_task_rounded),
              title: const Text('Add a task'),
              subtitle: const Text('Something you need to do'),
              onTap: () => Navigator.pop(c, 'task'),
            ),
            ListTile(
              leading: const Icon(Icons.schedule_rounded),
              title: const Text('Add a time block'),
              subtitle: const Text(
                'Set time aside on your calendar',
              ),
              onTap: () => Navigator.pop(c, 'block'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (choice == null || !mounted) return;

    final screen = choice == 'task'
        ? TaskFormScreen(userId: widget.userId)
        : ActivityFormScreen(
            userId: widget.userId,
            date: dateKey(DateTime.now()),
          );

    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => screen),
    );

    notifyDataChanged();
  }

  Future<void> _checkOnboarding() async {
    try {
      // Do not block access to the app with the welcome tutorial.
      await AppDb.instance.completeOnboarding(widget.userId);
    } catch (_) {
      // A tutorial status issue should never trap the user
      // outside the main planner.
    }

    if (!mounted) return;

    setState(() {
      _checkingOnboarding = false;
    });
  }

  Future<void> _finishOnboarding() async {
    await AppDb.instance.completeOnboarding(widget.userId);

    final user = await AppDb.instance.user(widget.userId);

    if (user['review_enabled'] != 0) {
      final allowed =
          await DayBloomNotifications.instance.requestPermission();

      await DayBloomNotifications.instance.scheduleEveningReview(
        user['review_time'] as String? ?? '20:30',
        enabled: allowed,
      );
    }

    if (!mounted) return;

    setState(() {
      _checkingOnboarding = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingOnboarding) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    final pages = [
      DashboardScreen(
        userId: widget.userId,
        onOpenProgress: () => setState(() => _index = 3),
        onOpenCalendar: () => setState(() => _index = 1),
        onOpenTasks: () => setState(() => _index = 2),
        onOpenReview: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => EndOfDayReviewScreen(
                userId: widget.userId,
              ),
            ),
          );
        },
      ),
      CalendarScreen(userId: widget.userId),
      TasksScreen(userId: widget.userId),
      ProgressScreen(userId: widget.userId),
      SettingsScreen(userId: widget.userId),
    ];

    return Scaffold(
      body: SafeArea(
        child: pages[_index],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _quickAdd,
        tooltip: 'Add a task or time block',
        child: const Icon(Icons.add_rounded),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          setState(() => _index = i);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month_rounded),
            label: 'Calendar',
          ),
          NavigationDestination(
            icon: Icon(Icons.task_alt_outlined),
            selectedIcon: Icon(Icons.task_alt_rounded),
            label: 'Tasks',
          ),
          NavigationDestination(
            icon: Icon(Icons.local_florist_outlined),
            selectedIcon: Icon(Icons.local_florist_rounded),
            label: 'Progress',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
