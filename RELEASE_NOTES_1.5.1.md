# DayBloom 1.5.1 — Phase 1 stabilization

## Calendar

- Reworked the timeline into a fixed-width time-label column and a separately scrollable timeline viewport.
- Today's timeline automatically scrolls to a position near the current time when it is available.
- Fixed the first-hour label so it is not drawn partly above the timeline.
- Preserved side-by-side overlapping blocks, the red current-time line, and tap-empty-space-to-add.
- Removed the page-wide horizontal swipe recognizer that could compete with vertical scrolling. Date arrows remain available.

## I'm awake

- Added a real preview of proposed block times.
- Blocks can be selected or deselected individually.
- No schedule changes are applied until **Apply selected changes** is pressed.
- Undo restores the original day's schedule.

## Tests and build

- Added unit tests for overlapping and non-overlapping timeline layout.
- GitHub Actions now runs `flutter test` for the complete test suite.
- Task lists apply to tasks only. Calendar blocks retain their independent categories.

## Validation limitation

Flutter and Dart are not installed in the authoring environment. The project has not been compiled here. The GitHub Actions workflow must pass before installing the APK.
