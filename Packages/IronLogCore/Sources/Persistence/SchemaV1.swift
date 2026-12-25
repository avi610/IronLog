import Foundation
import SwiftData

/// The first saved layout. Never edit it after release: add `SchemaV2` and a migration stage.
///
/// Properties holding `Data` are JSON written by `Blob`. `position` is insertion order.
/// IDs are not marked unique because SwiftData would then overwrite silently on conflict;
/// `StorageActor` is the only writer and replaces rows by ID itself.
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            ExerciseRecord.self, RoutineRecord.self, WorkoutRecord.self, PerformedExerciseRecord.self,
            ProgramRunRecord.self, ActiveWorkoutRecord.self, SettingsRecord.self,
        ]
    }

    @Model
    final class ExerciseRecord {
        #Index<ExerciseRecord>([\.id])

        var id: UUID
        var position: Int
        var name: String
        var primaryMuscle: String
        /// `[Muscle]`
        var secondaryMuscles: Data
        var equipment: String
        var loadKind: String
        var metric: String
        var isCustom: Bool
        var isArchived: Bool
        var notes: String

        init(
            id: UUID, position: Int, name: String, primaryMuscle: String, secondaryMuscles: Data, equipment: String,
            loadKind: String, metric: String, isCustom: Bool, isArchived: Bool, notes: String
        ) {
            self.id = id
            self.position = position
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

    @Model
    final class RoutineRecord {
        var id: UUID
        var position: Int
        var name: String
        var notes: String
        var sortIndex: Int
        var updatedAt: Date
        /// `[RoutineExercise]`
        var exercises: Data

        init(id: UUID, position: Int, name: String, notes: String, sortIndex: Int, updatedAt: Date, exercises: Data) {
            self.id = id
            self.position = position
            self.name = name
            self.notes = notes
            self.sortIndex = sortIndex
            self.updatedAt = updatedAt
            self.exercises = exercises
        }
    }

    /// Everything a history list shows. The sets live in `PerformedExerciseRecord`.
    @Model
    final class WorkoutRecord {
        #Index<WorkoutRecord>([\.id], [\.startedAt])

        var id: UUID
        var position: Int
        var name: String
        var startedAt: Date
        var endedAt: Date?
        var routineID: UUID?
        var programRunID: UUID?
        var notes: String
        /// `[UUID]` in display order.
        var exerciseIDs: Data
        var completedSetCount: Int
        var volumeKilograms: Double

        init(
            id: UUID, position: Int, name: String, startedAt: Date, endedAt: Date?, routineID: UUID?,
            programRunID: UUID?, notes: String, exerciseIDs: Data, completedSetCount: Int, volumeKilograms: Double
        ) {
            self.id = id
            self.position = position
            self.name = name
            self.startedAt = startedAt
            self.endedAt = endedAt
            self.routineID = routineID
            self.programRunID = programRunID
            self.notes = notes
            self.exerciseIDs = exerciseIDs
            self.completedSetCount = completedSetCount
            self.volumeKilograms = volumeKilograms
        }
    }

    /// One exercise in one workout. `workoutPosition`, `startedAt` and `isFinished` are copied
    /// from the workout so that exercise history needs no join.
    @Model
    final class PerformedExerciseRecord {
        #Index<PerformedExerciseRecord>([\.exerciseID, \.startedAt], [\.workoutID])

        var id: UUID
        var workoutID: UUID
        var workoutPosition: Int
        var startedAt: Date
        var isFinished: Bool
        /// Place within the workout.
        var position: Int
        var exerciseID: UUID
        var programSlotID: UUID?
        var supersetGroup: Int?
        var restSeconds: Int
        var notes: String
        /// `[SetEntry]`
        var sets: Data
        var volumeKilograms: Double

        init(
            id: UUID, workoutID: UUID, workoutPosition: Int, startedAt: Date, isFinished: Bool, position: Int,
            exerciseID: UUID, programSlotID: UUID?, supersetGroup: Int?, restSeconds: Int, notes: String,
            sets: Data, volumeKilograms: Double
        ) {
            self.id = id
            self.workoutID = workoutID
            self.workoutPosition = workoutPosition
            self.startedAt = startedAt
            self.isFinished = isFinished
            self.position = position
            self.exerciseID = exerciseID
            self.programSlotID = programSlotID
            self.supersetGroup = supersetGroup
            self.restSeconds = restSeconds
            self.notes = notes
            self.sets = sets
            self.volumeKilograms = volumeKilograms
        }
    }

    @Model
    final class ProgramRunRecord {
        var id: UUID
        var position: Int
        var startedAt: Date
        var cycle: Int
        var week: Int
        var dayIndex: Int
        var status: String
        var lastAppliedWorkoutID: UUID?
        /// `ProgramDefinition`
        var definition: Data
        /// `[SlotState]`
        var slotStates: Data

        init(
            id: UUID, position: Int, startedAt: Date, cycle: Int, week: Int, dayIndex: Int, status: String,
            lastAppliedWorkoutID: UUID?, definition: Data, slotStates: Data
        ) {
            self.id = id
            self.position = position
            self.startedAt = startedAt
            self.cycle = cycle
            self.week = week
            self.dayIndex = dayIndex
            self.status = status
            self.lastAppliedWorkoutID = lastAppliedWorkoutID
            self.definition = definition
            self.slotStates = slotStates
        }
    }

    /// Zero or one row. Rewritten on every change during a workout, so it is one small value.
    @Model
    final class ActiveWorkoutRecord {
        /// `ActiveWorkoutState`
        var state: Data

        init(state: Data) {
            self.state = state
        }
    }

    /// One row.
    @Model
    final class SettingsRecord {
        var unit: String
        var defaultRestSeconds: Int
        var weightIncrement: Double
        var barWeightKilograms: Double
        /// `[Weight]`
        var plates: Data

        init(
            unit: String, defaultRestSeconds: Int, weightIncrement: Double, barWeightKilograms: Double, plates: Data
        ) {
            self.unit = unit
            self.defaultRestSeconds = defaultRestSeconds
            self.weightIncrement = weightIncrement
            self.barWeightKilograms = barWeightKilograms
            self.plates = plates
        }
    }
}

enum MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

typealias ExerciseRecord = SchemaV1.ExerciseRecord
typealias RoutineRecord = SchemaV1.RoutineRecord
typealias WorkoutRecord = SchemaV1.WorkoutRecord
typealias PerformedExerciseRecord = SchemaV1.PerformedExerciseRecord
typealias ProgramRunRecord = SchemaV1.ProgramRunRecord
typealias ActiveWorkoutRecord = SchemaV1.ActiveWorkoutRecord
typealias SettingsRecord = SchemaV1.SettingsRecord
