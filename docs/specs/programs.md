# Programs spec

```swift
enum ProgressionRule {
  case linear(sets: Int, reps: Int, incrementKg: Double, failuresBeforeDeload: Int, deloadFactor: Double)
  case doubleProgression(sets: Int, repRange: ClosedRange<Int>, incrementKg: Double)
  case percentage(weeks: [[PercentSet]], cycleIncrementKg: Double)
}
struct PercentSet { percent: Double; reps: Int; isAMRAP: Bool }
struct ProgramSlot { id; exerciseID; rule: ProgressionRule; restSeconds }
struct ProgramDefinition { id; name; summary; weeksPerCycle; days: [ProgramDay] }  // day = name + slots
struct SlotState { weight: Weight; consecutiveFailures: Int }   // weight = training max for percentage
struct ProgramRun { id; definition; startedAt; cycle; week; dayIndex;
                    slotStates: [UUID: SlotState]; status; lastAppliedWorkoutID: UUID? }

func plan(_ run: ProgramRun, settings: AppSettings) -> PlannedSession
func advance(_ run: ProgramRun, with w: Workout) -> (ProgramRun, [ProgressionChange])
func skip(_ run: ProgramRun) -> ProgramRun
```

| Rule | Success | Failure |
|---|---|---|
| Linear | All prescribed sets hit the reps at target weight or more: add increment, reset failures | Add a failure; at the limit, multiply by `deloadFactor` and reset |
| Double progression | All sets reach the top of the range: add increment | Weight stays the same |
| Percentage | At cycle end, training max increases by the increment | Never drops automatically; user can edit it |

- The definition is **snapshotted** into the run, so later app updates never alter a run in progress.
- `advance` is pure and idempotent: applying the same workout ID twice changes nothing.
- A slot with no checked sets is unchanged. Skipping moves the position only.
- Editing an old workout does not replay progression; weights can be edited by hand.
- Stored weights are unrounded; rounding happens in `plan`. One run can be active at a time.

**Built-ins**

1. **5×5 Linear:** alternating A/B days, 3 failures before a 10% deload.
2. **5/3/1:** four days, training max starts at 90% of entered 1RM. Weeks: 65/75/85% × 5/5/5+, 70/80/90% × 3/3/3+, 75/85/95% × 5/3/1+, 40/50/60% × 5/5/5. Cycle increments: 2.5 kg upper body, 5 kg lower body.
3. **Upper/Lower:** four days, double progression, 8 to 12 reps.

