import Foundation

public struct WorkoutExercise: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var exerciseID: UUID
    /// Links back to the program slot that planned this exercise.
    public var programSlotID: UUID?
    public var supersetGroup: Int?
    public var restSeconds: Int
    public var notes: String
    public var sets: [SetEntry]

    public init(
        id: UUID = UUID(), exerciseID: UUID, programSlotID: UUID? = nil, supersetGroup: Int? = nil,
        restSeconds: Int = 120, notes: String = "", sets: [SetEntry] = []
    ) {
        self.id = id
        self.exerciseID = exerciseID
        self.programSlotID = programSlotID
        self.supersetGroup = supersetGroup
        self.restSeconds = restSeconds
        self.notes = notes
        self.sets = sets
    }
}

public struct Workout: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var name: String
    public var startedAt: Date
    /// `nil` while the workout is active.
    public var endedAt: Date?
    public var routineID: UUID?
    public var programRunID: UUID?
    public var notes: String
    public var exercises: [WorkoutExercise]

    public init(
        id: UUID = UUID(), name: String, startedAt: Date, endedAt: Date? = nil, routineID: UUID? = nil,
        programRunID: UUID? = nil, notes: String = "", exercises: [WorkoutExercise] = []
    ) {
        self.id = id
        self.name = name
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.routineID = routineID
        self.programRunID = programRunID
        self.notes = notes
        self.exercises = exercises
    }
}

/// Stored as dates rather than a running counter, so it survives the app being closed.
public struct RestTimer: Codable, Sendable, Hashable {
    public var setID: UUID
    public var startedAt: Date
    public var endsAt: Date

    public init(setID: UUID, startedAt: Date, endsAt: Date) {
        self.setID = setID
        self.startedAt = startedAt
        self.endsAt = endsAt
    }

    public func remaining(at now: Date) -> TimeInterval {
        max(0, endsAt.timeIntervalSince(now))
    }
}

public struct ActiveWorkoutState: Codable, Sendable, Hashable {
    public var workout: Workout
    public var rest: RestTimer?

    public init(workout: Workout, rest: RestTimer? = nil) {
        self.workout = workout
        self.rest = rest
    }
}

/// A light row for history lists.
public struct WorkoutSummary: Sendable, Hashable, Identifiable {
    public let id: UUID
    public var name: String
    public var startedAt: Date
    public var endedAt: Date
    public var exerciseIDs: [UUID]
    public var completedSetCount: Int
    public var volumeKilograms: Double

    public init(
        id: UUID, name: String, startedAt: Date, endedAt: Date, exerciseIDs: [UUID],
        completedSetCount: Int, volumeKilograms: Double
    ) {
        self.id = id
        self.name = name
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.exerciseIDs = exerciseIDs
        self.completedSetCount = completedSetCount
        self.volumeKilograms = volumeKilograms
    }
}

/// One exercise as performed in one past workout.
public struct ExerciseSession: Sendable, Hashable, Identifiable {
    public var id: UUID { performed.id }
    public var workoutID: UUID
    public var startedAt: Date
    public var performed: WorkoutExercise

    public init(workoutID: UUID, startedAt: Date, performed: WorkoutExercise) {
        self.workoutID = workoutID
        self.startedAt = startedAt
        self.performed = performed
    }
}
