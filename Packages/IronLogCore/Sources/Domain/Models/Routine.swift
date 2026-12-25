import Foundation

public struct RoutineExercise: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var exerciseID: UUID
    /// Exercises sharing a number form a superset.
    public var supersetGroup: Int?
    public var restSeconds: Int
    public var sets: [SetTemplate]

    public init(
        id: UUID = UUID(), exerciseID: UUID, supersetGroup: Int? = nil,
        restSeconds: Int = 120, sets: [SetTemplate] = []
    ) {
        self.id = id
        self.exerciseID = exerciseID
        self.supersetGroup = supersetGroup
        self.restSeconds = restSeconds
        self.sets = sets
    }
}

public struct Routine: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var name: String
    public var notes: String
    public var exercises: [RoutineExercise]
    public var sortIndex: Int
    public var updatedAt: Date

    public init(
        id: UUID = UUID(), name: String, notes: String = "", exercises: [RoutineExercise] = [],
        sortIndex: Int = 0, updatedAt: Date
    ) {
        self.id = id
        self.name = name
        self.notes = notes
        self.exercises = exercises
        self.sortIndex = sortIndex
        self.updatedAt = updatedAt
    }
}
