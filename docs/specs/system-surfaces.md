# System surfaces and backup

**Rest timer:** stored as dates, never as a ticking counter. A local notification gives the end-of-rest alert. If notifications are denied, the in-app timer still works.

**Live Activity:** starts with the workout. Lock Screen and expanded Dynamic Island show the exercise, next set, target and countdown, with **Complete set**, **+15 s** and **Skip**. Compact shows the countdown, or set progress when not resting. Buttons use `LiveActivityIntent`, pass explicit activity and set IDs, and call `ActiveWorkoutStore`. If the app was terminated, it restores state from disk first. The countdown uses system timer text, so no background updates are needed. After zero it shows "Rest over" only if the system refreshes it; the notification is the reliable signal.

**Home widgets:** small "Next workout"; medium "This week" with sessions, volume and streak in weeks. Tapping deep-links into the app.

**Backup** matters more than usual because deleting the app deletes all data.

- Versioned JSON containing everything; CSV export with one row per set.
- You choose a folder once, which can be in iCloud Drive through the system file picker. The app keeps the newest 10 backups there and writes one after each finished workout.
- Import validates the whole file, shows counts, writes a safety backup, then replaces all data in one transaction. A failed import leaves existing data untouched.
- A missing or inaccessible folder shows a visible warning in Train and Settings.

