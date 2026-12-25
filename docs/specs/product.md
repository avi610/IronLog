# Product spec

**Core promise:** logging a set takes one tap when you hit the target, and an in-progress workout is never lost.

### Screens

| Tab / surface | Behaviour |
|---|---|
| **Train** | Next program session, routine list, "Empty workout" button |
| **Active workout** | Full-screen; minimises to a bar above the tab bar. Exercises with set rows: previous result, weight, reps, optional RPE, check button |
| **Programs** | Browse built-ins, start a run, see upcoming session and current weights, skip, pause, end |
| **History** | Workouts grouped by month; detail, edit, delete, repeat, save as routine |
| **Progress** | Searchable exercise list; per-exercise charts (e1RM, top weight, volume), PRs, past sessions; weekly volume overview |
| **Settings** (gear) | Units, default rest, weight increment, bar and plates, backup, export, import |

### Look

Kanagawa "wave" colours, always dark. `Theme` in `DesignSystem` holds the values. Blue means an action, green a checked set, yellow a personal record.

### Active workout rules

- Set rows prefill from the program target, then routine target, then the last completed performance.
- Checking a set records `completedAt` and starts rest. Unchecking clears it and cancels that rest.
- Supersets: rest starts only after the last exercise in the group for that round.
- Add, remove, reorder and replace exercises; add or remove sets; mark sets warm-up, working, drop or failure.
- Every change is persisted immediately (text entry debounced by 300 ms). Relaunch restores the workout and the rest timer.
- Only one workout can be active. Starting another offers Resume or Discard.
- Finish removes unchecked sets after confirmation, then shows a summary with duration, volume, PRs and program changes. A workout with no checked sets can only be discarded.

### Non-goals for v1

Cardio, GPS, Apple Watch, Apple Health, iCloud sync, accounts, social features, body measurements, custom program builder, iPad layouts, localisation beyond English.

