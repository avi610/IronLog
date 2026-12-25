import DesignSystem
import Domain
import Foundation
import Observation

/// Edits a draft. Nothing is stored until `save()`.
@MainActor
@Observable
final class RoutineEditorModel: Identifiable {
    enum Column: Hashable { case weight, minReps, maxReps, duration }

    /// A number the pad can edit. IDs are those of the draft's exercises and sets.
    enum Field: Hashable {
        case set(exercise: UUID, set: UUID, column: Column)
        case rest(exercise: UUID)
    }

    var draft: RoutineDraft
    private(set) var focus: Field?
    private(set) var entry: NumberEntry?
    private(set) var isSaving = false
    private(set) var saveError: String?
    private(set) var catalog: [UUID: Exercise]
    let isNew: Bool
    let settings: AppSettings

    /// Problems show only after the user tries to save, and go away once fixed.
    private var triedToSave = false
    private let original: RoutineDraft
    @ObservationIgnored private let routines: any RoutineRepository
    @ObservationIgnored let exercises: any ExerciseRepository
    @ObservationIgnored private let now: () -> Date

    init(
        routine: Routine?, newSortIndex: Int, catalog: [UUID: Exercise], settings: AppSettings,
        routines: any RoutineRepository, exercises: any ExerciseRepository, now: @escaping () -> Date
    ) {
        let draft = routine.map(RoutineDraft.init) ?? RoutineDraft(sortIndex: newSortIndex)
        self.draft = draft
        original = draft
        isNew = routine == nil
        self.catalog = catalog
        self.settings = settings
        self.routines = routines
        self.exercises = exercises
        self.now = now
    }

    /// Exercises created in the picker need their names here.
    func observe() async {
        for await value in exercises.observeAll() { catalog = value.byID }
    }

    func name(of exerciseID: UUID) -> String { Optional(catalog).name(of: exerciseID) }

    /// The name, with its position if the routine has the exercise more than once.
    func spokenName(of exercise: RoutineDraft.Exercise) -> String {
        let same = draft.exercises.filter { $0.exerciseID == exercise.exerciseID }
        let name = name(of: exercise.exerciseID)
        guard same.count > 1, let index = same.firstIndex(where: { $0.id == exercise.id }) else { return name }
        return "\(name) \(index + 1)"
    }

    // MARK: Saving

    /// Compares what would be stored, so changes that were undone don't count.
    var hasChanges: Bool { stored(draft, at: .distantPast) != stored(original, at: .distantPast) }

    var visibleProblem: RoutineDraft.Problem? { triedToSave ? draft.problem : nil }

    /// Returns whether the routine was stored. If not, the draft is unchanged.
    func save() async -> Bool {
        guard !isSaving else { return false }
        setFocus(nil)
        saveError = nil
        triedToSave = true
        guard draft.problem == nil else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            try await routines.save(stored(draft, at: now()))
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    func dismissSaveError() { saveError = nil }

    private func stored(_ draft: RoutineDraft, at date: Date) -> Routine {
        draft.routine(updatedAt: date) { catalog[$0]?.metric }
    }

    // MARK: Changing the draft

    func add(_ exerciseIDs: [UUID]) {
        draft.add(exerciseIDs: exerciseIDs, restSeconds: settings.defaultRestSeconds)
    }

    func remove(exercise id: UUID) {
        draft.remove(exercise: id)
        dropFocusIfGone()
    }

    func remove(set setID: UUID, from exerciseID: UUID) {
        draft.remove(set: setID, from: exerciseID)
        dropFocusIfGone()
    }

    // MARK: Number pad

    func columns(for exercise: RoutineDraft.Exercise) -> [Column] {
        catalog[exercise.exerciseID]?.metric == .duration ? [.weight, .duration] : [.weight, .minReps, .maxReps]
    }

    func setFocus(_ field: Field?) {
        focus = field
        entry = field.flatMap(makeEntry)
    }

    var nextField: Field? {
        let all = fields
        guard let focus, let index = all.firstIndex(of: focus), index + 1 < all.count else { return nil }
        return all[index + 1]
    }

    /// Every key press goes straight into the draft.
    func update(_ entry: NumberEntry) {
        guard let focus else { return }
        self.entry = entry
        switch focus {
        case .rest(let exercise):
            draft.setRest(Int(entry.duration ?? 0), for: exercise)
        case let .set(exercise, set, column):
            draft.update(set: set, in: exercise) { set in
                switch column {
                case .weight: set.weight = entry.weight
                case .minReps: set.minReps = entry.reps
                case .maxReps:
                    set.maxReps = entry.reps
                    // A maximum replaces "as many as possible".
                    if entry.reps != nil { set.isAMRAP = false }
                case .duration: set.duration = entry.duration
                }
            }
        }
    }

    /// What the field shows: the text being typed, or the stored value.
    func displayed(_ field: Field) -> NumberEntry? {
        field == focus ? entry : makeEntry(for: field)
    }

    /// Top to bottom, as on screen.
    private var fields: [Field] {
        draft.exercises.flatMap { exercise in
            let columns = columns(for: exercise)
            return exercise.sets.flatMap { set in
                columns.map { Field.set(exercise: exercise.id, set: set.id, column: $0) }
            } + [.rest(exercise: exercise.id)]
        }
    }

    private func dropFocusIfGone() {
        if let focus, !fields.contains(focus) { setFocus(nil) }
    }

    private func makeEntry(for field: Field) -> NumberEntry? {
        switch field {
        case .rest(let id):
            guard let exercise = draft.exercises.first(where: { $0.id == id }) else { return nil }
            return .duration(exercise.restSeconds == 0 ? nil : Double(exercise.restSeconds), step: 15)
        case let .set(id, setID, column):
            guard let set = draft.exercises.first(where: { $0.id == id })?.sets.first(where: { $0.id == setID })
            else { return nil }
            return switch column {
            case .weight: .weight(set.weight, unit: settings.unit, increment: settings.weightIncrement)
            case .minReps: .reps(set.minReps)
            case .maxReps: .reps(set.maxReps)
            case .duration: .duration(set.duration)
            }
        }
    }
}
