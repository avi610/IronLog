# C3: active workout session

**Own:** `Packages/IronLogCore/Sources/Session/`, `Packages/IronLogCore/Tests/SessionTests/`
**Read:** `docs/specs/product.md` (active workout rules), `docs/specs/domain.md`, `docs/specs/system-surfaces.md`

`Statistics.records` and `ProgressionEngine` are still stubs that crash; C2 is implementing them. Take both as injected closures that default to the real functions, and pass your own in tests.

## Build

`@MainActor @Observable public final class ActiveWorkoutStore`, the only writer of active-workout state.

- Dependencies in one struct: workout, exercise, program and settings contracts, `RestAlerting`, `ActivityPresenting`, `now`, a debounce clock (`any Clock<Duration>`), the two closures above, and `onFinished: @Sendable (Workout) async -> Void` for backup and widgets. Provide no-op alert and activity implementations.
- Readable: `state: ActiveWorkoutState?`, `previous: [UUID: SetEntry]` keyed by current set ID, `lastError`.
- `start(_ source: WorkoutStart) async throws`, where `WorkoutStart` is `.empty(name:)`, `.routine(Routine)`, `.program(PlannedSession)` or `.repeating(Workout)`. Throws a typed error if one is already active. New IDs for every exercise and set when starting from a routine or old workout.
- `restore() async`: loads the saved workout. An expired rest timer is dropped, a running one is rescheduled.
- Editing: `updateSet(id:_:)` taking a mutation closure, `toggleSet(id:)`, `addSet(to:)`, `removeSet(id:)`, `addExercises(_ ids:)`, `removeExercise(id:)`, `replaceExercise(id:with:)`, `moveExercises(fromOffsets:toOffset:)`, `setSuperset(ids:)`, `clearSuperset(id:)`, `setRest(seconds:for:)`, `rename`, `setNotes`.
- Rest: `adjustRest(by:)`, `skipRest()`.
- `finish() async throws -> WorkoutSummaryResult` (duration, volume, set count, records, program changes) and `discard() async throws`.

## Rules

- **Prefill** each set from its target weight and reps; where the target lacks one, from the matching set number of the last completed performance; otherwise leave empty. For a rep range, prefill the minimum. `previous` always shows the last performance, matched by position among sets of the same kind.
- **Checking** a set records the time and starts rest. Unchecking clears it, and cancels rest only if that set started it. A set missing required values (reps, or duration) cannot be checked: throw or return a clear result.
- **Supersets:** rest starts only when no other exercise in the group has an unchecked set in the same round.
- **Persistence:** structural changes and checks save at once; `updateSet` edits are debounced by 300 ms. Writes never reorder or overlap. `flush() async` forces pending writes, for when the app goes to the background. A failed save sets `lastError`, keeps the state in memory and retries on the next change.
- **Finish:** drop unchecked sets and then empty exercises. With no checked sets, throw. Read `advance` against the matching active run, and use the single `finish` repository call. If it fails, the active workout stays intact. A pending debounced save must never bring back a finished or discarded workout. Side effects run only after success.
- Alerts and activity updates follow state changes in order.

## Tests must cover

Every rule above with a fake clock, including: finish racing a pending debounced save, failed saves, restore with live and expired rest, superset rounds with unequal set counts, and prefill priority.
