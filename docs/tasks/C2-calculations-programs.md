# C2: records, plate calculator, progression engine

**Own:** `Sources/Domain/Calculations/`, `Tests/DomainTests/` (add files; keep existing tests passing), `Sources/Programs/`, `Tests/ProgramsTests/`, all under `Packages/IronLogCore/`
**Read:** `docs/specs/domain.md` (calculation rules), `docs/specs/programs.md`

Keep the public signatures that already exist.

## Records

Implement `Statistics.records`. At most one record per kind per session, given to the best set (earliest if tied). A record must beat the earlier best by more than `Weight.tolerance`; equalling it is not a record. "Most reps at a weight" needs an earlier set at that same weight. Compare eligible sets only. No earlier eligible sets means no records.

## Plate calculator

`PlateCalculator.plates(for total: Weight, bar: Weight, available: [Weight]) -> PlateLoad`, giving plates for one side (heaviest first) and any remainder that cannot be loaded. Unlimited plates of each size. A total below the bar has no plates and says so. Must work with pound plates despite floating-point conversion.

## Progression engine

- `plan`: build `WorkoutExercise`s with `programSlotID`, rest and `SetEntry` targets. Prefill `weight` and `reps` from the target. Round weights to `settings.weightIncrement` in `settings.unit`. Session name is the day's name.
- `advance`: apply each rule, move to the next day, week and cycle, set `lastAppliedWorkoutID`. Return a `ProgressionChange` for every slot that was performed. Same workout ID twice: unchanged run, no changes.
- Success compares against the **target weight stored on the performed sets**, with tolerance, since `plan` rounded it. Extra sets never hurt. Fewer than the prescribed sets is a failure for linear. If no sets of a slot were checked, its state is unchanged.
- If the user lifted a different weight than planned, success or failure still follows the rule, and the next weight builds on the slot's stored weight.
- Percentage rules change the training max only when the last day of the last week is completed or skipped past; every percentage slot in the program then increases once. Warm-ups never count.
- `skip` moves the position only, except for that end-of-cycle increase.
- A malformed run (missing slot state, position out of range) must not crash. Choose a safe result and document it.

## Built-in programs

`BuiltInPrograms.all` and `BuiltInPrograms.makeRun(definition:startingWeights:startedAt:)`, as in the spec, using `BuiltInExerciseID` and fixed UUIDs for programs, days and slots. For percentage slots, the starting weight entered is a one-rep max and the state stores 90% of it.
- **5×5 Linear:** A = squat, bench, row; B = squat, overhead press, deadlift (1×5). +2.5 kg, deadlift +5 kg.
- **5/3/1:** press, deadlift, bench, squat days, plus two or three double-progression accessories each.
- **Upper/Lower:** four days, double progression.
Days alternate by position: a program whose days don't fill a week still advances `week` after its last day.

## Tests must cover

Every rule above, a hand-checked multi-week simulation of each program in kg, one in lb, deload after three failures, idempotency, skips, unchecked slots, and every record kind including ties and first sessions.
