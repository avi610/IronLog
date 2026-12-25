import Foundation

public enum Muscle: String, Codable, Sendable, CaseIterable {
    case chest, upperBack, lats, lowerBack, traps, shoulders, biceps, triceps, forearms
    case abs, obliques, quads, hamstrings, glutes, calves, adductors, abductors, neck, fullBody
}

public enum Equipment: String, Codable, Sendable, CaseIterable {
    case barbell, dumbbell, machine, cable, smithMachine, kettlebell, bodyweight, band, trapBar, ezBar, other
}

/// What a set's weight means.
public enum LoadKind: String, Codable, Sendable, CaseIterable {
    /// The weight lifted.
    case external
    /// Weight added to the body. No weight means bodyweight alone.
    case bodyweight
    /// Assistance as a positive number, so less is harder.
    case assisted
}

public enum SetMetric: String, Codable, Sendable, CaseIterable {
    case reps, duration
}

public struct Exercise: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var name: String
    public var primaryMuscle: Muscle
    public var secondaryMuscles: [Muscle]
    public var equipment: Equipment
    public var loadKind: LoadKind
    public var metric: SetMetric
    public var isCustom: Bool
    public var isArchived: Bool
    public var notes: String

    public init(
        id: UUID = UUID(), name: String, primaryMuscle: Muscle, secondaryMuscles: [Muscle] = [],
        equipment: Equipment, loadKind: LoadKind = .external, metric: SetMetric = .reps,
        isCustom: Bool = false, isArchived: Bool = false, notes: String = ""
    ) {
        self.id = id
        self.name = name
        self.primaryMuscle = primaryMuscle
        self.secondaryMuscles = secondaryMuscles
        self.equipment = equipment
        self.loadKind = loadKind
        self.metric = metric
        self.isCustom = isCustom
        self.isArchived = isArchived
        self.notes = notes
    }
}
