import Foundation

public struct PersonalRecord: Sendable, Hashable {
    public enum Kind: String, Sendable, CaseIterable {
        case heaviestWeight, estimatedOneRepMax, mostRepsAtWeight, leastAssistance, longestDuration
    }

    public var exerciseID: UUID
    public var setID: UUID
    public var kind: Kind

    public init(exerciseID: UUID, setID: UUID, kind: Kind) {
        self.exerciseID = exerciseID
        self.setID = setID
        self.kind = kind
    }
}

extension Statistics {
    /// Records set by `performed` against `earlier` sessions, by the rules in docs/specs/domain.md.
    /// Returns none when there are no earlier sessions: the first one is the baseline.
    public static func records(
        in performed: WorkoutExercise, exercise: Exercise, earlier: [ExerciseSession]
    ) -> [PersonalRecord] {
        fatalError("Implemented in step 2 (calculations)")
    }
}
