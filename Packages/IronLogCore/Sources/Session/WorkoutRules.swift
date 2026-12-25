import Domain
import Foundation

/// Pure rules for building, filling in and closing workouts.
enum WorkoutRules {
    /// A new workout with new IDs and nothing checked. Values are filled in by `prefill`.
    static func workout(from source: WorkoutStart, startedAt: Date) -> Workout {
        switch source {
        case .empty(let name):
            Workout(name: name, startedAt: startedAt)
        case .routine(let routine):
            Workout(
                name: routine.name, startedAt: startedAt, routineID: routine.id,
                exercises: routine.exercises.map { planned in
                    WorkoutExercise(
                        exerciseID: planned.exerciseID, supersetGroup: planned.supersetGroup,
                        restSeconds: planned.restSeconds,
                        sets: planned.sets.map { SetEntry(kind: $0.kind, target: $0.target) })
                })
        case .program(let session):
            Workout(
                name: session.name, startedAt: startedAt, programRunID: session.programRunID,
                exercises: session.exercises.map { copy($0, slotID: $0.programSlotID, notes: $0.notes) })
        case .repeating(let old):
            // No program links: repeating an old session must not advance the program.
            Workout(
                name: old.name, startedAt: startedAt, routineID: old.routineID,
                exercises: old.exercises.map { copy($0, slotID: nil, notes: "") })
        }
    }

    private static func copy(_ original: WorkoutExercise, slotID: UUID?, notes: String) -> WorkoutExercise {
        WorkoutExercise(
            exerciseID: original.exerciseID, programSlotID: slotID, supersetGroup: original.supersetGroup,
            restSeconds: original.restSeconds, notes: notes,
            sets: original.sets.map {
                SetEntry(kind: $0.kind, target: $0.target, weight: $0.weight, reps: $0.reps, duration: $0.duration)
            })
    }

    // MARK: Previous performance

    /// Pairs each set with the last performance: first working set with first working set, and so on.
    static func matches(for sets: [SetEntry], in last: [SetEntry]) -> [UUID: SetEntry] {
        let lastByKind = Dictionary(grouping: last, by: \.kind)
        var used: [SetKind: Int] = [:]
        var result: [UUID: SetEntry] = [:]
        for set in sets {
            let position = used[set.kind, default: 0]
            used[set.kind] = position + 1
            if let candidates = lastByKind[set.kind], position < candidates.count {
                result[set.id] = candidates[position]
            }
        }
        return result
    }

    /// Fills unchecked sets from the target, then the last performance, then values they already have.
    static func prefill(_ performed: inout WorkoutExercise, exercise: Exercise?, last: [SetEntry]) {
        let previous = matches(for: performed.sets, in: last)
        for index in performed.sets.indices where !performed.sets[index].isCompleted {
            var set = performed.sets[index]
            let match = previous[set.id]
            set.weight = set.target?.weight ?? match?.weight ?? set.weight
            set.reps = exercise?.metric == .duration ? nil : set.target?.reps?.min ?? match?.reps ?? set.reps
            set.duration = exercise?.metric == .reps ? nil : set.target?.duration ?? match?.duration ?? set.duration
            performed.sets[index] = set
        }
    }

    // MARK: Checking sets

    static func hasRequiredValues(_ set: SetEntry, exercise: Exercise?) -> Bool {
        let hasReps = (set.reps ?? 0) > 0
        let hasDuration = (set.duration ?? 0) > 0
        return switch exercise?.metric {
        case .reps: hasReps
        case .duration: hasDuration
        case nil: hasReps || hasDuration
        }
    }

    /// In a superset, rest waits until every other exercise has done its set for this round.
    static func startsRest(setAt setIndex: Int, exerciseAt exerciseIndex: Int, in exercises: [WorkoutExercise]) -> Bool {
        let performed = exercises[exerciseIndex]
        guard let group = performed.supersetGroup else { return true }
        // Warm-ups have their own rounds, so warming up for one exercise does not shift the others.
        let isWarmup = performed.sets[setIndex].kind == .warmup
        let round = performed.sets[..<setIndex].count { ($0.kind == .warmup) == isWarmup }
        return !exercises.enumerated().contains { index, other in
            guard index != exerciseIndex, other.supersetGroup == group else { return false }
            let rounds = other.sets.filter { ($0.kind == .warmup) == isWarmup }
            return round < rounds.count && !rounds[round].isCompleted
        }
    }

    // MARK: Changing exercises

    /// A group needs at least two exercises.
    static func removeLoneSupersets(_ exercises: inout [WorkoutExercise]) {
        let sizes = Dictionary(grouping: exercises.compactMap(\.supersetGroup), by: { $0 }).mapValues(\.count)
        for index in exercises.indices {
            if let group = exercises[index].supersetGroup, sizes[group] == 1 {
                exercises[index].supersetGroup = nil
            }
        }
    }

    /// A target for a replacement exercise. Weight and effort belonged to the old one.
    static func target(_ old: SetTarget?, movedTo exercise: Exercise?) -> SetTarget? {
        guard let old else { return nil }
        let isTimed = exercise?.metric == .duration
        let target = SetTarget(
            reps: isTimed ? nil : old.reps, duration: isTimed ? old.duration : nil,
            isAMRAP: !isTimed && old.isAMRAP)
        return target == SetTarget() ? nil : target
    }

    // MARK: Finishing

    /// Keeps checked sets and the exercises that have any.
    static func finished(_ workout: Workout, at date: Date, catalog: [UUID: Exercise]) throws -> Workout {
        var result = workout
        for index in result.exercises.indices { result.exercises[index].sets.removeAll { !$0.isCompleted } }
        result.exercises.removeAll(where: \.sets.isEmpty)
        guard !result.exercises.isEmpty else { throw SessionError.nothingCompleted }

        let incomplete = result.exercises.flatMap { performed in
            performed.sets.filter { !hasRequiredValues($0, exercise: catalog[performed.exerciseID]) }.map(\.id)
        }
        guard incomplete.isEmpty else { throw SessionError.incompleteSets(incomplete) }
        result.endedAt = max(date, workout.startedAt)
        return result
    }

    /// One entry per exercise, so an exercise done twice in a workout is judged once for records.
    static func mergedByExercise(_ exercises: [WorkoutExercise]) -> [WorkoutExercise] {
        var result: [WorkoutExercise] = []
        for performed in exercises {
            if let index = result.firstIndex(where: { $0.exerciseID == performed.exerciseID }) {
                result[index].sets += performed.sets
            } else {
                result.append(performed)
            }
        }
        return result
    }
}
