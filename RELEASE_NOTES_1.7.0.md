# DayBloom 1.7.0 — Full planner feature build

- Stabilized the Calendar timeline and added safe top/bottom padding for endpoint hour labels.
- Added task list category migration with no task ID changes, first-list creation for new accounts, list appearance, ordering, destination-aware deletion, and restore.
- Added optional task tags.
- Added timeline quick-create, next-free-time placement, routine templates, and overload detection.
- Added local notifications for time blocks, task deadlines, and the configurable evening review reminder.
- Added End-of-Day Review with per-item selection, date choice, recurring/deadline exclusions, and Undo.
- Extended Recently deleted to include lists.
- Kept Calendar categories separate from task lists and preserved Profile name/photo/account controls.
- Added Android manifest/Gradle patch script for generated Android projects.
- Added tests for category-to-list mapping, carry-over eligibility, and overload detection.

## Validation

Flutter/Dart are not installed in the authoring environment. YAML, imports, Dart delimiter balance, and the Android patch script were checked, but the Flutter analyzer, test suite, and APK build still need to pass in GitHub Actions.
