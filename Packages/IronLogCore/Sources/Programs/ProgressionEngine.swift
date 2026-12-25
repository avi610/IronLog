import Domain
import Foundation

/// Pure functions. The rules are in docs/specs/programs.md.
///
/// A malformed run never crashes:
/// - A day or week out of range counts as the first one, so a bad position cannot end a cycle early.
/// - A slot without a state is planned without weights and never progresses.
/// - A program without days plans an empty session and never moves.
/// - A percentage rule with fewer weeks than the cycle repeats its weeks. With none, the slot is left out.
public enum ProgressionEngine {
    public static func plan(_ run: ProgramRun, settings: AppSettings) -> PlannedSession {
        guard let day = currentDay(of: run) else {
            return PlannedSession(programRunID: run.id, name: run.definition.name, exercises: [])
        }
        let exercises = day.slots.compactMap { slot -> WorkoutExercise? in
            let stored = run.slotStates.first { $0.slotID == slot.id }?.weight
            let sets = targets(for: slot.rule, stored: stored, week: currentWeek(of: run), settings: settings)
                .map { SetEntry(target: $0, weight: $0.weight, reps: $0.reps?.min) }
            guard !sets.isEmpty else { return nil }
            return WorkoutExercise(
                exerciseID: slot.exerciseID, programSlotID: slot.id, restSeconds: slot.restSeconds, sets: sets)
        }
        return PlannedSession(programRunID: run.id, name: day.name, exercises: exercises)
    }

    /// Applying the same workout twice changes nothing, nor does a workout from another run.
    ///
    /// Returns one change per performed slot. When the workout ends a cycle, that also includes
    /// percentage slots from other days, since their training max went up too.
    public static func advance(_ run: ProgramRun, with workout: Workout) -> (run: ProgramRun, changes: [ProgressionChange]) {
        guard run.lastAppliedWorkoutID != workout.id,
              workout.programRunID == nil || workout.programRunID == run.id
        else { return (run, []) }

        var updated = run
        var changes: [ProgressionChange] = []
        for slotID in performedSlotIDs(in: workout) {
            guard let slot = slot(slotID, in: run),
                  let index = updated.slotStates.firstIndex(where: { $0.slotID == slotID })
            else { continue }
            // An exercise swapped in for the planned one says nothing about the planned lift.
            let sets = workout.exercises
                .filter { $0.programSlotID == slotID && $0.exerciseID == slot.exerciseID }
                .flatMap(\.sets)
            guard !Statistics.eligibleSets(in: sets).isEmpty else { continue }

            let before = updated.slotStates[index]
            let (after, reason) = apply(slot.rule, to: before, sets: sets)
            updated.slotStates[index] = after
            changes.append(ProgressionChange(
                slotID: slotID, exerciseID: slot.exerciseID, from: before.weight, to: after.weight, reason: reason))
        }

        for increase in moveToNextDay(&updated) {
            if let index = changes.firstIndex(where: { $0.slotID == increase.slotID }) {
                changes[index] = increase
            } else {
                changes.append(increase)
            }
        }
        updated.lastAppliedWorkoutID = workout.id
        return (updated, changes)
    }

    /// Moves to the next day. Weights change only if that ends a cycle of a percentage program.
    public static func skip(_ run: ProgramRun) -> ProgramRun {
        var updated = run
        _ = moveToNextDay(&updated)
        return updated
    }
}

// MARK: - Planning

extension ProgressionEngine {
    private static func targets(
        for rule: ProgressionRule, stored: Weight?, week: Int, settings: AppSettings
    ) -> [SetTarget] {
        func rounded(_ fraction: Double = 1) -> Weight? {
            stored.map {
                Weight(kilograms: $0.kilograms * fraction)
                    .rounded(toNearest: settings.weightIncrement, in: settings.unit)
            }
        }
        switch rule {
        case let .linear(sets, reps, _, _, _):
            return Array(repeating: SetTarget(reps: RepRange(reps), weight: rounded()), count: max(0, sets))
        case let .doubleProgression(sets, reps, _):
            return Array(repeating: SetTarget(reps: reps, weight: rounded()), count: max(0, sets))
        case let .percentage(weeks, _):
            guard !weeks.isEmpty else { return [] }
            return weeks[week % weeks.count].map {
                SetTarget(reps: RepRange($0.reps), weight: rounded($0.fraction), isAMRAP: $0.isAMRAP)
            }
        }
    }
}

