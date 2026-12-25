import Domain
import Foundation
import Programs

/// What a new workout is built from.
public enum WorkoutStart: Sendable, Hashable {
    case empty(name: String)
    case routine(Routine)
    case program(PlannedSession)
    /// The same exercises and sets as an old workout. Never advances a program.
    case repeating(Workout)
}

public enum SessionError: Error, Sendable, Hashable {
    /// `state` holds the workout that is already in progress. Offer Resume or Discard.
    case alreadyActive
    case noActiveWorkout
    /// The workout is being finished or discarded, so it cannot change.
    case closing
    case setNotFound(UUID)
    /// The set needs reps, or a duration for timed exercises, before it can be checked.
    case missingValues(setID: UUID)
    /// Checked sets whose reps or duration were cleared afterwards. Fix or uncheck them, then finish.
    case incompleteSets([UUID])
    /// Nothing is checked, so the workout can only be discarded.
    case nothingCompleted
    /// The workout is still in memory. Saving is tried again on the next change or `flush()`.
    case saveFailed(String)
    /// The saved workout could not be read. Call `restore()` to try again or `discard()` to give up on it.
    case loadFailed(String)
    /// Past performances could not be read, so previous values or records are missing.
    case historyUnavailable(String)
}

extension SessionError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .alreadyActive: "A workout is already in progress."
        case .noActiveWorkout: "No workout is in progress."
        case .closing: "The workout is being closed."
        case .setNotFound: "That set is no longer in the workout."
        case .missingValues: "Enter the reps or time first."
        case .incompleteSets: "Some checked sets have no reps or time."
        case .nothingCompleted: "Check at least one set to finish, or discard the workout."
        case .saveFailed(let reason): "The workout could not be saved. \(reason)"
        case .loadFailed(let reason): "The workout in progress could not be loaded. \(reason)"
        case .historyUnavailable(let reason): "Past workouts could not be loaded. \(reason)"
        }
    }
}

public struct WorkoutSummaryResult: Sendable, Hashable {
    /// The workout as stored: checked sets only.
    public var workout: Workout
    public var duration: TimeInterval
    public var volumeKilograms: Double
    /// Every checked set, warm-ups included, as in `WorkoutSummary`.
    public var completedSetCount: Int
    public var records: [PersonalRecord]
    public var programChanges: [ProgressionChange]

    public init(
        workout: Workout, duration: TimeInterval, volumeKilograms: Double, completedSetCount: Int,
        records: [PersonalRecord], programChanges: [ProgressionChange]
    ) {
        self.workout = workout
        self.duration = duration
        self.volumeKilograms = volumeKilograms
        self.completedSetCount = completedSetCount
        self.records = records
        self.programChanges = programChanges
    }
}

public struct NoRestAlerts: RestAlerting {
    public init() {}
    public func schedule(_ rest: RestTimer) async {}
    public func cancel() async {}
}

public struct NoActivity: ActivityPresenting {
    public init() {}
    public func update(_ state: ActiveWorkoutState?) async {}
}

public struct SessionDependencies: Sendable {
    public typealias Records = @Sendable (
        _ performed: WorkoutExercise, _ exercise: Exercise, _ earlier: [ExerciseSession]
    ) -> [PersonalRecord]
    public typealias Advance = @Sendable (
        _ run: ProgramRun, _ workout: Workout
    ) -> (run: ProgramRun, changes: [ProgressionChange])

    public var workouts: any WorkoutRepository
    public var exercises: any ExerciseRepository
    public var programs: any ProgramRepository
    public var settings: any SettingsStore
    public var alerts: any RestAlerting
    public var activity: any ActivityPresenting
    public var now: @Sendable () -> Date
    /// Times the pause before typed values are saved.
    public var clock: any Clock<Duration>
    public var records: Records
    public var advance: Advance
    /// Runs in the background after a workout is stored, for backups and widgets. Calls never overlap.
    public var onFinished: @Sendable (Workout) async -> Void

    public init(
        workouts: any WorkoutRepository, exercises: any ExerciseRepository,
        programs: any ProgramRepository, settings: any SettingsStore,
        alerts: any RestAlerting = NoRestAlerts(), activity: any ActivityPresenting = NoActivity(),
        now: @escaping @Sendable () -> Date, clock: any Clock<Duration> = ContinuousClock(),
        records: @escaping Records = { Statistics.records(in: $0, exercise: $1, earlier: $2) },
        advance: @escaping Advance = { ProgressionEngine.advance($0, with: $1) },
        onFinished: @escaping @Sendable (Workout) async -> Void = { _ in }
    ) {
        self.workouts = workouts
        self.exercises = exercises
        self.programs = programs
        self.settings = settings
        self.alerts = alerts
        self.activity = activity
        self.now = now
        self.clock = clock
        self.records = records
        self.advance = advance
        self.onFinished = onFinished
    }
}
