# L4: history

**Own:** `Packages/IronLogUI/Sources/FeatureHistory/`, `Packages/IronLogUI/Tests/FeatureHistoryTests/`

- List grouped by month in the user's calendar, newest first, as in the approved design. Smooth with 1,000 workouts. Search by workout or exercise name.
- Detail: date, duration, volume, notes, each exercise with its sets, RPE, notes and superset grouping. Personal records set that day, using `Statistics.records` with only sessions that started earlier. If an exercise appears twice in a workout, merge its sets first so a record shows once.
- Edit: name, start and end, notes, set values and kinds; add or remove sets; remove exercises; add exercises with `ExercisePickerView` (a stub until L2 merges). Works on a draft, warns about unsaved changes, and rejects an end before the start, a future start, a workout with no completed sets, and sets missing reps or time. Added sets get a completion time inside the workout.
- Editing does not change program weights; say so when the workout came from a program.
- Delete asks first and explains it can't be undone.
- Repeat calls `onRepeat`. Save as routine asks for a name; sets become templates with the reps and weight performed.
- Use `NumberPad` and `NumberField` for numbers, in the settings unit.

**Tests:** month grouping across time zones, search, records including the repeated-exercise case, edit validation, save as routine gives new IDs and right targets.
