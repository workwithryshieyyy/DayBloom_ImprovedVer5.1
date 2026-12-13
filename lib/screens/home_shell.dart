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
  bool _needsOnboarding = false;
  int? _selectedTaskListId;
  final GlobalKey<CalendarScreenState> _calendarKey = GlobalKey<CalendarScreenState>();

  @override
  void initState() {
    super.initState();
    _checkOnboarding();
    AppDb.instance.purgeOldTrash();
  }


  void _taskSaved(String result) {
    setState(() => _index = 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(result == 'created' ? 'Task saved!' : 'Task updated!'),
          behavior: SnackBarBehavior.floating,
        ));
    });
  }

  Future<void> _quickAdd() async {
    // Calendar tab: only time blocks can be added here.
    if (_index == 1) {
      await _calendarKey.currentState?.addTimeBlock();
      return;
    }
    // Tasks tab: only tasks can be added here.
    if (_index == 2) {
      final result = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => TaskFormScreen(
            userId: widget.userId,
            initialListId: _selectedTaskListId,
          ),
        ),
      );
      if (!mounted) return;
      notifyDataChanged();
      if (result != null) _taskSaved(result);
      return;
    }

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
              subtitle: const Text('Set time aside on your calendar'),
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
        : ActivityFormScreen(userId: widget.userId, date: dateKey(DateTime.now()));
    final result = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => screen));
    notifyDataChanged();
    if (choice == 'task' && result != null) _taskSaved(result);
  }

  Future<void> _checkOnboarding() async {
    final user = await AppDb.instance.user(widget.userId);
    if (!mounted) return;
    setState(() {
      _needsOnboarding = user['onboarding_done'] != 1;
      _checkingOnboarding = false;
    });
  }

  Future<void> _finishOnboarding() async {
    await AppDb.instance.completeOnboarding(widget.userId);
    // Enter the app first, so a notification problem can never trap the user
    // on the welcome screen.
    if (!mounted) return;
    setState(() => _needsOnboarding = false);
    try {
      final user = await AppDb.instance.user(widget.userId);
      if (user['review_enabled'] != 0) {
        final allowed = await DayBloomNotifications.instance.requestPermission();
        await DayBloomNotifications.instance.scheduleEveningReview(
          user['review_time'] as String? ?? '20:30', enabled: allowed);
      }
    } catch (e) {
      debugPrint('Notification setup failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingOnboarding) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_needsOnboarding) {
      return OnboardingScreen(onComplete: _finishOnboarding);
    }

    final pages = [
      DashboardScreen(
        userId: widget.userId,
        onOpenProgress: () => setState(() => _index = 3),
        onOpenCalendar: () => setState(() => _index = 1),
        onOpenTasks: () => setState(() => _index = 2),
        onOpenReview: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => EndOfDayReviewScreen(userId: widget.userId))),
        onTaskSaved: _taskSaved,
      ),
      CalendarScreen(key: _calendarKey, userId: widget.userId),
      TasksScreen(
        userId: widget.userId,
        onTaskSaved: _taskSaved,
        onSelectedListChanged: (id) => _selectedTaskListId = id,
      ),
      ProgressScreen(userId: widget.userId),
      SettingsScreen(userId: widget.userId),
    ];
    return Scaffold(
      body: SafeArea(child: pages[_index]),
      // Quick add only on Home, Calendar and Tasks (not Progress or Profile).
      floatingActionButton: _index <= 2
          ? FloatingActionButton(
              onPressed: _quickAdd,
              tooltip: _index == 1
                  ? 'Add a time block'
                  : _index == 2
                      ? 'Add a task'
                      : 'Add a task or time block',
              child: const Icon(Icons.add_rounded),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              selectedIcon: Icon(Icons.calendar_month_rounded),
              label: 'Calendar'),
          NavigationDestination(
              icon: Icon(Icons.task_alt_outlined),
              selectedIcon: Icon(Icons.task_alt_rounded),
              label: 'Tasks'),
          NavigationDestination(
              icon: Icon(Icons.local_florist_outlined),
              selectedIcon: Icon(Icons.local_florist_rounded),
              label: 'Progress'),
          NavigationDestination(
              icon: Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(Icons.person_rounded),
              label: 'Profile'),
        ],
      ),
    );
  }
}

class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key, required this.onComplete});
  final VoidCallback onComplete;

  Widget _step(BuildContext context, IconData icon, String title, String body) {
    final cs = context.cs;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                  color: cs.primaryContainer, borderRadius: BorderRadius.circular(18)),
              child: Icon(icon, color: cs.primary, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 5),
                  Text(body, style: TextStyle(fontSize: 15, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
          children: [
            Container(
              width: 82,
              height: 82,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [cs.primary, cs.secondary])),
              child: Icon(Icons.local_florist_rounded, color: cs.onPrimary, size: 44),
            ),
            const SizedBox(height: 18),
            const Text('Welcome to DayBloom',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Text(
              'A gentle guide to planning your day. You do not have to finish everything to make progress.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 18),
            _step(context, Icons.calendar_month_rounded, 'Plan when it works for you',
                'Add time blocks in Calendar and choose the days they repeat.'),
            _step(context, Icons.battery_charging_full_rounded, 'Check your energy',
                'Choose Low, Moderate, or High. DayBloom uses this to make gentler or more focused suggestions.'),
            _step(context, Icons.healing_rounded, 'Adjust when plans change',
                'Tap “I’m awake” on your Calendar if you start late. DayBloom suggests an adjusted day that you can edit, and your schedule changes only after you confirm.'),
            _step(context, Icons.spa_rounded, 'Progress is not perfection',
                'Your Progress page highlights completed tasks and your energy patterns.'),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: onComplete,
              icon: const Icon(Icons.arrow_forward_rounded),
              label: const Text('Let’s get started'),
            ),
          ],
        ),
      ),
    );
  }
}
