import Domain
import Foundation
import Synchronization
import TestSupport

@testable import FeatureHistory

struct StorageFailure: LocalizedError {
    var errorDescription: String? { "The disk is full." }
}

/// Storage that can be told to fail, on top of the in-memory store.
final class FlakyWorkouts: WorkoutRepository {
    enum Operation { case load, history, save, delete }

    private let base: any WorkoutRepository
    private let failing = Mutex<Set<Operation>>([])

    init(_ store: InMemoryStore, failing: Set<Operation> = []) {
        base = store.workouts
        self.failing.withLock { $0 = failing }
    }

    func setFailing(_ operations: Set<Operation>) { failing.withLock { $0 = operations } }

    private func check(_ operation: Operation) throws {
        if failing.withLock({ $0.contains(operation) }) { throw StorageFailure() }
    }

    func observeCompleted() -> AsyncStream<[WorkoutSummary]> { base.observeCompleted() }
    func workout(id: UUID) async throws -> Workout? { try check(.load); return try await base.workout(id: id) }
    func history(exerciseID: UUID, limit: Int?) async throws -> [ExerciseSession] {
        try check(.history)
        return try await base.history(exerciseID: exerciseID, limit: limit)
    }
    func save(_ workout: Workout) async throws { try check(.save); try await base.save(workout) }
    func delete(id: UUID) async throws { try check(.delete); try await base.delete(id: id) }
    func loadActive() async throws -> ActiveWorkoutState? { try await base.loadActive() }
    func saveActive(_ state: ActiveWorkoutState?) async throws { try await base.saveActive(state) }
    func finish(_ workout: Workout, updatedRun: ProgramRun?) async throws {
        try await base.finish(workout, updatedRun: updatedRun)
    }
}

struct FailingRoutines: RoutineRepository {
    func observeAll() -> AsyncStream<[Routine]> { Broadcaster<[Routine]>([]).stream() }
    func save(_ routine: Routine) async throws { throw StorageFailure() }
    func delete(id: UUID) async throws {}
    func reorder(ids: [UUID]) async throws {}
}

let catalog = Dictionary(uniqueKeysWithValues: Fixtures.exercises.map { ($0.id, $0) })

func calendar(_ timeZone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_GB")
    calendar.timeZone = TimeZone(identifier: timeZone)!
    return calendar
}

func date(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

func summary(_ name: String, _ start: String, exercises: [Exercise] = []) -> WorkoutSummary {
    WorkoutSummary(
        id: UUID(), name: name, startedAt: date(start), endedAt: date(start).addingTimeInterval(3_600),
        exerciseIDs: exercises.map(\.id), completedSetCount: 1, volumeKilograms: 0)
}

func store(_ workouts: Workout..., configure: (inout InMemoryStore.Contents) -> Void = { _ in }) -> InMemoryStore {
    var contents = InMemoryStore.Contents()
    contents.exercises = Fixtures.exercises
    contents.workouts = workouts
    configure(&contents)
    return InMemoryStore(contents)
}

/// Lets followers catch up, without waiting for a fixed time.
@MainActor
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<10_000 {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}
