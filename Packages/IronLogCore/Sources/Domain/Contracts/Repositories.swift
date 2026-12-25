import Foundation

// Every stream emits the current value on subscription, then again after each change.

public protocol ExerciseRepository: Sendable {
    func observeAll() -> AsyncStream<[Exercise]>
    func save(_ exercise: Exercise) async throws
    /// Archives an exercise that is built in or has been used; otherwise deletes it.
    func removeOrArchive(id: UUID) async throws
}

public protocol RoutineRepository: Sendable {
    func observeAll() -> AsyncStream<[Routine]>
    func save(_ routine: Routine) async throws
    func delete(id: UUID) async throws
    func reorder(ids: [UUID]) async throws
}

public protocol WorkoutRepository: Sendable {
    /// Newest first.
    func observeCompleted() -> AsyncStream<[WorkoutSummary]>
    func workout(id: UUID) async throws -> Workout?
    /// Completed workouts containing the exercise, newest first.
    func history(exerciseID: UUID, limit: Int?) async throws -> [ExerciseSession]
    func save(_ workout: Workout) async throws
    func delete(id: UUID) async throws
    func loadActive() async throws -> ActiveWorkoutState?
    func saveActive(_ state: ActiveWorkoutState?) async throws
    /// Stores the workout and advanced run and clears the active workout, all or nothing.
    func finish(_ workout: Workout, updatedRun: ProgramRun?) async throws
}

public protocol ProgramRepository: Sendable {
    func observeRuns() -> AsyncStream<[ProgramRun]>
    func save(_ run: ProgramRun) async throws
}

public protocol SettingsStore: Sendable {
    func observe() -> AsyncStream<AppSettings>
    func update(_ settings: AppSettings) async throws
}

public protocol BackupStore: Sendable {
    func exportSnapshot() async throws -> BackupSnapshot
    /// Replaces all stored data, all or nothing. Finish or discard the active workout first:
    /// a running session would save over the imported one.
    func replaceAll(with snapshot: BackupSnapshot) async throws
}

// Side effects triggered by the workout session.

public protocol RestAlerting: Sendable {
    /// Replaces any alert scheduled earlier.
    func schedule(_ rest: RestTimer) async
    func cancel() async
}

public protocol ActivityPresenting: Sendable {
    /// `nil` ends the Live Activity. Called after every edit, so skip updates that change nothing visible.
    func update(_ state: ActiveWorkoutState?) async
}

public protocol WidgetPublishing: Sendable {
    func publish(_ snapshot: WidgetSnapshot) async
}
