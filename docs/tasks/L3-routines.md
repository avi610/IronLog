# L3: Train tab and routine editor

**Own:** `Packages/IronLogUI/Sources/FeatureRoutines/`, `Packages/IronLogUI/Tests/FeatureRoutinesTests/`
**Also read:** `IronLogCore/Sources/Programs/`

- Next program session card from the active `ProgramRun` using `ProgressionEngine.plan`, with program name and position. Sets with different targets (5/3/1) must read clearly. No active run: no card. Program slot IDs are not unique across days.
- Routines: start, edit, duplicate, delete, reorder. Row shows its exercises. First-time empty state explains routines and offers to create one.
- "Start empty workout" always available. Name it by time of day, such as "Evening workout".
- Settings gear calls `onOpenSettings`.
- Editor: name, notes, exercises from `ExercisePickerView` (a stub until L2 merges), rest per exercise, supersets, reorder, remove. Sets with kind, rep target or range, optional weight, or time for timed exercises. Copying the last set when adding one keeps entry fast.
- Use `NumberPad` and `NumberField` for numbers. Weights use the settings unit and step.
- Editing works on a draft. Closing with unsaved changes asks. Save needs a name and at least one exercise. A failed save keeps the draft.

**Tests:** draft changes, validation, unsaved-change detection, duplicate gives new IDs throughout, superset grouping, session card text for all three built-in programs.
