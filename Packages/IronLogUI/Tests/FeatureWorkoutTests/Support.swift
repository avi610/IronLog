import Domain
import Foundation
import Session
import Synchronization
import TestSupport

@testable import FeatureWorkout

struct TestFailure: LocalizedError { var errorDescription: String? { "disk full" } }

/// In-memory workouts whose writes can be made to fail.
final class FlakyWorkouts: WorkoutRepository {
    let base: any WorkoutRepository
    let isFailing = Mutex(false)

    init(_ base: any WorkoutRepository) { self.base = base }

    private func check() throws { if isFailing.withLock({ $0 }) { throw TestFailure() } }

    func observeCompleted() -> AsyncStream<[WorkoutSummary]> { base.observeCompleted() }
    func workout(id: UUID) async throws -> Workout? { try await base.workout(id: id) }
    func history(exerciseID: UUID, limit: Int?) async throws -> [ExerciseSession] {
        try await base.history(exerciseID: exerciseID, limit: limit)
    }
    func save(_ workout: Workout) async throws { try await base.save(workout) }
    func delete(id: UUID) async throws { try await base.delete(id: id) }
    func loadActive() async throws -> ActiveWorkoutState? { try await base.loadActive() }
    func saveActive(_ state: ActiveWorkoutState?) async throws {
        try check()
        try await base.saveActive(state)
    }
    func finish(_ workout: Workout, updatedRun: ProgramRun?) async throws {
        try check()
        try await base.finish(workout, updatedRun: updatedRun)
    }
}

/// A running workout with its model loaded.
@MainActor
struct Harness {
    let store: InMemoryStore
    let workouts: FlakyWorkouts
    let session: ActiveWorkoutStore
    let model: WorkoutModel

    init(_ exercises: [WorkoutExercise], history: [Workout] = [], unit: WeightUnit = .kg) async throws {
        var contents = InMemoryStore.Contents()
        contents.exercises = Fixtures.exercises
        contents.workouts = history
        contents.settings = .defaults(for: unit)
        store = InMemoryStore(contents)
        workouts = FlakyWorkouts(store.workouts)
        session = ActiveWorkoutStore(SessionDependencies(
            workouts: workouts, exercises: store.exercises, programs: store.programs, settings: store.settings,
            now: { Fixtures.now }))
        model = WorkoutModel(session: session, exercises: store.exercises, settings: store.settings)
        try await session.start(.repeating(Workout(name: "Test", startedAt: Fixtures.now, exercises: exercises)))

        let (model, observing) = (model, Task { [model] in await model.observe() })
        while model.settings == nil || model.catalog == nil { await Task.yield() }
        observing.cancel()
    }

    var exercises: [WorkoutExercise] { session.state?.workout.exercises ?? [] }
    func set(_ exercise: Int, _ set: Int) -> SetEntry { exercises[exercise].sets[set] }
    func field(_ exercise: Int, _ set: Int, _ kind: SetField.Kind) -> SetField {
        SetField(setID: self.set(exercise, set).id, kind: kind)
    }

    /// Presses number pad keys.
    func press(_ digits: Int...) {
        for digit in digits {
            guard var entry = model.pad?.entry else { return }
            entry.insert(digit: digit)
            model.type(entry)
        }
    }

    func clear() {
        guard var entry = model.pad?.entry else { return }
        entry.clear()
        model.type(entry)
    }
}

/// `count` unchecked sets of 80 kg for 5, or empty ones.
func performed(
    _ exercise: Exercise, sets count: Int = 1, group: Int? = nil, isEmpty: Bool = false
) -> WorkoutExercise {
    WorkoutExercise(
        exerciseID: exercise.id, supersetGroup: group, restSeconds: 90,
        sets: (0..<count).map { _ in isEmpty ? SetEntry() : SetEntry(weight: Weight(80, .kg), reps: 5) })
}
