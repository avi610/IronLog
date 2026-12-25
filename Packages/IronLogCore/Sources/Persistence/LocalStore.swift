import Domain
import Foundation
import SwiftData

public enum LocalStoreError: Error, Equatable {
    /// A saved row holds something this version of the app cannot read.
    case unreadableData(String)
    /// A backup lists the same item twice.
    case duplicateID(UUID)
    /// The built-in exercise file is not in the app bundle.
    case catalogMissing
}

extension LocalStoreError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unreadableData: "The saved data is damaged, or was made by a newer version of IronLog."
        case .duplicateID: "The backup lists the same item twice."
        case .catalogMissing: "The built-in exercises are missing from the app. Installing it again over the top should fix this."
        }
    }
}

/// The app's saved data. Open one per file and share it: streams only report changes made through the same store.
public final class LocalStore: Sendable {
    private let storage: StorageActor
    private let feeds: Feeds
    private let now: @Sendable () -> Date

    public var exercises: any ExerciseRepository { Exercises(storage: storage, feeds: feeds) }
    public var routines: any RoutineRepository { Routines(storage: storage, feeds: feeds) }
    public var workouts: any WorkoutRepository { Workouts(storage: storage, feeds: feeds) }
    public var programs: any ProgramRepository { Programs(storage: storage, feeds: feeds) }
    public var settings: any SettingsStore { Settings(storage: storage, feeds: feeds) }
    public var backup: any BackupStore { Backup(storage: storage, now: now) }

    /// Opens the store file, creating it and its folder if needed, and adds any missing built-in exercises.
    /// - Parameter measurementSystem: picks the weight unit on first launch only.
    public static func open(
        at url: URL, measurementSystem: Locale.MeasurementSystem = Locale.current.measurementSystem,
        now: @escaping @Sendable () -> Date = { Date() }
    ) async throws -> LocalStore {
        try await open(location: .file(url), measurementSystem: measurementSystem, now: now)
    }

    /// A store that disappears when released, for tests. Seeded like a first launch.
    public static func inMemory(
        measurementSystem: Locale.MeasurementSystem = .metric, now: @escaping @Sendable () -> Date = { Date() }
    ) async throws -> LocalStore {
        try await open(location: .memory, measurementSystem: measurementSystem, now: now)
    }

    enum Location: Sendable {
        case file(URL)
        case memory
    }

    /// `willSave` runs just before each save, so tests can make one fail.
    /// `@concurrent` keeps opening the file off the caller's thread.
    @concurrent
    static func open(
        location: Location, measurementSystem: Locale.MeasurementSystem, now: @escaping @Sendable () -> Date,
        willSave: @escaping @Sendable () throws -> Void = {}
    ) async throws -> LocalStore {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let configuration: ModelConfiguration
        switch location {
        case .file(let url):
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        case .memory:
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        }
        let container = try ModelContainer(
            for: schema, migrationPlan: MigrationPlan.self, configurations: configuration)

        let defaults = AppSettings.defaults(for: measurementSystem == .us ? .lb : .kg)
        let feeds = Feeds(settings: defaults)
        let storage = StorageActor(modelContainer: container, feeds: feeds, willSave: willSave)
        try await storage.prepare(catalog: ExerciseCatalog.load(), defaultSettings: defaults)
        return LocalStore(storage: storage, feeds: feeds, now: now)
    }

    private init(storage: StorageActor, feeds: Feeds, now: @escaping @Sendable () -> Date) {
        self.storage = storage
        self.feeds = feeds
        self.now = now
    }
}

/// The latest saved values, streamed to subscribers.
struct Feeds: Sendable {
    let exercises = Broadcaster<[Exercise]>([])
    let routines = Broadcaster<[Routine]>([])
    let workouts = Broadcaster<[WorkoutSummary]>([])
    let runs = Broadcaster<[ProgramRun]>([])
    let settings: Broadcaster<AppSettings>

    init(settings: AppSettings) {
        self.settings = Broadcaster(settings)
    }
}

private struct Exercises: ExerciseRepository {
    let storage: StorageActor
    let feeds: Feeds
    func observeAll() -> AsyncStream<[Exercise]> { feeds.exercises.stream() }
    func save(_ exercise: Exercise) async throws { try await storage.save(exercise) }
    func removeOrArchive(id: UUID) async throws { try await storage.removeOrArchiveExercise(id: id) }
}

private struct Routines: RoutineRepository {
    let storage: StorageActor
    let feeds: Feeds
    func observeAll() -> AsyncStream<[Routine]> { feeds.routines.stream() }
    func save(_ routine: Routine) async throws { try await storage.save(routine) }
    func delete(id: UUID) async throws { try await storage.deleteRoutine(id: id) }
    func reorder(ids: [UUID]) async throws { try await storage.reorderRoutines(ids: ids) }
}

private struct Workouts: WorkoutRepository {
    let storage: StorageActor
    let feeds: Feeds
    func observeCompleted() -> AsyncStream<[WorkoutSummary]> { feeds.workouts.stream() }
    func workout(id: UUID) async throws -> Workout? { try await storage.workout(id: id) }
    func history(exerciseID: UUID, limit: Int?) async throws -> [ExerciseSession] {
        try await storage.history(exerciseID: exerciseID, limit: limit)
    }
    func save(_ workout: Workout) async throws { try await storage.save(workout) }
    func delete(id: UUID) async throws { try await storage.deleteWorkout(id: id) }
    func loadActive() async throws -> ActiveWorkoutState? { try await storage.loadActive() }
    func saveActive(_ state: ActiveWorkoutState?) async throws { try await storage.saveActive(state) }
    func finish(_ workout: Workout, updatedRun: ProgramRun?) async throws {
        try await storage.finish(workout, updatedRun: updatedRun)
    }
}

private struct Programs: ProgramRepository {
    let storage: StorageActor
    let feeds: Feeds
    func observeRuns() -> AsyncStream<[ProgramRun]> { feeds.runs.stream() }
    func save(_ run: ProgramRun) async throws { try await storage.save(run) }
}

private struct Settings: SettingsStore {
    let storage: StorageActor
    let feeds: Feeds
    func observe() -> AsyncStream<AppSettings> { feeds.settings.stream() }
    func update(_ settings: AppSettings) async throws { try await storage.save(settings) }
}

private struct Backup: BackupStore {
    let storage: StorageActor
    let now: @Sendable () -> Date
    func exportSnapshot() async throws -> BackupSnapshot { try await storage.exportSnapshot(at: now()) }
    func replaceAll(with snapshot: BackupSnapshot) async throws { try await storage.replaceAll(with: snapshot) }
}
