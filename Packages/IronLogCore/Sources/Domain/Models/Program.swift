import Foundation

public struct PercentSet: Codable, Sendable, Hashable {
    /// Fraction of the training max, such as 0.85.
    public var fraction: Double
    public var reps: Int
    public var isAMRAP: Bool

    public init(_ fraction: Double, reps: Int, isAMRAP: Bool = false) {
        self.fraction = fraction
        self.reps = reps
        self.isAMRAP = isAMRAP
    }
}

public enum ProgressionRule: Codable, Sendable, Hashable {
    case linear(sets: Int, reps: Int, incrementKg: Double, failuresBeforeDeload: Int, deloadFactor: Double)
    case doubleProgression(sets: Int, reps: RepRange, incrementKg: Double)
    /// One inner array per week of the cycle.
    case percentage(weeks: [[PercentSet]], cycleIncrementKg: Double)
}

public struct ProgramSlot: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var exerciseID: UUID
    public var rule: ProgressionRule
    public var restSeconds: Int

    public init(id: UUID, exerciseID: UUID, rule: ProgressionRule, restSeconds: Int = 180) {
        self.id = id
        self.exerciseID = exerciseID
        self.rule = rule
        self.restSeconds = restSeconds
    }
}

public struct ProgramDay: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var name: String
    public var slots: [ProgramSlot]

    public init(id: UUID, name: String, slots: [ProgramSlot]) {
        self.id = id
        self.name = name
        self.slots = slots
    }
}

public struct ProgramDefinition: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public var name: String
    public var summary: String
    public var weeksPerCycle: Int
    public var days: [ProgramDay]

    public init(id: UUID, name: String, summary: String, weeksPerCycle: Int, days: [ProgramDay]) {
        self.id = id
        self.name = name
        self.summary = summary
        self.weeksPerCycle = weeksPerCycle
        self.days = days
    }
}

public struct SlotState: Codable, Sendable, Hashable {
    public var slotID: UUID
    /// Working weight, or training max for percentage rules. Never rounded.
    public var weight: Weight
    public var consecutiveFailures: Int

    public init(slotID: UUID, weight: Weight, consecutiveFailures: Int = 0) {
        self.slotID = slotID
        self.weight = weight
        self.consecutiveFailures = consecutiveFailures
    }
}

public enum ProgramStatus: String, Codable, Sendable {
    case active, paused, ended
}

public struct ProgramRun: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    /// A copy, so later app updates cannot change a run in progress.
    public var definition: ProgramDefinition
    public var startedAt: Date
    /// Cycle, week and day all count from zero.
    public var cycle: Int
    public var week: Int
    public var dayIndex: Int
    public var slotStates: [SlotState]
    public var status: ProgramStatus
    public var lastAppliedWorkoutID: UUID?

    public init(
        id: UUID = UUID(), definition: ProgramDefinition, startedAt: Date, cycle: Int = 0, week: Int = 0,
        dayIndex: Int = 0, slotStates: [SlotState], status: ProgramStatus = .active,
        lastAppliedWorkoutID: UUID? = nil
    ) {
        self.id = id
        self.definition = definition
        self.startedAt = startedAt
        self.cycle = cycle
        self.week = week
        self.dayIndex = dayIndex
        self.slotStates = slotStates
        self.status = status
        self.lastAppliedWorkoutID = lastAppliedWorkoutID
    }
}

public struct PlannedSession: Sendable, Hashable {
    public var programRunID: UUID
    public var name: String
    public var exercises: [WorkoutExercise]

    public init(programRunID: UUID, name: String, exercises: [WorkoutExercise]) {
        self.programRunID = programRunID
        self.name = name
        self.exercises = exercises
    }
}

public struct ProgressionChange: Sendable, Hashable, Identifiable {
    public enum Reason: Sendable, Hashable { case increased, held, deloaded }

    public var id: UUID { slotID }
    public var slotID: UUID
    public var exerciseID: UUID
    public var from: Weight
    public var to: Weight
    public var reason: Reason

    public init(slotID: UUID, exerciseID: UUID, from: Weight, to: Weight, reason: Reason) {
        self.slotID = slotID
        self.exerciseID = exerciseID
        self.from = from
        self.to = to
        self.reason = reason
    }
}
