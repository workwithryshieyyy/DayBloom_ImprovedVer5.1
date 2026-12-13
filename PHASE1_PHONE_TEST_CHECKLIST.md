# DayBloom 1.7.0 — Phone test checklist

Install `app-release.apk` from the GitHub Actions artifact before testing.

## Account and task lists
- [ ] Create a new account. DayBloom should ask you to create your first list; it should not create Inbox or Personal automatically.
- [ ] Create another list, rename it, change its color and icon, and move it up or down.
- [ ] Create tasks in different lists. Confirm the Tasks screen filters by list and shows the list name.
- [ ] Add an optional tag to a task and confirm it appears on the task card.
- [ ] Delete a list and choose a destination list. Confirm its tasks move rather than disappear.
- [ ] Open Recently deleted and restore the deleted list. Confirm the tasks return to it.
- [ ] If upgrading an existing database, confirm old tasks remain and each old task category becomes a same-named list.

## Calendar and time blocking
- [ ] Open today's timeline. Confirm it opens near the current time.
- [ ] Confirm the first and final time labels (including 6:00 AM and 10:00 PM when those are your wake/sleep times) are fully visible, not half cut off.
- [ ] Scroll the timeline vertically. The time-label column should stay aligned with the blocks.
- [ ] Create overlapping blocks. They should appear side by side.
- [ ] Confirm the red current-time line is visible.
- [ ] Tap an empty slot. The quick-create sheet should show a title, Calendar category, duration choices, and More options.
- [ ] Add a block. If the chosen duration would overlap another block, DayBloom should find the next free slot.
- [ ] Fill most of the awake day. A gentle overload message should appear, without a loud popup.
- [ ] Open More options and save a block as a routine template. Open Routines and add it to another day; it should use the next free slot.
- [ ] Confirm Calendar categories remain separate from task lists.

## Notifications
- [ ] Enable notification permission in Profile.
- [ ] Create a time block and leave its reminder enabled. Confirm its reminder is scheduled for 10 minutes before.
- [ ] Change the block reminder to another interval and confirm it updates.
- [ ] Create a task with a deadline, enable its reminder, and confirm the default time is 9:00 AM.
- [ ] Test the day-before option and a custom reminder time.
- [ ] Change the evening review time from 8:30 PM and confirm the daily reminder is updated.
- [ ] Turn off the evening reminder and confirm it is cancelled.

## End-of-Day Review and safety
- [ ] Create an unfinished one-time task scheduled today with no deadline and an unfinished one-time block.
- [ ] Create a recurring routine and a task with a deadline. Confirm neither is suggested for carry-over.
- [ ] Open Review my day from Home and from Profile.
- [ ] Select only one item, move it to tomorrow, and leave the other item unchanged.
- [ ] Pick a custom date for another item. Confirm the chosen date is used.
- [ ] Use Undo and confirm the original date returns.
- [ ] Complete and reopen a task and block. Confirm Undo works.
- [ ] Edit a recurring block. Confirm the app asks whether to change only that date or the entire series before applying changes.
- [ ] Delete and restore a task, time block, and list from Recently deleted.

## Profile and existing features
- [ ] Edit the account name.
- [ ] Change the profile photo.
- [ ] Confirm wake-up and sleep times still work.
- [ ] Confirm What next?, Progress, Rescue My Day, I'm awake preview, and Undo still work.
- [ ] Confirm Rescue My Day has a short introduction and a Read more expander.
- [ ] Do not confirm Delete account during a normal smoke test.

## Build verification
- [ ] GitHub Actions finishes with a green check.
- [ ] `flutter analyze` succeeds.
- [ ] `flutter test` succeeds.
- [ ] The release APK build succeeds.
- [ ] Download and install the `DayBloom-APK` artifact.
