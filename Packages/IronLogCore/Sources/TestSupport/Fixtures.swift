import Domain
import Foundation

public enum Fixtures {
    /// 15 January 2026, 18:00 UTC.
    public static let now = Date(timeIntervalSince1970: 1_768_500_000)
    public static func daysAgo(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

    public static let bench = Exercise(
        id: BuiltInExerciseID.benchPress, name: "Bench Press", primaryMuscle: .chest,
        secondaryMuscles: [.triceps, .shoulders], equipment: .barbell)
    public static let squat = Exercise(
        id: BuiltInExerciseID.backSquat, name: "Back Squat", primaryMuscle: .quads,
        secondaryMuscles: [.glutes], equipment: .barbell)
    public static let row = Exercise(
        id: BuiltInExerciseID.barbellRow, name: "Barbell Row", primaryMuscle: .upperBack,
        secondaryMuscles: [.lats, .biceps], equipment: .barbell)
    public static let pullUp = Exercise(
        id: BuiltInExerciseID.pullUp, name: "Pull-Up", primaryMuscle: .lats,
        equipment: .bodyweight, loadKind: .bodyweight)
    public static let plank = Exercise(
        id: BuiltInExerciseID.plank, name: "Plank", primaryMuscle: .abs,
        equipment: .bodyweight, loadKind: .bodyweight, metric: .duration)
    public static let exercises = [bench, squat, row, pullUp, plank]

    public static func completedSet(_ kilograms: Double, x reps: Int, kind: SetKind = .working, at date: Date = now) -> SetEntry {
        SetEntry(kind: kind, weight: Weight(kilograms: kilograms), reps: reps, completedAt: date)
    }

    public static func workout(
        _ name: String = "Push Day", daysAgo days: Double, exercises: [WorkoutExercise]
    ) -> Workout {
        let start = daysAgo(days)
        return Workout(name: name, startedAt: start, endedAt: start.addingTimeInterval(3_480), exercises: exercises)
    }

    public static let pushRoutine = Routine(
        name: "Push Day",
        exercises: [
            RoutineExercise(
                exerciseID: bench.id, restSeconds: 150,
                sets: (0..<3).map { _ in SetTemplate(target: SetTarget(reps: RepRange(5, 8), weight: Weight(80, .kg))) })
        ],
        updatedAt: now)

    /// Twelve weeks of steadily heavier sessions.
    public static var sampleContents: InMemoryStore.Contents {
        var contents = InMemoryStore.Contents()
        contents.exercises = exercises
        contents.routines = [pushRoutine]
        contents.workouts = (0..<12).map { index in
            let bonus = Double(11 - index) * 1.25
            let days = Double(index * 7 + 2)
            return workout(daysAgo: days, exercises: [
                WorkoutExercise(exerciseID: bench.id, sets: (0..<3).map { _ in completedSet(66.25 + bonus, x: 6, at: daysAgo(days)) }),
                WorkoutExercise(exerciseID: row.id, sets: (0..<3).map { _ in completedSet(56.25 + bonus, x: 8, at: daysAgo(days)) }),
            ])
        }
        return contents
    }
}
