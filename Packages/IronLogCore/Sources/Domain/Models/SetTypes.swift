import Foundation

public enum SetKind: String, Codable, Sendable, CaseIterable {
    case warmup, working, drop, failure
}

public struct RepRange: Codable, Sendable, Hashable {
    public var min: Int
    public var max: Int

    public init(_ min: Int, _ max: Int) {
        self.min = Swift.min(min, max)
        self.max = Swift.max(min, max)
    }

    public init(_ reps: Int) {
        self.init(reps, reps)
    }
}

public struct SetTarget: Codable, Sendable, Hashable {
    public var reps: RepRange?
    public var weight: Weight?
    public var duration: TimeInterval?
    public var rpe: Double?
    /// "As many reps as possible": `reps.min` is the minimum to hit.
    public var isAMRAP: Bool

    public init(
        reps: RepRange? = nil, weight: Weight? = nil, duration: TimeInterval? = nil,
        rpe: Double? = nil, isAMRAP: Bool = false
    ) {
        self.reps = reps
        self.weight = weight
        self.duration = duration
        self.rpe = rpe
        self.isAMRAP = isAMRAP
    }
}

public struct SetTemplate: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var kind: SetKind
    public var target: SetTarget

    public init(id: UUID = UUID(), kind: SetKind = .working, target: SetTarget = SetTarget()) {
        self.id = id
        self.kind = kind
        self.target = target
    }
}

public struct SetEntry: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var kind: SetKind
    public var target: SetTarget?
    public var weight: Weight?
    public var reps: Int?
    public var duration: TimeInterval?
    public var rpe: Double?
    /// Set when the user checks the set off.
    public var completedAt: Date?

    public var isCompleted: Bool { completedAt != nil }

    public init(
        id: UUID = UUID(), kind: SetKind = .working, target: SetTarget? = nil, weight: Weight? = nil,
        reps: Int? = nil, duration: TimeInterval? = nil, rpe: Double? = nil, completedAt: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.target = target
        self.weight = weight
        self.reps = reps
        self.duration = duration
        self.rpe = rpe
        self.completedAt = completedAt
    }
}
