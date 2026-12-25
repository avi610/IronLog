# L1: active workout

**Own:** `Packages/IronLogUI/Sources/FeatureWorkout/`, `Packages/IronLogUI/Tests/FeatureWorkoutTests/`
**Also read:** the public API and doc comments in `IronLogCore/Sources/Session/`

This is the most used screen, often one-handed and tired. **Logging a set that hit its target takes one tap.**

- Exercise cards with set rows: number or W/D/F marker, previous result, weight, reps or time, check. Unit from settings. Weight column suits the exercise: "+kg" for bodyweight, "−kg" for assisted.
- `NumberPad` for all entry. Next moves through the row, then to the next unchecked set. The focused row stays visible above the pad. Closing the pad or checking a set never loses typed values.
- Checking a set with missing values focuses the missing field instead of showing an error.
- Set menu: kind, RPE (6 to 10 in halves), delete. Exercise menu: rest time, note, replace, superset with others, leave superset, move up/down, remove.
- Supersets are visibly grouped.
- Rest bar with countdown, +15 s and skip. It disappears when rest ends without needing a tap, and never covers the number pad.
- Add exercises with `ExercisePickerView` (a stub until L2 merges).
- Header shows name and elapsed time; the name can be edited. Workout note.
- Finish: if sets are unchecked, confirm how many will be dropped. With nothing checked, offer only to keep going or discard. Discard always asks.
- Summary after finishing: duration, volume, sets, records by exercise, program weight changes, then Done.
- Show `lastError` as a banner without blocking logging. For `loadFailed`, offer retry or discard. Block editing while `isClosing`.
- `ActiveWorkoutBar`: name, and rest countdown while resting, otherwise elapsed time. Must fit the tab bar accessory in both its sizes.
- Keep the screen on while this screen is visible, and restore the setting afterwards.
- Light haptic on checking a set.

**Tests:** focus order, missing-value focus, finish confirmation choices, set labels, column labels, summary content.
