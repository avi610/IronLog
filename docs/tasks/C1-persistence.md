# C1: storage and exercise catalog

**Own:** `Packages/IronLogCore/Sources/Persistence/`, `Packages/IronLogCore/Tests/PersistenceTests/`
**Read:** `docs/specs/domain.md`, `docs/specs/architecture.md`, `TestSupport/InMemoryStore.swift` (reference behaviour)

## Build

`public final class LocalStore: Sendable` exposing `exercises`, `routines`, `workouts`, `programs`, `settings` and `backup` as the `Domain` protocols, like `InMemoryStore`. Create it with `LocalStore.open(at: URL) async throws` or an in-memory option for tests. The store file goes wherever the caller says.

- SwiftData behind one `@ModelActor`. No model class may be visible outside the module.
- Use `VersionedSchema` (V1) and a `SchemaMigrationPlan` from the start.
- Suggested layout: header columns for each entity, plus one row per performed exercise (`exerciseID`, `startedAt`, position, sets as encoded data), so exercise history is an indexed query. Array order must survive exactly.
- History lists must stay fast at 1,000 workouts / 25,000 sets: store set count and volume on the workout row instead of decoding everything. Recompute the affected rows when an exercise's `loadKind` or `metric` changes.
- `finish` and `replaceAll` are all-or-nothing. If anything fails, roll back and leave streams unchanged.
- Use `Broadcaster` for streams. Send only after a successful save, and only on the feeds that changed.
- At most one active workout. At most one `ProgramRun` with status `.active`: saving a second active run pauses the first in the same transaction.
- `removeOrArchive` follows the in-memory reference, including references from routines, programs and the active workout.
- First launch seeds the catalog and default settings (unit from `Locale.current.measurementSystem`, injectable). On later launches, add catalog entries that are missing but never overwrite existing rows.

## Catalog

`Seed/exercises.json`: about 150 common strength exercises across all major muscles and equipment.
- Every ID in `BuiltInExerciseID` must be present with a matching exercise and sensible name. Other IDs are fresh, fixed UUIDs.
- Correct `loadKind` and `metric` (pull-ups are `bodyweight`, assisted pull-up machine is `assisted`, plank is `duration`).
- Original, plain names. `isCustom` false.

## Tests must cover

Round trip of every type with all optional fields set and unset; order; relaunch from the same file; `finish` and `replaceAll` rollback on failure; streams; archive rules; seeding twice; volume recompute; one active run; catalog validity. Add one timing check with 1,000 workouts that reports its numbers and fails only on gross regressions.
