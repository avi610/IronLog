import Domain
import Foundation
import SwiftData

/// The only code that reads or writes the store file.
///
/// Each operation uses its own `ModelContext`, which never leaves the method that made it. A failed
/// write throws its context away, so undo does not depend on `rollback()`, and each save is one
/// database transaction.
///
/// This is a plain actor, not a `@ModelActor`: that macro's executor runs work on the caller's
/// thread, so saves started by the UI would block the main thread.
actor StorageActor {
    private let modelContainer: ModelContainer
    private let feeds: Feeds
    private let willSave: @Sendable () throws -> Void

    init(modelContainer: ModelContainer, feeds: Feeds, willSave: @escaping @Sendable () throws -> Void) {
        self.modelContainer = modelContainer
        self.feeds = feeds
        self.willSave = willSave
    }

    private struct FeedSet: OptionSet {
        let rawValue: Int
        static let exercises = FeedSet(rawValue: 1)
        static let routines = FeedSet(rawValue: 2)
        static let workouts = FeedSet(rawValue: 4)
        static let runs = FeedSet(rawValue: 8)
        static let settings = FeedSet(rawValue: 16)
        static let all: FeedSet = [.exercises, .routines, .workouts, .runs, .settings]
    }

    private func newContext() -> ModelContext {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        return context
    }

    /// Runs `body`, saves, then updates the feeds it returns. Feed values are read before saving,
    /// so a value that cannot be read back fails the whole write.
    private func write(_ body: (ModelContext) throws -> FeedSet) throws {
        let context = newContext()
        let touched = try body(context)
        guard context.hasChanges || touched == .all else { return }

        let exercises = touched.contains(.exercises) ? try context.exercises() : nil
        let routines = touched.contains(.routines) ? try context.routines() : nil
        let workouts = touched.contains(.workouts) ? try context.summaries() : nil
        let runs = touched.contains(.runs) ? try context.runs() : nil
        let settings = touched.contains(.settings) ? try context.settingsRecord()?.value() : nil

        try willSave()
        try context.save()

        Self.send(exercises, to: feeds.exercises)
        Self.send(routines, to: feeds.routines)
        Self.send(workouts, to: feeds.workouts)
        Self.send(runs, to: feeds.runs)
        Self.send(settings, to: feeds.settings)
    }

    private static func send<Value: Equatable>(_ value: Value?, to feed: Broadcaster<Value>) {
        if let value, value != feed.value { feed.send(value) }
    }

    // MARK: Launch

    /// Adds what is missing, never changes what is there, and fills the feeds.
    func prepare(catalog: [Exercise], defaultSettings: AppSettings) throws {
        try write { context in
            let saved = Set(try context.fetch(FetchDescriptor<ExerciseRecord>()).map(\.id))
            let missing = catalog.filter { !saved.contains($0.id) }
            let first = try context.nextPosition(\ExerciseRecord.position)
            for (offset, exercise) in missing.enumerated() {
                context.insert(try ExerciseRecord(exercise, position: first + offset))
            }
            if try context.settingsRecord() == nil {
                context.insert(try SettingsRecord(defaultSettings))
            }
            return .all
        }
    }

    // MARK: Exercises

    func save(_ exercise: Exercise) throws {
        try write { context in
            let id = exercise.id
            let record = try context.first(#Predicate<ExerciseRecord> { $0.id == id })
            let previous = try record?.value()
            if let record {
                try record.update(from: exercise)
            } else {
                context.insert(
                    try ExerciseRecord(exercise, position: context.nextPosition(\ExerciseRecord.position)))
            }
            if previous?.loadKind == exercise.loadKind, previous?.metric == exercise.metric {
                return .exercises
            }
            try context.recomputeVolume(for: exercise)
            return [.exercises, .workouts]
        }
    }

    func removeOrArchiveExercise(id: UUID) throws {
        try write { context in
            guard let record = try context.first(#Predicate<ExerciseRecord> { $0.id == id }) else { return [] }
            if try !record.isCustom || context.isExerciseUsed(id: id) {
                record.isArchived = true
            } else {
                context.delete(record)
            }
            return .exercises
        }
    }

    // MARK: Routines

    func save(_ routine: Routine) throws {
        try write { context in
            let id = routine.id
            if let record = try context.first(#Predicate<RoutineRecord> { $0.id == id }) {
                try record.update(from: routine)
            } else {
                context.insert(try RoutineRecord(routine, position: context.nextPosition(\RoutineRecord.position)))
            }
            return .routines
        }
    }

    func deleteRoutine(id: UUID) throws {
        try write { context in
            guard let record = try context.first(#Predicate<RoutineRecord> { $0.id == id }) else { return [] }
            context.delete(record)
            return .routines
        }
    }

    /// Routines not listed keep their place number.
    func reorderRoutines(ids: [UUID]) throws {
        try write { context in
            let records = try context.fetch(FetchDescriptor<RoutineRecord>())
            for (index, id) in ids.enumerated() {
                records.first { $0.id == id }?.sortIndex = index
            }
            return .routines
        }
    }

    // MARK: Workouts

    func workout(id: UUID) throws -> Workout? {
        let context = newContext()
        guard let record = try context.first(#Predicate<WorkoutRecord> { $0.id == id }) else { return nil }
        return try record.value(performed: context.performed(workoutID: id))
    }

    func history(exerciseID: UUID, limit: Int?) throws -> [ExerciseSession] {
        if let limit, limit <= 0 { return [] }
        var descriptor = FetchDescriptor<PerformedExerciseRecord>(
            predicate: #Predicate { $0.exerciseID == exerciseID && $0.isFinished },
            sortBy: [
                SortDescriptor(\.startedAt, order: .reverse), SortDescriptor(\.workoutPosition),
                SortDescriptor(\.position),
            ])
        descriptor.fetchLimit = limit
        return try newContext().fetch(descriptor).map {
            ExerciseSession(workoutID: $0.workoutID, startedAt: $0.startedAt, performed: try $0.value())
        }
    }

    func save(_ workout: Workout) throws {
        try write { context in
            try context.upsert(workout)
            return .workouts
        }
    }

    func deleteWorkout(id: UUID) throws {
        try write { context in
            guard let record = try context.first(#Predicate<WorkoutRecord> { $0.id == id }) else { return [] }
            for performed in try context.performed(workoutID: id) { context.delete(performed) }
            context.delete(record)
            return .workouts
        }
    }

    func loadActive() throws -> ActiveWorkoutState? {
        try newContext().activeState()
    }

    func saveActive(_ state: ActiveWorkoutState?) throws {
        try write { context in
            try context.setActive(state)
            return []
        }
    }

    func finish(_ workout: Workout, updatedRun: ProgramRun?) throws {
        try write { context in
            try context.upsert(workout)
            if let updatedRun { try context.upsert(updatedRun) }
            try context.setActive(nil)
            return updatedRun == nil ? .workouts : [.workouts, .runs]
        }
    }

    // MARK: Programs and settings

    func save(_ run: ProgramRun) throws {
        try write { context in
            try context.upsert(run)
            return .runs
        }
    }

    func save(_ settings: AppSettings) throws {
        try write { context in
            if let record = try context.settingsRecord() {
                try record.update(from: settings)
            } else {
                context.insert(try SettingsRecord(settings))
            }
            return .settings
        }
    }

    // MARK: Backup

    func exportSnapshot(at date: Date) throws -> BackupSnapshot {
        let context = newContext()
        let performed = Dictionary(
            grouping: try context.fetch(
                FetchDescriptor<PerformedExerciseRecord>(sortBy: [SortDescriptor(\.position)])),
            by: \.workoutID)
        let workouts = try context.fetch(FetchDescriptor<WorkoutRecord>(sortBy: [SortDescriptor(\.position)]))
        let routines = try context.fetch(FetchDescriptor<RoutineRecord>(sortBy: [SortDescriptor(\.position)]))
        return BackupSnapshot(
            exportedAt: date, exercises: try context.exercises(), routines: try routines.map { try $0.value() },
            workouts: try workouts.map { try $0.value(performed: performed[$0.id] ?? []) },
            programRuns: try context.runs(), activeWorkout: try context.activeState(),
            settings: try context.settingsRecord()?.value() ?? feeds.settings.value)
    }

    /// If the backup has several active program runs, only the last stays active,
    /// as if they had been saved in order.
    func replaceAll(with snapshot: BackupSnapshot) throws {
        try Self.requireUnique(snapshot.exercises)
        try Self.requireUnique(snapshot.routines)
        try Self.requireUnique(snapshot.workouts)
        try Self.requireUnique(snapshot.programRuns)
        try write { context in
            try context.deleteAll(ExerciseRecord.self)
            try context.deleteAll(RoutineRecord.self)
            try context.deleteAll(WorkoutRecord.self)
            try context.deleteAll(PerformedExerciseRecord.self)
            try context.deleteAll(ProgramRunRecord.self)
            try context.deleteAll(ActiveWorkoutRecord.self)
            try context.deleteAll(SettingsRecord.self)

            for (position, exercise) in snapshot.exercises.enumerated() {
                context.insert(try ExerciseRecord(exercise, position: position))
            }
            for (position, routine) in snapshot.routines.enumerated() {
                context.insert(try RoutineRecord(routine, position: position))
            }
            let exercises = Dictionary(uniqueKeysWithValues: snapshot.exercises.map { ($0.id, $0) })
            for (position, workout) in snapshot.workouts.enumerated() {
                let volume = try context.insertPerformed(of: workout, workoutPosition: position, exercises: exercises)
                context.insert(try WorkoutRecord(workout, position: position, volumeKilograms: volume))
            }
            let lastActive = snapshot.programRuns.lastIndex { $0.status == .active }
            for (position, run) in snapshot.programRuns.enumerated() {
                var run = run
                if run.status == .active, position != lastActive { run.status = .paused }
                context.insert(try ProgramRunRecord(run, position: position))
            }
            if let active = snapshot.activeWorkout {
                context.insert(ActiveWorkoutRecord(state: try Blob.encode(active)))
            }
            context.insert(try SettingsRecord(snapshot.settings))
            return .all
        }
    }

    private static func requireUnique<Item: Identifiable>(_ items: [Item]) throws where Item.ID == UUID {
        var seen = Set<UUID>()
        for item in items where !seen.insert(item.id).inserted {
            throw LocalStoreError.duplicateID(item.id)
        }
    }
}

// MARK: - Queries

extension ModelContext {
    fileprivate func first<Record: PersistentModel>(_ predicate: Predicate<Record>) throws -> Record? {
        var descriptor = FetchDescriptor(predicate: predicate)
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first
    }

    fileprivate func nextPosition<Record: PersistentModel>(_ position: KeyPath<Record, Int> & Sendable) throws -> Int {
        var descriptor = FetchDescriptor<Record>(sortBy: [SortDescriptor(position, order: .reverse)])
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first.map { $0[keyPath: position] + 1 } ?? 0
    }

    fileprivate func deleteAll<Record: PersistentModel>(_ type: Record.Type) throws {
        for record in try fetch(FetchDescriptor<Record>()) { delete(record) }
    }

    fileprivate func exercises() throws -> [Exercise] {
        try fetch(FetchDescriptor<ExerciseRecord>(sortBy: [SortDescriptor(\.position)])).map { try $0.value() }
    }

    fileprivate func routines() throws -> [Routine] {
        try fetch(
            FetchDescriptor<RoutineRecord>(sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.position)])
        ).map { try $0.value() }
    }

    fileprivate func runs() throws -> [ProgramRun] {
        try fetch(FetchDescriptor<ProgramRunRecord>(sortBy: [SortDescriptor(\.position)])).map { try $0.value() }
    }

    /// Completed workouts, newest first.
    fileprivate func summaries() throws -> [WorkoutSummary] {
        try fetch(
            FetchDescriptor<WorkoutRecord>(
                sortBy: [SortDescriptor(\.startedAt, order: .reverse), SortDescriptor(\.position)])
        ).compactMap { try $0.summary() }
    }

    fileprivate func performed(workoutID: UUID) throws -> [PerformedExerciseRecord] {
        try fetch(
            FetchDescriptor(
                predicate: #Predicate { $0.workoutID == workoutID }, sortBy: [SortDescriptor(\.position)]))
    }

    fileprivate func settingsRecord() throws -> SettingsRecord? {
        try fetch(FetchDescriptor<SettingsRecord>()).first
    }

    fileprivate func activeState() throws -> ActiveWorkoutState? {
        try fetch(FetchDescriptor<ActiveWorkoutRecord>()).first.map { try Blob.decode(from: $0.state) }
    }

    fileprivate func isExerciseUsed(id: UUID) throws -> Bool {
        let performed = FetchDescriptor<PerformedExerciseRecord>(predicate: #Predicate { $0.exerciseID == id })
        if try fetchCount(performed) > 0 { return true }
        if try routines().contains(where: { $0.exercises.contains { $0.exerciseID == id } }) { return true }
        if try activeState()?.workout.exercises.contains(where: { $0.exerciseID == id }) == true { return true }
        return try runs().contains { $0.definition.days.contains { $0.slots.contains { $0.exerciseID == id } } }
    }
}

// MARK: - Changes shared by several operations

extension ModelContext {
    fileprivate func upsert(_ workout: Workout) throws {
        let id = workout.id
        let ids = workout.exercises.map(\.exerciseID)
        let exercises = try fetch(FetchDescriptor<ExerciseRecord>(predicate: #Predicate { ids.contains($0.id) }))
            .map { ($0.id, try $0.value()) }
        let record = try first(#Predicate<WorkoutRecord> { $0.id == id })
        let position = try record?.position ?? nextPosition(\WorkoutRecord.position)
        for old in try performed(workoutID: id) { delete(old) }
        let volume = try insertPerformed(
            of: workout, workoutPosition: position, exercises: Dictionary(uniqueKeysWithValues: exercises))
        if let record {
            try record.update(from: workout, volumeKilograms: volume)
        } else {
            insert(try WorkoutRecord(workout, position: position, volumeKilograms: volume))
        }
    }

    /// Returns the workout's total volume.
    fileprivate func insertPerformed(
        of workout: Workout, workoutPosition: Int, exercises: [UUID: Exercise]
    ) throws -> Double {
        var total = 0.0
        for (position, performed) in workout.exercises.enumerated() {
            let volume = exercises[performed.exerciseID].map {
                Statistics.volumeKilograms(of: performed, exercise: $0)
            } ?? 0
            total += volume
            insert(
                try PerformedExerciseRecord(
                    performed, position: position, workout: workout, workoutPosition: workoutPosition,
                    volumeKilograms: volume))
        }
        return total
    }

    /// Updates stored volumes after a change to how `exercise` is counted.
    fileprivate func recomputeVolume(for exercise: Exercise) throws {
        let id = exercise.id
        let changed = try fetch(
            FetchDescriptor<PerformedExerciseRecord>(predicate: #Predicate { $0.exerciseID == id }))
        guard !changed.isEmpty else { return }
        for record in changed {
            record.volumeKilograms = Statistics.volumeKilograms(of: try record.value(), exercise: exercise)
        }

        let workoutIDs = Array(Set(changed.map(\.workoutID)))
        let workouts = try fetch(FetchDescriptor<WorkoutRecord>(predicate: #Predicate { workoutIDs.contains($0.id) }))
        let performed = Dictionary(
            grouping: try fetch(
                FetchDescriptor<PerformedExerciseRecord>(
                    predicate: #Predicate { workoutIDs.contains($0.workoutID) },
                    sortBy: [SortDescriptor(\.position)])),
            by: \.workoutID)
        for workout in workouts {
            workout.volumeKilograms = (performed[workout.id] ?? []).reduce(0) { $0 + $1.volumeKilograms }
        }
    }

    /// Keeps at most one run active: an active `run` pauses any other.
    fileprivate func upsert(_ run: ProgramRun) throws {
        let records = try fetch(FetchDescriptor<ProgramRunRecord>())
        if run.status == .active {
            for other in records where other.id != run.id && other.status == ProgramStatus.active.rawValue {
                other.status = ProgramStatus.paused.rawValue
            }
        }
        if let record = records.first(where: { $0.id == run.id }) {
            try record.update(from: run)
        } else {
            insert(try ProgramRunRecord(run, position: nextPosition(\ProgramRunRecord.position)))
        }
    }

    fileprivate func setActive(_ state: ActiveWorkoutState?) throws {
        let record = try fetch(FetchDescriptor<ActiveWorkoutRecord>()).first
        guard let state else {
            if let record { delete(record) }
            return
        }
        let data = try Blob.encode(state)
        if let record {
            record.state = data
        } else {
            insert(ActiveWorkoutRecord(state: data))
        }
    }
}
