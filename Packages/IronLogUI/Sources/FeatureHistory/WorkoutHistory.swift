import Domain
import Foundation

/// Rules for reading a finished workout.
enum WorkoutHistory {
    /// Records set in `workout`, by set. `sessions` can hold any sessions of each exercise, by exercise ID;
    /// only those that started earlier count.
    static func records(
        in workout: Workout, catalog: [UUID: Exercise], sessions: [UUID: [ExerciseSession]]
    ) -> [UUID: [PersonalRecord.Kind]] {
        var result: [UUID: [PersonalRecord.Kind]] = [:]
        for performed in mergedByExercise(workout.exercises) {
            guard let exercise = catalog[performed.exerciseID] else { continue }
            let earlier = (sessions[exercise.id] ?? []).filter {
                $0.startedAt < workout.startedAt && $0.workoutID != workout.id
            }
            for record in Statistics.records(in: performed, exercise: exercise, earlier: earlier) {
                result[record.setID, default: []].append(record.kind)
            }
        }
        return result
    }

    /// One entry per exercise, so an exercise done twice in a workout is judged once.
    private static func mergedByExercise(_ exercises: [WorkoutExercise]) -> [WorkoutExercise] {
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

    static func volumeKilograms(of workout: Workout, catalog: [UUID: Exercise]) -> Double {
        workout.exercises.reduce(0) { total, performed in
            guard let exercise = catalog[performed.exerciseID] else { return total }
            return total + Statistics.volumeKilograms(of: performed, exercise: exercise)
        }
    }

    /// A routine that asks for what was done: the same checked sets, at the reps, time and weight performed.
    static func routine(from workout: Workout, name: String, sortIndex: Int, now: Date) -> Routine {
        var exercises = workout.exercises.compactMap { performed -> RoutineExercise? in
            let sets = performed.sets.filter(\.isCompleted).map { set in
                SetTemplate(
                    kind: set.kind,
                    target: SetTarget(reps: set.reps.map { RepRange($0) }, weight: set.weight, duration: set.duration))
            }
            guard !sets.isEmpty else { return nil }
            return RoutineExercise(
                exerciseID: performed.exerciseID, supersetGroup: performed.supersetGroup,
                restSeconds: performed.restSeconds, sets: sets)
        }
        let lone = loneGroups(exercises.map(\.supersetGroup))
        for index in exercises.indices where exercises[index].supersetGroup.map(lone.contains) == true {
            exercises[index].supersetGroup = nil
        }
        return Routine(name: name, exercises: exercises, sortIndex: sortIndex, updatedAt: now)
    }

    /// Superset numbers used only once. A superset needs at least two exercises.
    static func loneGroups(_ groups: [Int?]) -> Set<Int> {
        let sizes = Dictionary(grouping: groups.compactMap(\.self), by: \.self).mapValues(\.count)
        return Set(sizes.filter { $0.value == 1 }.keys)
    }
}
