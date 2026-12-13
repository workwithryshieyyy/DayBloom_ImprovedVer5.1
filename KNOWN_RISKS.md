# DayBloom 1.7.0 — Known risks and build troubleshooting

1. **No local Flutter compilation was possible.** This environment does not contain Flutter or Dart. The ZIP has not been compiled here. GitHub Actions must pass `flutter analyze`, `flutter test`, and the release APK build before treating it as release-ready.
2. **Notification plugin and generated Android Gradle compatibility.** The notification package versions are pinned and `tool/patch_android.py` patches both Groovy and Kotlin Gradle files, but the first GitHub build is the real integration test. If it fails, send the first Gradle error and the failed step.
3. **Notification permission is user-controlled.** Android 13 and newer require permission. If permission is denied, notifications will not appear until allowed in Android settings. Existing reminders may need to be edited again after permission is granted.
4. **Inexact scheduling.** Notifications use Android's inexact scheduling mode to avoid requesting exact-alarm access. Android may deliver them a little later than the selected time, especially in battery-saving modes.
5. **Recurring reminders.** Daily and weekly block reminders are scheduled with repeating local notifications. Verify each selected weekday on-device, including after reboot.
6. **Timezone changes.** The timezone is read when the app initializes. If the device timezone changes while DayBloom remains open, restart the app before relying on newly scheduled reminders.
7. **SQLite migration must be tested against a real existing install.** The migration preserves task rows and assigns tasks by their old category. Test on a copy of existing data before uninstalling or replacing your only copy.
8. **End-of-Day Review scope.** The review intentionally excludes recurring tasks/blocks and tasks with deadlines. It includes one-time tasks scheduled for today and one-time blocks on today's date.
9. **Timeline needs device testing.** Confirm the first and last hour labels, internal vertical scrolling, block hit targets, and current-time auto-positioning on a smaller phone and a larger phone.
10. **Local-only storage.** Uninstalling DayBloom or losing the device can remove the local SQLite database. Google Drive backup is intentionally deferred.

## Exactly what to send if GitHub Actions fails

Send all of the following:

- The ZIP name: `DayBloom_1.7.0_Complete.zip`.
- The failed workflow run link or a screenshot showing the failed step.
- The exact failed step name (for example, **Get dependencies**, **Analyze Dart source**, **Run all project tests**, or **Build release APK**).
- The full error text starting at the first meaningful `Error:`, `FAILURE:`, or `Execution failed` line, plus roughly 10 lines immediately before it and the rest of that failure section.
- For a Dart error, include the file path, line number, and column shown in the log.
- For a test failure, include the test name and the complete expected/actual output.

Do not send only the red X or only the final `BUILD FAILED` line. The first meaningful error is usually what identifies the fix.
