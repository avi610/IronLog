import Domain
import Foundation
import Observation

/// One finished workout, kept up to date with storage.
@MainActor
@Observable
final class WorkoutDetailModel {
    enum Phase: Equatable {
        case loading
        case loaded(Workout)
        /// It was deleted.
        case missing
        case failed(String)
    }

    struct Problem: Equatable {
        var title: String
        var message: String
    }

    private(set) var phase = Phase.loading
    private(set) var catalog: [UUID: Exercise] = [:]
    /// `nil` until loaded.
    private(set) var settings: AppSettings?
    /// Records set in this workout, by set.
    private(set) var records: [UUID: [PersonalRecord.Kind]] = [:]
    private(set) var recordsError: String?
    /// The last action that failed.
    private(set) var problem: Problem?
    /// The name of the routine just made from this workout.
    private(set) var savedRoutineName: String?
    private(set) var isBusy = false

    let workoutID: UUID
    let workouts: any WorkoutRepository
    let exercises: any ExerciseRepository
    let settingsStore: any SettingsStore
    let now: () -> Date
    private let routines: any RoutineRepository
    private var sessions: [UUID: [ExerciseSession]] = [:]
    private var isDeleting = false

    init(
        workoutID: UUID, workouts: any WorkoutRepository, exercises: any ExerciseRepository,
        routines: any RoutineRepository, settings: any SettingsStore, now: @escaping () -> Date
    ) {
        self.workoutID = workoutID
        self.workouts = workouts
        self.exercises = exercises
        self.routines = routines
        settingsStore = settings
        self.now = now
    }

    var workout: Workout? {
        if case .loaded(let workout) = phase { workout } else { nil }
    }

    var volumeKilograms: Double {
        workout.map { WorkoutHistory.volumeKilograms(of: $0, catalog: catalog) } ?? 0
    }

    // MARK: Loading

    /// Runs until the surrounding task is cancelled.
    func follow() async {
        async let workouts: Void = followWorkouts()
        async let exercises: Void = followExercises()
        async let settings: Void = followSettings()
        _ = await (workouts, exercises, settings)
    }

    private func followWorkouts() async {
        // Any change to history can change this workout or which of its sets are records.
        for await _ in workouts.observeCompleted() { await load() }
    }

    private func followExercises() async {
        for await value in exercises.observeAll() {
            catalog = Dictionary(value.map { ($0.id, $0) }) { first, _ in first }
            updateRecords()
        }
    }

    private func followSettings() async {
        for await value in settingsStore.observe() { settings = value }
    }

    func load() async {
        do {
            let workout = try await workouts.workout(id: workoutID)
            // While deleting, the content stays until the screen closes.
            guard !isDeleting else { return }
            guard let workout else {
                phase = .missing
                return
            }
            phase = .loaded(workout)
            updateRecords()
            await loadSessions(for: workout)
        } catch {
            guard !isDeleting else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    private func loadSessions(for workout: Workout) async {
        do {
            var loaded: [UUID: [ExerciseSession]] = [:]
            for id in Set(workout.exercises.map(\.exerciseID)) {
                loaded[id] = try await workouts.history(exerciseID: id, limit: nil)
            }
            sessions = loaded
            recordsError = nil
        } catch {
            // Without every past session, a set could be called a record when it isn't.
            sessions = [:]
            recordsError = error.localizedDescription
        }
        updateRecords()
    }

    private func updateRecords() {
        records = workout.map { WorkoutHistory.records(in: $0, catalog: catalog, sessions: sessions) } ?? [:]
    }

    // MARK: Actions

    func dismissProblem() { problem = nil }

    /// Returns whether the workout was deleted.
    func delete() async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        isDeleting = true
        problem = nil
        defer { isBusy = false }
        do {
            try await workouts.delete(id: workoutID)
            return true
        } catch {
            isDeleting = false
            problem = Problem(title: "Couldn't delete the workout", message: error.localizedDescription)
            return false
        }
    }

    /// Adds a routine at the end of the list. A blank name becomes the workout's name.
    func saveAsRoutine(named name: String) async {
        guard let workout, !isBusy else { return }
        isBusy = true
        problem = nil
        savedRoutineName = nil
        defer { isBusy = false }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            var lastIndex = -1
            for await existing in routines.observeAll() {
                lastIndex = existing.map(\.sortIndex).max() ?? -1
                break
            }
            let routine = WorkoutHistory.routine(
                from: workout, name: trimmed.isEmpty ? workout.name : trimmed, sortIndex: lastIndex + 1, now: now())
            try await routines.save(routine)
            savedRoutineName = routine.name
        } catch {
            problem = Problem(title: "Couldn't save the routine", message: error.localizedDescription)
        }
    }
}
