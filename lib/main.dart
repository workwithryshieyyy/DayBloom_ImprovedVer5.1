import 'package:flutter/material.dart';
import 'db.dart';
import 'theme.dart';
import 'notifications.dart';
import 'screens/auth_screen.dart';
import 'screens/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DayBloomNotifications.instance.initialize();
  final userId = await AppDb.instance.currentUserId();
  if (userId != null) {
    await loadThemeFor(userId);
    // Notification problems must never stop the app from opening.
    try {
      final user = await AppDb.instance.user(userId);
      await DayBloomNotifications.instance.scheduleEveningReview(
        user['review_time'] as String? ?? '20:30', enabled: user['review_enabled'] != 0);
      if (await DayBloomNotifications.instance.notificationsEnabled()) {
        await DayBloomNotifications.instance.syncItems(
          tasks: await AppDb.instance.tasks(userId, includeAll: true),
          blocks: await AppDb.instance.allActivities(userId));
      }
    } catch (e) {
      debugPrint('Notification sync failed: $e');
    }
  }
  runApp(DayBloomApp(userId: userId));
}

class DayBloomApp extends StatelessWidget {
  const DayBloomApp({super.key, this.userId});
  final int? userId;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: themePalette,
      builder: (context, palette, _) => ValueListenableBuilder<ThemeMode>(
      valueListenable: themeMode,
      builder: (context, mode, _) => MaterialApp(
        title: 'DayBloom',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: mode,
        home: userId == null ? const AuthScreen() : HomeShell(userId: userId!),
      ),
    ));
  }
}