// MARK: - Progressing

extension ProgressionEngine {
    private static func apply(
        _ rule: ProgressionRule, to state: SlotState, sets: [SetEntry]
    ) -> (state: SlotState, reason: ProgressionChange.Reason) {
        var state = state
        switch rule {
        case let .linear(prescribed, reps, increment, failureLimit, deloadFactor):
            if isSuccess(sets, prescribed: prescribed, reps: reps, stored: state.weight) {
                state.weight.kilograms += increment
                state.consecutiveFailures = 0
                return (state, .increased)
            }
            state.consecutiveFailures += 1
            guard state.consecutiveFailures >= failureLimit else { return (state, .held) }
            state.weight.kilograms *= deloadFactor
            state.consecutiveFailures = 0
            return (state, .deloaded)

        case let .doubleProgression(prescribed, reps, increment):
            guard isSuccess(sets, prescribed: prescribed, reps: reps.max, stored: state.weight) else {
                return (state, .held)
            }
            state.weight.kilograms += increment
            return (state, .increased)

        case .percentage:
            return (state, .held)  // Changes only when the cycle ends.
        }
    }

    /// Enough checked sets hit the reps at the target weight. Counting the good sets means extra ones never hurt.
    private static func isSuccess(_ sets: [SetEntry], prescribed: Int, reps: Int, stored: Weight) -> Bool {
        // Sets the user added may have no target, so they use the weight planned for the others.
        let planned = sets.lazy.filter { $0.kind != .warmup }.compactMap { $0.target?.weight }.first ?? stored
        let good = Statistics.eligibleSets(in: sets).count { set in
            let target = set.target?.weight ?? planned
            let lifted = set.weight ?? Weight(kilograms: 0)
            return (set.reps ?? 0) >= reps && (lifted > target || lifted.isApproximatelyEqual(to: target))
        }
        return good >= max(1, prescribed)
    }

    private static func performedSlotIDs(in workout: Workout) -> [UUID] {
        var seen: Set<UUID> = []
        return workout.exercises.compactMap(\.programSlotID).filter { seen.insert($0).inserted }
    }
}

// MARK: - Position

extension ProgressionEngine {
    private static func currentDay(of run: ProgramRun) -> ProgramDay? {
        let days = run.definition.days
        return days.indices.contains(run.dayIndex) ? days[run.dayIndex] : days.first
    }

    private static func currentWeek(of run: ProgramRun) -> Int {
        (0..<max(1, run.definition.weeksPerCycle)).contains(run.week) ? run.week : 0
    }

    /// Searches every day, because the user may have skipped ahead while the workout was open.
    private static func slot(_ id: UUID, in run: ProgramRun) -> ProgramSlot? {
        run.definition.days.lazy.flatMap(\.slots).first { $0.id == id }
    }

    /// Returns the training max increases if this ended a cycle.
    private static func moveToNextDay(_ run: inout ProgramRun) -> [ProgressionChange] {
        let days = run.definition.days
        guard !days.isEmpty else { return [] }
        let day = days.indices.contains(run.dayIndex) ? run.dayIndex : 0
        run.week = currentWeek(of: run)
        run.dayIndex = day + 1
        guard run.dayIndex == days.count else { return [] }
        run.dayIndex = 0
        run.week += 1
        guard run.week >= run.definition.weeksPerCycle else { return [] }
        run.week = 0
        run.cycle += 1
        return raiseTrainingMaxes(&run)
    }

    private static func raiseTrainingMaxes(_ run: inout ProgramRun) -> [ProgressionChange] {
        var changes: [ProgressionChange] = []
        for index in run.slotStates.indices {
            let before = run.slotStates[index]
            guard let slot = slot(before.slotID, in: run),
                  case let .percentage(_, increment) = slot.rule
            else { continue }
            run.slotStates[index].weight.kilograms += increment
            changes.append(ProgressionChange(
                slotID: slot.id, exerciseID: slot.exerciseID, from: before.weight,
                to: run.slotStates[index].weight, reason: .increased))
        }
        return changes
    }
}
