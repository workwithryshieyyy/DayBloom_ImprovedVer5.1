
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../db.dart';
import '../theme.dart';
import '../widgets.dart';
import '../notifications.dart';
import '../undo.dart';
import '../validators.dart';
import 'auth_screen.dart';
import 'trash_screen.dart';
import 'end_of_day_review_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.userId});

  final int userId;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Map<String, Object?>? _user;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final user = await AppDb.instance.user(widget.userId);
    if (mounted) setState(() => _user = user);
  }

  Future<void> _pickTime(String column) async {
    final current = _user?[column] as String? ?? '20:30';
    final parts = current.split(':');

    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.parse(parts[0]),
        minute: int.parse(parts[1]),
      ),
    );

    if (picked == null) return;

    final value =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';

    await AppDb.instance.updateUser(
      widget.userId,
      {column: value},
    );

    if (column == 'review_time') {
      await DayBloomNotifications.instance.scheduleEveningReview(
        value,
        enabled: _user?['review_enabled'] != 0,
      );
    }

    await _load();
  }

  Future<void> _setDark(bool enabled) async {
    await AppDb.instance.updateUser(
      widget.userId,
      {'dark': enabled ? 1 : 0},
    );

    themeMode.value =
        enabled ? ThemeMode.dark : ThemeMode.light;

    await _load();
  }

  Future<void> _setReviewEnabled(bool enabled) async {
    await AppDb.instance.updateUser(
      widget.userId,
      {'review_enabled': enabled ? 1 : 0},
    );

    var allowed = true;

    if (enabled) {
      allowed =
          await DayBloomNotifications.instance.requestPermission();
    }

    await DayBloomNotifications.instance.scheduleEveningReview(
      _user?['review_time'] as String? ?? '20:30',
      enabled: enabled && allowed,
    );

    if (!allowed && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Allow notifications in Android settings to receive reminders.',
          ),
        ),
      );
    }

    await _load();
  }

  Future<void> _requestNotifications() async {
    final allowed =
        await DayBloomNotifications.instance.requestPermission();

    if (allowed) {
      await DayBloomNotifications.instance.scheduleEveningReview(
        _user?['review_time'] as String? ?? '20:30',
        enabled: _user?['review_enabled'] != 0,
      );

      await DayBloomNotifications.instance.syncItems(
        tasks: await AppDb.instance.tasks(
          widget.userId,
          includeAll: true,
        ),
        blocks: await AppDb.instance.allActivities(widget.userId),
      );
    }

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          allowed
              ? 'Notifications are enabled.'
              : 'Notifications are still turned off in Android settings.',
        ),
      ),
    );
  }

  Future<void> _setPalette(String? value) async {
    if (value == null) return;

    await AppDb.instance.updateUser(
      widget.userId,
      {'palette': value},
    );

    themePalette.value = value;
    await _load();
  }

  Future<void> _pickPhoto() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 85,
    );

    if (file == null) return;

    final bytes = await file.readAsBytes();

    await AppDb.instance.updateUser(
      widget.userId,
      {'photo': bytes},
    );

    notifyDataChanged();
    await _load();
  }

  Future<void> _removePhoto() async {
    await AppDb.instance.updateUser(
      widget.userId,
      {'photo': null},
    );

    notifyDataChanged();
    await _load();
  }

  Future<void> _photoOptions() async {
    final hasPhoto = _user?['photo'] != null;

    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('Choose a photo'),
              onTap: () => Navigator.pop(context, 'pick'),
            ),
            if (hasPhoto)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: const Text('Remove photo'),
                onTap: () => Navigator.pop(context, 'remove'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (choice == 'pick') await _pickPhoto();
    if (choice == 'remove') await _removePhoto();
  }

  Future<void> _editName() async {
    final controller = TextEditingController(
      text: _user?['name'] as String? ?? '',
    );

    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit your name'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            validator: validateName,
            decoration: const InputDecoration(
              labelText: 'Name',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    final name = controller.text.trim();
    controller.dispose();

    if (saved != true) return;

    await AppDb.instance.updateUser(
      widget.userId,
      {'name': name},
    );

    notifyDataChanged();
    await _load();
  }

  Future<void> _logout() async {
    await AppDb.instance.logout();
    themeMode.value = ThemeMode.light;

    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => const AuthScreen(),
      ),
      (route) => false,
    );
  }

  Future<void> _switchAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Switch account?'),
        content: const Text(
          'You will be returned to the login screen, where you can sign in using another account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );

    if (confirmed == true) await _logout();
  }

  Future<void> _deleteAccount() async {
    final controller = TextEditingController();

    final password = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete your account?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This permanently deletes your account and its data from this phone. This cannot be undone. Enter your password to confirm.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, controller.text),
            child: const Text('Delete account'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (password == null) return;

    final valid = await AppDb.instance.verifyPassword(
      widget.userId,
      password,
    );

    if (!mounted) return;

    if (!valid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Incorrect password. Your account was not deleted.',
          ),
        ),
      );
      return;
    }

    await AppDb.instance.deleteAccount(widget.userId);
    themeMode.value = ThemeMode.light;

    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => const AuthScreen(),
      ),
      (route) => false,
    );
  }

  Widget _sectionHeading(
    String title,
    String subtitle,
    IconData icon,
  ) {
    final cs = context.cs;

    return Padding(
      padding: const EdgeInsets.only(
        top: 25,
        bottom: 11,
        left: 2,
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: cs.primaryContainer,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              icon,
              color: cs.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard(List<Widget> children) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (int i = 0; i < children.length; i++) ...[
            children[i],
            if (i != children.length - 1)
              const Divider(
                height: 1,
                indent: 64,
                endIndent: 15,
              ),
          ],
        ],
      ),
    );
  }

  Widget _settingRow({
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
    bool destructive = false,
  }) {
    final cs = context.cs;

    return ListTile(
      onTap: onTap,
      minVerticalPadding: 9,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 3,
      ),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: destructive
              ? cs.errorContainer
              : cs.primaryContainer,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(
          icon,
          size: 20,
          color: destructive ? cs.error : cs.primary,
        ),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w800,
          color: destructive ? cs.error : null,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
      trailing: trailing ??
          Icon(
            Icons.chevron_right_rounded,
            color: cs.onSurfaceVariant,
            size: 22,
          ),
    );
  }

  Widget _timeValue(String value) {
    final cs = context.cs;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 11,
        vertical: 7,
      ),
      decoration: BoxDecoration(
        color: cs.primaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        value,
        style: TextStyle(
          color: cs.primary,
          fontWeight: FontWeight.w900,
          fontSize: 13,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final u = _user;

    if (u == null) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    final name = u['name'] as String? ?? 'DayBloom user';
    final email = u['email'] as String? ?? '';
    final photo = u['photo'];

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 120),
      children: [
        const Text(
          'Profile',
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'Your account and app preferences.',
          style: TextStyle(
            fontSize: 13,
            color: cs.onSurfaceVariant,
          ),
        ),

        const SizedBox(height: 18),

        // Profile header
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Row(
              children: [
                GestureDetector(
                  onTap: _photoOptions,
                  child: Stack(
                    children: [
                      Container(
                        width: 58,
                        height: 58,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [
                              cs.primary,
                              cs.secondary,
                            ],
                          ),
                          image: photo == null
                              ? null
                              : DecorationImage(
                                  image: MemoryImage(
                                    photo as Uint8List,
                                  ),
                                  fit: BoxFit.cover,
                                ),
                        ),
                        child: photo == null
                            ? Text(
                                name.isEmpty
                                    ? '?'
                                    : name[0].toUpperCase(),
                                style: TextStyle(
                                  color: cs.onPrimary,
                                  fontSize: 25,
                                  fontWeight: FontWeight.w900,
                                ),
                              )
                            : null,
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: cs.surface,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: cs.outlineVariant,
                            ),
                          ),
                          child: Icon(
                            Icons.edit_rounded,
                            size: 12,
                            color: cs.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        // ACCOUNT
        _sectionHeading(
          'Account',
          'Manage your account and access',
          Icons.person_rounded,
        ),
        _sectionCard([
          _settingRow(
            icon: Icons.badge_rounded,
            title: 'Edit name',
            onTap: _editName,
          ),
          _settingRow(
            icon: Icons.delete_sweep_rounded,
            title: 'Recently deleted',
            subtitle: 'Restore deleted items',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => TrashScreen(
                    userId: widget.userId,
                  ),
                ),
              );
            },
          ),
          _settingRow(
            icon: Icons.notifications_outlined,
            title: 'Notification permission',
            subtitle: 'Manage DayBloom notifications',
            onTap: _requestNotifications,
          ),
          _settingRow(
            icon: Icons.logout_rounded,
            title: 'Log out',
            onTap: _logout,
          ),
          _settingRow(
            icon: Icons.switch_account_rounded,
            title: 'Switch account',
            subtitle: 'Sign in using another account',
            onTap: _switchAccount,
          ),
          _settingRow(
            icon: Icons.person_remove_alt_1_rounded,
            title: 'Delete account',
            destructive: true,
            onTap: _deleteAccount,
          ),
        ]),

        // DAILY SCHEDULE
        _sectionHeading(
          'Daily Schedule',
          'Set up your everyday routine',
          Icons.schedule_rounded,
        ),
        _sectionCard([
          _settingRow(
            icon: Icons.wb_sunny_rounded,
            title: 'Wake-up time',
            trailing: _timeValue(
              u['wake_time'] as String? ?? '06:00',
            ),
            onTap: () => _pickTime('wake_time'),
          ),
          _settingRow(
            icon: Icons.bedtime_rounded,
            title: 'Sleep time',
            trailing: _timeValue(
              u['sleep_time'] as String? ?? '22:00',
            ),
            onTap: () => _pickTime('sleep_time'),
          ),
          _settingRow(
            icon: Icons.nightlight_round,
            title: 'End-of-day review',
            subtitle: 'Review unfinished tasks and plans',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => EndOfDayReviewScreen(
                    userId: widget.userId,
                  ),
                ),
              );
            },
          ),
          _settingRow(
            icon: Icons.notifications_active_outlined,
            title: 'Evening review reminder',
            trailing: Switch(
              value: u['review_enabled'] != 0,
              onChanged: _setReviewEnabled,
            ),
            onTap: () => _setReviewEnabled(
              u['review_enabled'] == 0,
            ),
          ),
          _settingRow(
            icon: Icons.alarm_rounded,
            title: 'Reminder time',
            trailing: _timeValue(
              u['review_time'] as String? ?? '20:30',
            ),
            onTap: () => _pickTime('review_time'),
          ),
        ]),

        // APPEARANCE
        _sectionHeading(
          'Appearance',
          'Make DayBloom look the way you like',
          Icons.palette_rounded,
        ),
        _sectionCard([
          _settingRow(
            icon: Icons.dark_mode_rounded,
            title: 'Dark mode',
            trailing: Switch(
              value: u['dark'] == 1,
              onChanged: _setDark,
            ),
            onTap: () => _setDark(u['dark'] != 1),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              14,
              13,
              14,
              15,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    Icons.color_lens_rounded,
                    color: cs.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'App color',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Choose your preferred color theme',
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 115,
                  child: DropdownButtonFormField<String>(
                    initialValue: themePalette.value,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    items: [
                      for (final entry in paletteLabels.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(
                            entry.value,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _setPalette,
                  ),
                ),
              ],
            ),
          ),
        ]),

        const SizedBox(height: 28),
        Center(
          child: Text(
            'DayBloom • Bloom through your busiest days',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}
