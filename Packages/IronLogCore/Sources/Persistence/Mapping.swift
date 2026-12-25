import Domain
import Foundation

/// JSON stored inside a row. Fields added later to these types must be optional or have a decoding default.
enum Blob {
    static func encode(_ value: some Encodable) throws -> Data {
        try JSONEncoder().encode(value)
    }

    static func decode<Value: Decodable>(_ type: Value.Type = Value.self, from data: Data) throws -> Value {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw LocalStoreError.unreadableData("\(type): \(error)")
        }
    }
}

private func parse<Value: RawRepresentable>(_ raw: Value.RawValue) throws -> Value {
    guard let value = Value(rawValue: raw) else {
        throw LocalStoreError.unreadableData("\(Value.self): \(raw)")
    }
    return value
}

extension ExerciseRecord {
    convenience init(_ value: Exercise, position: Int) throws {
        self.init(
            id: value.id, position: position, name: value.name, primaryMuscle: value.primaryMuscle.rawValue,
            secondaryMuscles: try Blob.encode(value.secondaryMuscles), equipment: value.equipment.rawValue,
            loadKind: value.loadKind.rawValue, metric: value.metric.rawValue, isCustom: value.isCustom,
            isArchived: value.isArchived, notes: value.notes)
    }

    func update(from value: Exercise) throws {
        name = value.name
        primaryMuscle = value.primaryMuscle.rawValue
        secondaryMuscles = try Blob.encode(value.secondaryMuscles)
        equipment = value.equipment.rawValue
        loadKind = value.loadKind.rawValue
        metric = value.metric.rawValue
        isCustom = value.isCustom
        isArchived = value.isArchived
        notes = value.notes
    }

    func value() throws -> Exercise {
        Exercise(
            id: id, name: name, primaryMuscle: try parse(primaryMuscle),
            secondaryMuscles: try Blob.decode(from: secondaryMuscles), equipment: try parse(equipment),
            loadKind: try parse(loadKind), metric: try parse(metric), isCustom: isCustom, isArchived: isArchived,
            notes: notes)
    }
}

extension RoutineRecord {
    convenience init(_ value: Routine, position: Int) throws {
        self.init(
            id: value.id, position: position, name: value.name, notes: value.notes, sortIndex: value.sortIndex,
            updatedAt: value.updatedAt, exercises: try Blob.encode(value.exercises))
    }

    func update(from value: Routine) throws {
        name = value.name
        notes = value.notes
        sortIndex = value.sortIndex
        updatedAt = value.updatedAt
        exercises = try Blob.encode(value.exercises)
    }

    func value() throws -> Routine {
        Routine(
            id: id, name: name, notes: notes, exercises: try Blob.decode(from: exercises), sortIndex: sortIndex,
            updatedAt: updatedAt)
    }
}

extension WorkoutRecord {
    convenience init(_ value: Workout, position: Int, volumeKilograms: Double) throws {
        self.init(
            id: value.id, position: position, name: value.name, startedAt: value.startedAt, endedAt: value.endedAt,
            routineID: value.routineID, programRunID: value.programRunID, notes: value.notes,
            exerciseIDs: try Blob.encode(value.exercises.map(\.exerciseID)),
            completedSetCount: value.completedSetCount, volumeKilograms: volumeKilograms)
    }

    func update(from value: Workout, volumeKilograms: Double) throws {
        name = value.name
        startedAt = value.startedAt
        endedAt = value.endedAt
        routineID = value.routineID
        programRunID = value.programRunID
        notes = value.notes
        exerciseIDs = try Blob.encode(value.exercises.map(\.exerciseID))
        completedSetCount = value.completedSetCount
        self.volumeKilograms = volumeKilograms
    }

    /// `performed` must already be in display order.
    func value(performed: [PerformedExerciseRecord]) throws -> Workout {
        Workout(
            id: id, name: name, startedAt: startedAt, endedAt: endedAt, routineID: routineID,
            programRunID: programRunID, notes: notes, exercises: try performed.map { try $0.value() })
    }

    /// `nil` for a workout that has not ended.
    func summary() throws -> WorkoutSummary? {
        guard let endedAt else { return nil }
        return WorkoutSummary(
            id: id, name: name, startedAt: startedAt, endedAt: endedAt,
            exerciseIDs: try Blob.decode(from: exerciseIDs), completedSetCount: completedSetCount,
            volumeKilograms: volumeKilograms)
    }
}

extension Workout {
    fileprivate var completedSetCount: Int {
        exercises.reduce(0) { $0 + $1.sets.count(where: \.isCompleted) }
    }
}

extension PerformedExerciseRecord {
    convenience init(
        _ value: WorkoutExercise, position: Int, workout: Workout, workoutPosition: Int, volumeKilograms: Double
    ) throws {
        self.init(
            id: value.id, workoutID: workout.id, workoutPosition: workoutPosition, startedAt: workout.startedAt,
            isFinished: workout.endedAt != nil, position: position, exerciseID: value.exerciseID,
            programSlotID: value.programSlotID, supersetGroup: value.supersetGroup, restSeconds: value.restSeconds,
            notes: value.notes, sets: try Blob.encode(value.sets), volumeKilograms: volumeKilograms)
    }

    func value() throws -> WorkoutExercise {
        WorkoutExercise(
            id: id, exerciseID: exerciseID, programSlotID: programSlotID, supersetGroup: supersetGroup,
            restSeconds: restSeconds, notes: notes, sets: try Blob.decode(from: sets))
    }
}

extension ProgramRunRecord {
    convenience init(_ value: ProgramRun, position: Int) throws {
        self.init(
            id: value.id, position: position, startedAt: value.startedAt, cycle: value.cycle, week: value.week,
            dayIndex: value.dayIndex, status: value.status.rawValue, lastAppliedWorkoutID: value.lastAppliedWorkoutID,
            definition: try Blob.encode(value.definition), slotStates: try Blob.encode(value.slotStates))
    }

    func update(from value: ProgramRun) throws {
        startedAt = value.startedAt
        cycle = value.cycle
        week = value.week
        dayIndex = value.dayIndex
        status = value.status.rawValue
        lastAppliedWorkoutID = value.lastAppliedWorkoutID
        definition = try Blob.encode(value.definition)
        slotStates = try Blob.encode(value.slotStates)
    }

    func value() throws -> ProgramRun {
        ProgramRun(
            id: id, definition: try Blob.decode(from: definition), startedAt: startedAt, cycle: cycle, week: week,
            dayIndex: dayIndex, slotStates: try Blob.decode(from: slotStates), status: try parse(status),
            lastAppliedWorkoutID: lastAppliedWorkoutID)
    }
}

extension SettingsRecord {
    convenience init(_ value: AppSettings) throws {
        self.init(
            unit: value.unit.rawValue, defaultRestSeconds: value.defaultRestSeconds,
            weightIncrement: value.weightIncrement, barWeightKilograms: value.barWeight.kilograms,
            plates: try Blob.encode(value.plates))
    }

    func update(from value: AppSettings) throws {
        unit = value.unit.rawValue
        defaultRestSeconds = value.defaultRestSeconds
        weightIncrement = value.weightIncrement
        barWeightKilograms = value.barWeight.kilograms
        plates = try Blob.encode(value.plates)
    }

    func value() throws -> AppSettings {
        AppSettings(
            unit: try parse(unit), defaultRestSeconds: defaultRestSeconds, weightIncrement: weightIncrement,
            barWeight: Weight(kilograms: barWeightKilograms), plates: try Blob.decode(from: plates))
    }
}
