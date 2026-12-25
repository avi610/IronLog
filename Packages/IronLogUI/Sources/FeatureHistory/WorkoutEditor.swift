import DesignSystem
import Domain
import Foundation
import Observation

/// Edits a copy of a finished workout. Only `save()` changes what is stored.
@MainActor
@Observable
final class WorkoutEditor {
    struct Field: Hashable {
        enum Value: Hashable { case weight, reps, duration }
        var setID: UUID
        var value: Value
    }

    struct Pad: Equatable {
        var field: Field
        var entry: NumberEntry
    }

    var draft: WorkoutDraft
    private(set) var catalog: [UUID: Exercise]
    private(set) var settings: AppSettings
    /// The field being typed in, or `nil` when the number pad is closed.
    private(set) var pad: Pad?
    private(set) var isSaving = false
    private(set) var saveError: String?
    /// Problems are pointed out from the first attempt to save.
    private(set) var hasTriedToSave = false

    private let workouts: any WorkoutRepository
    private let exercises: any ExerciseRepository
    private let settingsStore: any SettingsStore
    private let now: () -> Date
    private let calendar: () -> Calendar

    init(
        workout: Workout, catalog: [UUID: Exercise], appSettings: AppSettings, workouts: any WorkoutRepository,
        exercises: any ExerciseRepository, settings: any SettingsStore, now: @escaping () -> Date,
        calendar: @escaping () -> Calendar = { .current }
    ) {
        draft = WorkoutDraft(workout)
        self.catalog = catalog
        self.settings = appSettings
        self.workouts = workouts
        self.exercises = exercises
        settingsStore = settings
        self.now = now
        self.calendar = calendar
    }

    /// Keeps names current, including an exercise created in the picker. Runs until cancelled.
    func follow() async {
        async let exercises: Void = followExercises()
        async let settings: Void = followSettings()
        _ = await (exercises, settings)
    }

    private func followExercises() async {
        for await value in exercises.observeAll() { catalog = Dictionary(value.map { ($0.id, $0) }) { first, _ in first } }
    }

    private func followSettings() async {
        for await value in settingsStore.observe() { settings = value }
    }

    // MARK: Reading

    var problems: [WorkoutDraft.Problem] { draft.problems(catalog: catalog, now: now()) }

    var visibleProblems: [WorkoutDraft.Problem] { hasTriedToSave ? problems : [] }

    var isFromProgram: Bool { draft.original.programRunID != nil }

    /// Whether the exercise's sets are filled in with reps or a time.
    func metric(of performed: WorkoutExercise) -> SetMetric {
        catalog[performed.exerciseID]?.metric
            ?? (performed.sets.contains { $0.duration != nil && $0.reps == nil } ? .duration : .reps)
    }

    // MARK: Editing

    func moveStart(to date: Date) { draft.moveStart(to: date, calendar: calendar()) }

    func addExercises(_ ids: [UUID]) { draft.addExercises(ids, restSeconds: settings.defaultRestSeconds) }

    func removeSet(id: UUID) {
        if pad?.field.setID == id { pad = nil }
        draft.removeSet(id: id)
    }

    func removeExercise(id: UUID) {
        draft.removeExercise(id: id)
        if let pad, draft.set(id: pad.field.setID) == nil { self.pad = nil }
    }

    // MARK: Number pad

    func open(_ field: Field) {
        guard let set = draft.set(id: field.setID) else { return }
        let entry: NumberEntry = switch field.value {
        case .weight: .weight(set.weight, unit: settings.unit, increment: settings.weightIncrement)
        case .reps: .reps(set.reps)
        case .duration: .duration(set.duration)
        }
        pad = Pad(field: field, entry: entry)
    }

    func closePad() { pad = nil }

    /// Puts what was typed into the draft.
    func type(_ entry: NumberEntry) {
        guard let field = pad?.field, pad?.entry != entry else { return }
        pad?.entry = entry
        draft.updateSet(id: field.setID) { set in
            switch field.value {
            case .weight: set.weight = entry.weight
            case .reps: set.reps = entry.reps
            case .duration: set.duration = entry.duration
            }
        }
    }

    /// The field after the open one, from left to right and top to bottom. `nil` on the last.
    var nextField: Field? {
        guard let pad else { return nil }
        let fields = draft.workout.exercises.flatMap { performed in
            let result: Field.Value = metric(of: performed) == .duration ? .duration : .reps
            return performed.sets.flatMap { [Field(setID: $0.id, value: .weight), Field(setID: $0.id, value: result)] }
        }
        guard let index = fields.firstIndex(of: pad.field), index + 1 < fields.count else { return nil }
        return fields[index + 1]
    }

    // MARK: Saving

    func dismissError() { saveError = nil }

    /// Returns whether the workout was stored. If not, the stored workout is unchanged and the draft is kept.
    func save() async -> Bool {
        guard !isSaving else { return false }
        pad = nil
        saveError = nil
        hasTriedToSave = true
        guard problems.isEmpty else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            // Saving inserts what is missing, so without this check it could bring back a deleted workout.
            guard try await workouts.workout(id: draft.original.id) == draft.original else {
                saveError = "This workout was changed or deleted somewhere else. Close it and open it again."
                return false
            }
            try await workouts.save(draft.result())
            return true
        } catch {
            saveError = "Your changes are still here, but they aren't saved. \(error.localizedDescription)"
            return false
        }
    }
}
