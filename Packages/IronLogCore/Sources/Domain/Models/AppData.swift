import Foundation

public struct AppSettings: Codable, Sendable, Hashable {
    public var unit: WeightUnit
    public var defaultRestSeconds: Int
    /// Smallest weight step, measured in `unit`.
    public var weightIncrement: Double
    public var barWeight: Weight
    /// Available plate sizes, one side.
    public var plates: [Weight]

    public init(unit: WeightUnit, defaultRestSeconds: Int, weightIncrement: Double, barWeight: Weight, plates: [Weight]) {
        self.unit = unit
        self.defaultRestSeconds = defaultRestSeconds
        self.weightIncrement = weightIncrement
        self.barWeight = barWeight
        self.plates = plates
    }

    public static func defaults(for unit: WeightUnit) -> AppSettings {
        switch unit {
        case .kg:
            AppSettings(
                unit: .kg, defaultRestSeconds: 120, weightIncrement: 2.5, barWeight: Weight(20, .kg),
                plates: [25, 20, 15, 10, 5, 2.5, 1.25].map { Weight($0, .kg) })
        case .lb:
            AppSettings(
                unit: .lb, defaultRestSeconds: 120, weightIncrement: 5, barWeight: Weight(45, .lb),
                plates: [45, 35, 25, 10, 5, 2.5].map { Weight($0, .lb) })
        }
    }
}

/// Everything the app stores. `formatVersion` changes only when old files need converting.
public struct BackupSnapshot: Codable, Sendable, Hashable {
    public static let currentFormatVersion = 1

    public var formatVersion: Int
    public var exportedAt: Date
    public var exercises: [Exercise]
    public var routines: [Routine]
    public var workouts: [Workout]
    public var programRuns: [ProgramRun]
    public var activeWorkout: ActiveWorkoutState?
    public var settings: AppSettings

    public init(
        formatVersion: Int = BackupSnapshot.currentFormatVersion, exportedAt: Date, exercises: [Exercise],
        routines: [Routine], workouts: [Workout], programRuns: [ProgramRun],
        activeWorkout: ActiveWorkoutState?, settings: AppSettings
    ) {
        self.formatVersion = formatVersion
        self.exportedAt = exportedAt
        self.exercises = exercises
        self.routines = routines
        self.workouts = workouts
        self.programRuns = programRuns
        self.activeWorkout = activeWorkout
        self.settings = settings
    }
}

/// The small file the Home Screen widgets read.
public struct WidgetSnapshot: Codable, Sendable, Hashable {
    public var generatedAt: Date
    public var nextWorkoutName: String?
    public var nextWorkoutDetail: String?
    public var sessionsThisWeek: Int
    public var volumeThisWeekKilograms: Double
    public var streakWeeks: Int
    public var unit: WeightUnit

    public init(
        generatedAt: Date, nextWorkoutName: String?, nextWorkoutDetail: String?, sessionsThisWeek: Int,
        volumeThisWeekKilograms: Double, streakWeeks: Int, unit: WeightUnit
    ) {
        self.generatedAt = generatedAt
        self.nextWorkoutName = nextWorkoutName
        self.nextWorkoutDetail = nextWorkoutDetail
        self.sessionsThisWeek = sessionsThisWeek
        self.volumeThisWeekKilograms = volumeThisWeekKilograms
        self.streakWeeks = streakWeeks
        self.unit = unit
    }
}
