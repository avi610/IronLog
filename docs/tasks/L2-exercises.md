# L2: exercise picker and list

**Own:** `Packages/IronLogUI/Sources/ExercisePicker/`, `Packages/IronLogUI/Sources/FeatureExercises/`, `Packages/IronLogUI/Tests/ExercisePickerTests/`

- One shared search model and row for both screens.
- Search ignores case, accents, hyphens and word order, and also matches muscle and equipment ("db press", "pullup" and "chest cable" should work). Best name matches first. Filters for muscle and equipment that combine with search.
- `ExercisePickerView`: single or multiple selection. In multiple mode, show the count and let the user review what is chosen; return IDs in tap order. "No results" offers to create an exercise with the searched name, then selects it.
- `ExerciseListScreen`: grouped by primary muscle or A to Z. Tap for details. Custom exercises can be edited; built-in ones allow only notes and archiving. A toggle shows archived ones, which can be restored.
- Create/edit form: name, muscles, equipment, how weight counts, reps or time, notes. Explain "how weight counts" in plain words. Require a name; warn about, but allow, a duplicate name.
- `removeOrArchive` decides between deleting and archiving, so word the confirmation to cover both truthfully.
- Smooth with several hundred exercises.

**Tests:** search ranking and normalisation, filters, tap order, form validation, archived visibility.
