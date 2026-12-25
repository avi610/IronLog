import Domain
import Foundation
import Synchronization

/// Backs every repository in memory, for tests and previews.
public final class InMemoryStore: Sendable {
    public struct Contents: Sendable {
        public var exercises: [Exercise] = []
        public var routines: [Routine] = []
        public var workouts: [Workout] = []
        public var runs: [ProgramRun] = []
        public var active: ActiveWorkoutState?
        public var settings = AppSettings.defaults(for: .kg)
        public init() {}
    }

    private let contents: Mutex<Contents>
    private let exerciseFeed: Broadcaster<[Exercise]>
    private let routineFeed: Broadcaster<[Routine]>
    private let workoutFeed: Broadcaster<[WorkoutSummary]>
    private let runFeed: Broadcaster<[ProgramRun]>
    private let settingsFeed: Broadcaster<AppSettings>

    public var exercises: any ExerciseRepository { Exercises(store: self) }
    public var routines: any RoutineRepository { Routines(store: self) }
    public var workouts: any WorkoutRepository { Workouts(store: self) }
    public var programs: any ProgramRepository { Programs(store: self) }
    public var settings: any SettingsStore { Settings(store: self) }
    public var backup: any BackupStore { Backup(store: self) }

    public init(_ initial: Contents = Contents()) {
        contents = Mutex(initial)
        exerciseFeed = Broadcaster(initial.exercises)
        routineFeed = Broadcaster(Self.sorted(initial.routines))
        workoutFeed = Broadcaster(Self.summaries(initial))
        runFeed = Broadcaster(initial.runs)
        settingsFeed = Broadcaster(initial.settings)
    }

    public var snapshot: Contents { contents.withLock { $0 } }

    private func change(_ body: (inout Contents) -> Void) {
        // Feeds are sent under the lock so subscribers see changes in order.
        contents.withLock { contents in
            body(&contents)
            exerciseFeed.send(contents.exercises)
            routineFeed.send(Self.sorted(contents.routines))
            workoutFeed.send(Self.summaries(contents))
            runFeed.send(contents.runs)
            settingsFeed.send(contents.settings)
        }
    }

    private static func sorted(_ routines: [Routine]) -> [Routine] {
        routines.sorted { $0.sortIndex < $1.sortIndex }
    }

    private static func summaries(_ contents: Contents) -> [WorkoutSummary] {
        let exercises = Dictionary(uniqueKeysWithValues: contents.exercises.map { ($0.id, $0) })
        return contents.workouts
            .sorted { $0.startedAt > $1.startedAt }
            .compactMap { workout in
                guard let endedAt = workout.endedAt else { return nil }
                return WorkoutSummary(
                    id: workout.id, name: workout.name, startedAt: workout.startedAt, endedAt: endedAt,
                    exerciseIDs: workout.exercises.map(\.exerciseID),
                    completedSetCount: workout.exercises.flatMap(\.sets).count(where: \.isCompleted),
                    volumeKilograms: workout.exercises.reduce(0) { total, performed in
                        guard let exercise = exercises[performed.exerciseID] else { return total }
                        return total + Statistics.volumeKilograms(of: performed, exercise: exercise)
                    })
            }
    }

    private struct Exercises: ExerciseRepository {
        let store: InMemoryStore
        func observeAll() -> AsyncStream<[Exercise]> { store.exerciseFeed.stream() }
        func save(_ exercise: Exercise) async throws { store.change { $0.exercises.upsert(exercise) } }
        func removeOrArchive(id: UUID) async throws {
            store.change { contents in
                guard let index = contents.exercises.firstIndex(where: { $0.id == id }) else { return }
                let used = contents.workouts.contains { $0.exercises.contains { $0.exerciseID == id } }
                    || contents.routines.contains { $0.exercises.contains { $0.exerciseID == id } }
                    || contents.active?.workout.exercises.contains { $0.exerciseID == id } == true
                    || contents.runs.contains { $0.definition.days.contains { $0.slots.contains { $0.exerciseID == id } } }
                if used || !contents.exercises[index].isCustom {
                    contents.exercises[index].isArchived = true
                } else {
                    contents.exercises.remove(at: index)
                }
            }
        }
    }

