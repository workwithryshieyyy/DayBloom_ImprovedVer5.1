# DayBloom 1.7.0 code review notes

## Source of truth

This build was made from the uploaded `DayBloom_Improvedver4.zip` project. No older project archive was used as a replacement source.

## Changes

- Database schema advanced from version 15 to version 17.
- Existing task categories are converted into same-named per-user lists, preserving task IDs and category-to-list assignment. Empty legacy Inbox rows are removed.
- New accounts no longer receive an automatic Inbox. Registration asks for the first list name.
- Lists now store color and icon; users can reorder them and select a destination when deleting.
- Tasks store optional tags and deadline reminder preferences.
- Activities store per-item reminder settings; time-block categories remain independent of task lists.
- Added routine templates and a helper that checks occupied awake-day time without double-counting overlaps.
- Added End-of-Day Review eligibility rules and per-item move/leave choices.
- Recently deleted stores list payloads and restores task assignments.
- Added `lib/notifications.dart` as the single notification implementation file.
- Added `tool/patch_android.py` and wired it into GitHub Actions after Android platform generation.
- Added logic tests for legacy category mapping, review eligibility, and overload detection.

## Checks performed here

- Read the text source and project configuration files from the uploaded ZIP before editing. Font files are binary assets and were preserved unchanged.
- Parsed `pubspec.yaml` and `.github/workflows/build-apk.yml` as YAML.
- Checked relative Dart imports for missing files.
- Checked bracket/string/comment delimiter balance across all Dart source and test files.
- Ran the Android patch script against a temporary Groovy Gradle fixture. It inserted notification permissions, receivers, and core-library desugaring configuration.

## Not verified here

The environment does not have Flutter or Dart installed. `flutter pub get`, `flutter analyze`, `flutter test`, and `flutter build apk --release` have not been executed. GitHub Actions is required for actual compilation and test verification. Real-device testing is also required for notification timing, permission behavior, database upgrade, and the Calendar's visual layout.
