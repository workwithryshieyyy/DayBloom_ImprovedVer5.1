# DayBloom 1.7.0 — Personal planner build

DayBloom is a cozy, local-first Flutter planner for balancing work, school, activities, routines, and personal time. It stores planner data on the device with SQLite. Google Drive backup is intentionally not included.

## Create a new GitHub repository and build the APK

1. Sign in to GitHub and click the **+** button, then **New repository**.
2. Name it `DayBloom`. Choose **Public** or **Private**, then click **Create repository**.
3. Download and extract the DayBloom project ZIP on your computer.
4. Open the extracted project folder. You should see `pubspec.yaml`, `lib`, `assets`, `test`, `.github`, and `tool`.
5. On your new GitHub repository page, choose **Add file → Upload files**.
6. Drag the *contents* of the extracted project folder into the upload area. Do not upload the ZIP itself and do not put the project inside an extra nested folder.
7. Scroll down, enter a commit message such as `Upload DayBloom`, and click **Commit changes**.
8. Open the repository's **Actions** tab. The **Build DayBloom APK** workflow should start automatically.
9. Open the newest workflow run. The job runs Dart analysis, all Flutter tests, generates Android files if needed, applies the notification setup script, and builds the release APK.
10. Wait for the job to finish with a green check. Scroll to **Artifacts** and download **DayBloom-APK**.
11. Extract the downloaded artifact ZIP. It contains `app-release.apk`.
12. Transfer `app-release.apk` to your Android phone and install it. If Android asks, allow installation from the browser or file manager you used.

If the workflow fails, open the failed job and copy the first meaningful error together with about 10 lines before it and the rest of that failure section. Send the failed step name and the complete text, not only a screenshot of the red X.

## Included features

### Phase 1 — Stability and Calendar
- Fixed-width time-label column and independently scrolling timeline.
- Added top and bottom timeline breathing room so the first and last hour labels are fully visible, including 6:00 AM and 10:00 PM.
- Today's timeline positions near the current time. The red now line, overlapping side-by-side blocks, and empty-slot tap remain.
- Empty timeline taps open a quick-create sheet with title, Calendar category, duration buttons, and More options.
- I'm awake previews selected changes before applying them. Undo remains available.

### Phase 2 — Task lists
- Lists replace task categories for task organization. Calendar block categories remain separate.
- Existing task categories migrate into same-named lists while preserving task IDs and assignments.
- New accounts are asked to create their first list instead of receiving an automatic Inbox.
- Lists can be created, renamed, recolored, assigned an icon, reordered, and deleted. Deleting a list asks where its tasks should move.
- Optional task tags are supported.

### Phase 3 — Easier time blocking
- Quick-create durations: 15, 30, 45, 60, and 120 minutes.
- New blocks are placed at the next available time from the selected slot.
- Save a block as a routine template and add a saved routine to the next free slot in one tap.
- A gentle message appears when scheduled blocks fill at least 80% of the user's awake day. Overlapping minutes are not double-counted.

### Phase 4 — Notifications
- Local notifications are isolated in `lib/notifications.dart`.
- Time-block reminders are individually configurable, defaulting to 10 minutes before.
- Task deadline reminders can be enabled per task, defaulting to 9:00 AM, with same-day or day-before timing and a custom time.
- Evening review reminder defaults to 8:30 PM and can be turned off or changed in Profile.
- Android manifest receivers, notification permissions, and core-library desugaring are added by `tool/patch_android.py` after `flutter create`.

### Phase 5 — End-of-Day Review
- Manual access from Home and Profile, plus the optional evening notification.
- Lists unfinished one-time tasks without deadlines and unfinished one-time blocks.
- Recurring routines are not carried over. Tasks with deadlines are excluded from automatic carry-over.
- Each item can be moved to tomorrow, assigned a date, or left alone. Only selected items are changed, with Undo.

### Phase 6 — Safety
- Existing Undo actions remain for task completion, block completion, scheduling, and edits.
- Recurring block edits ask whether to change one date or the whole series before applying changes.
- Recently deleted supports tasks, time blocks, and lists with a 30-day retention window and restore support.

### Phase 7 — Profile
- Edit account name, change profile photo, manage local preferences, and delete account remain available.

## Database and privacy

- SQLite database version: 17.
- Migrations add list appearance, task tags and reminders, routine templates, and review settings without resetting the existing database.
- The category-to-list migration preserves task IDs and maps every non-empty legacy category to its own list.
- All planner data stays local on the phone. There is no cloud backup or account sync in this build.

## Validation status

The project files, YAML configuration, Android patch script, Dart delimiter balance, and relative imports were checked in the authoring environment. Flutter and Dart SDKs are not installed here, so `flutter analyze`, `flutter test`, and `flutter build apk --release` could not be run locally. The GitHub Actions run is the required compiler and test verification. Do not treat the ZIP as a verified release until that workflow passes and the phone checklist is completed.