    private struct Routines: RoutineRepository {
        let store: InMemoryStore
        func observeAll() -> AsyncStream<[Routine]> { store.routineFeed.stream() }
        func save(_ routine: Routine) async throws { store.change { $0.routines.upsert(routine) } }
        func delete(id: UUID) async throws { store.change { $0.routines.removeAll { $0.id == id } } }
        func reorder(ids: [UUID]) async throws {
            store.change { contents in
                for (position, id) in ids.enumerated() {
                    guard let index = contents.routines.firstIndex(where: { $0.id == id }) else { continue }
                    contents.routines[index].sortIndex = position
                }
            }
        }
    }

    private struct Workouts: WorkoutRepository {
        let store: InMemoryStore
        func observeCompleted() -> AsyncStream<[WorkoutSummary]> { store.workoutFeed.stream() }
        func workout(id: UUID) async throws -> Workout? { store.snapshot.workouts.first { $0.id == id } }
        func history(exerciseID: UUID, limit: Int?) async throws -> [ExerciseSession] {
            let sessions = store.snapshot.workouts
                .filter { $0.endedAt != nil }
                .sorted { $0.startedAt > $1.startedAt }
                .flatMap { workout in
                    workout.exercises.filter { $0.exerciseID == exerciseID }.map {
                        ExerciseSession(workoutID: workout.id, startedAt: workout.startedAt, performed: $0)
                    }
                }
            return limit.map { Array(sessions.prefix($0)) } ?? sessions
        }
        func save(_ workout: Workout) async throws { store.change { $0.workouts.upsert(workout) } }
        func delete(id: UUID) async throws { store.change { $0.workouts.removeAll { $0.id == id } } }
        func loadActive() async throws -> ActiveWorkoutState? { store.snapshot.active }
        func saveActive(_ state: ActiveWorkoutState?) async throws { store.change { $0.active = state } }
        func finish(_ workout: Workout, updatedRun: ProgramRun?) async throws {
            store.change { contents in
                contents.workouts.upsert(workout)
                if let updatedRun { contents.runs.upsert(updatedRun) }
                contents.active = nil
            }
        }
    }

    private struct Programs: ProgramRepository {
        let store: InMemoryStore
        func observeRuns() -> AsyncStream<[ProgramRun]> { store.runFeed.stream() }
        func save(_ run: ProgramRun) async throws { store.change { $0.runs.upsert(run) } }
    }

    private struct Settings: SettingsStore {
        let store: InMemoryStore
        func observe() -> AsyncStream<AppSettings> { store.settingsFeed.stream() }
        func update(_ settings: AppSettings) async throws { store.change { $0.settings = settings } }
    }

    private struct Backup: BackupStore {
        let store: InMemoryStore
        func exportSnapshot() async throws -> BackupSnapshot {
            let contents = store.snapshot
            return BackupSnapshot(
                exportedAt: Fixtures.now, exercises: contents.exercises, routines: contents.routines,
                workouts: contents.workouts, programRuns: contents.runs, activeWorkout: contents.active,
                settings: contents.settings)
        }
        func replaceAll(with snapshot: BackupSnapshot) async throws {
            store.change { contents in
                contents.exercises = snapshot.exercises
                contents.routines = snapshot.routines
                contents.workouts = snapshot.workouts
                contents.runs = snapshot.programRuns
                contents.active = snapshot.activeWorkout
                contents.settings = snapshot.settings
            }
        }
    }
}

extension Array where Element: Identifiable {
    mutating func upsert(_ element: Element) {
        if let index = firstIndex(where: { $0.id == element.id }) {
            self[index] = element
        } else {
            append(element)
        }
    }
}
